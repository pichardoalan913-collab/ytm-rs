//! Las descargas para escuchar sin conexión, aparte de la caché: la limpieza de la caché
//! nunca las toca. En `<data_dir>/downloads/`:
//!
//! - `audio/`: el mismo AAC que se reproduce (`<id>.m4a` o `<id>.aac`);
//! - `art/<id>.jpg` y `lyrics/<id>.json`, para verlas sin red;
//! - `index.json`, con los datos de cada canción y cada álbum o playlist. Se escribe a
//!   `.tmp` y se renombra, para que un cierre a medias no lo rompa.

use std::collections::BTreeMap;
use std::path::{Path, PathBuf};
use std::sync::{Mutex, MutexGuard};
use std::time::{SystemTime, UNIX_EPOCH};

use serde::{Deserialize, Serialize};

use crate::audio_file::{AudioCache, AudioFile, InnertubeResolver, Prepared, Resolver, prepare_with};
use crate::dto::{CardDto, CollectionDto, TargetDto, TrackDto};
use crate::engine::{Engine, engine};
use crate::lyrics_api::{self, LyricsDto};

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum ListKind {
    Album,
    Playlist,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
struct Entry {
    file: String,
    title: String,
    artists: String,
    #[serde(default)]
    artist_names: Vec<String>,
    album: Option<String>,
    album_id: Option<String>,
    duration_ms: Option<u64>,
    added_ms: u64,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
struct List {
    title: String,
    subtitle: String,
    kind: ListKind,
    track_ids: Vec<String>,
}

#[derive(Debug, Default, Serialize, Deserialize)]
struct Index {
    tracks: BTreeMap<String, Entry>,
    lists: BTreeMap<String, List>,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
#[serde(tag = "kind", rename_all = "snake_case")]
pub enum DownloadOutcome {
    Saved,
    /// Ya estaba descargada (y queda también en la lista pedida).
    AlreadyThere,
    /// YouTube no la da sin sesión; el motivo, para el registro.
    Unplayable { reason: String },
}

#[derive(Clone, Debug, PartialEq, Serialize)]
pub struct DownloadsDto {
    pub tracks: Vec<TrackDto>,
    pub lists: Vec<CardDto>,
    /// Lo que ocupan, en bytes.
    pub bytes: u64,
}

pub struct Downloads {
    dir: PathBuf,
    index: Mutex<Index>,
}

fn now_ms() -> u64 {
    SystemTime::now().duration_since(UNIX_EPOCH).map_or(0, |d| d.as_millis() as u64)
}

/// Escribe a `<path>.tmp` y lo renombra.
fn write_atomic(path: &Path, data: &[u8]) -> anyhow::Result<()> {
    if let Some(parent) = path.parent() {
        std::fs::create_dir_all(parent)?;
    }
    let tmp = path.with_extension(format!("{}.tmp", path.extension().and_then(|x| x.to_str()).unwrap_or_default()));
    if let Err(e) = std::fs::write(&tmp, data).and_then(|()| std::fs::rename(&tmp, path)) {
        let _ = std::fs::remove_file(&tmp);
        return Err(e.into());
    }
    Ok(())
}

/// Lo que ocupa una carpeta (sin entrar en subcarpetas).
fn dir_bytes(dir: &Path) -> u64 {
    let Ok(entries) = std::fs::read_dir(dir) else { return 0 };
    entries.flatten().filter_map(|e| e.metadata().ok()).filter(|m| m.is_file()).map(|m| m.len()).sum()
}

/// Mueve el archivo de la caché a las descargas. En Windows no se puede renombrar uno que
/// está sonando: se copia.
fn move_into(from: &Path, to: &Path) -> anyhow::Result<()> {
    if let Some(parent) = to.parent() {
        std::fs::create_dir_all(parent)?;
    }
    if std::fs::rename(from, to).is_ok() {
        return Ok(());
    }
    let part = to.with_extension("part");
    if let Err(e) = std::fs::copy(from, &part).and_then(|_| std::fs::rename(&part, to)) {
        let _ = std::fs::remove_file(&part);
        return Err(e.into());
    }
    let _ = std::fs::remove_file(from);
    Ok(())
}

fn file_url(path: &Path) -> Option<String> {
    reqwest::Url::from_file_path(path).ok().map(|u| u.to_string())
}

impl Downloads {
    pub fn open(dir: PathBuf) -> Self {
        let index = std::fs::read(dir.join("index.json")).ok().and_then(|b| serde_json::from_slice(&b).ok()).unwrap_or_default();
        Self { dir, index: Mutex::new(index) }
    }

    pub fn dir(&self) -> &Path {
        &self.dir
    }

    /// La carpeta del audio, como una caché sin límite: nunca borra nada.
    fn audio(&self) -> AudioCache {
        AudioCache::new(self.dir.join("audio"), u64::MAX)
    }

    fn art_path(&self, id: &str) -> PathBuf {
        self.dir.join("art").join(format!("{id}.jpg"))
    }

    fn lyrics_path(&self, id: &str) -> PathBuf {
        self.dir.join("lyrics").join(format!("{id}.json"))
    }

    fn lock(&self) -> MutexGuard<'_, Index> {
        self.index.lock().unwrap_or_else(|e| e.into_inner())
    }

    fn save(&self, index: &Index) -> anyhow::Result<()> {
        write_atomic(&self.dir.join("index.json"), &serde_json::to_vec(index)?)
    }

    /// El archivo de una canción descargada.
    pub fn lookup(&self, id: &str) -> Option<PathBuf> {
        if !self.lock().tracks.contains_key(id) {
            return None;
        }
        self.audio().lookup(id)
    }

    pub fn ids(&self) -> Vec<String> {
        self.lock().tracks.keys().cloned().collect()
    }

    fn join_list(index: &mut Index, list: Option<&str>, id: &str) {
        if let Some(l) = list.and_then(|l| index.lists.get_mut(l))
            && !l.track_ids.iter().any(|t| t == id)
        {
            l.track_ids.push(id.to_owned());
        }
    }

    /// La canción ya está en `audio/`: la anota.
    fn add(&self, t: &TrackDto, file: &Path, list: Option<&str>) -> anyhow::Result<()> {
        let mut index = self.lock();
        index.tracks.insert(
            t.video_id.clone(),
            Entry {
                file: file.file_name().and_then(|n| n.to_str()).unwrap_or_default().to_owned(),
                title: t.title.clone(),
                artists: t.artists.clone(),
                artist_names: t.artist_names.clone(),
                album: t.album.clone(),
                album_id: t.album_id.clone(),
                duration_ms: t.duration_ms,
                added_ms: now_ms(),
            },
        );
        Self::join_list(&mut index, list, &t.video_id);
        self.save(&index)
    }

    /// Una canción que ya estaba descargada queda también en `list`.
    fn add_to_list(&self, list: Option<&str>, id: &str) -> anyhow::Result<()> {
        let mut index = self.lock();
        Self::join_list(&mut index, list, id);
        self.save(&index)
    }

    /// Registra un álbum o una playlist con sus canciones en orden (se descargan aparte).
    pub fn save_list(&self, c: &CollectionDto, kind: ListKind) -> anyhow::Result<()> {
        let mut index = self.lock();
        index.lists.insert(
            c.id.clone(),
            List { title: c.title.clone(), subtitle: c.subtitle.clone(), kind, track_ids: c.tracks.iter().map(|t| t.video_id.clone()).collect() },
        );
        self.save(&index)
    }

    fn track(&self, id: &str, e: &Entry) -> TrackDto {
        let art = self.art_path(id);
        TrackDto {
            video_id: id.to_owned(),
            title: e.title.clone(),
            artists: e.artists.clone(),
            artist_names: e.artist_names.clone(),
            album: e.album.clone(),
            album_id: e.album_id.clone(),
            duration_ms: e.duration_ms,
            thumb_url: if art.is_file() { file_url(&art) } else { None },
            playable: true,
        }
    }

    /// Un álbum o una playlist descargada, con las canciones que ya bajaron, para abrirla
    /// sin red.
    pub fn list(&self, id: &str) -> Option<CollectionDto> {
        let index = self.lock();
        let l = index.lists.get(id)?;
        let tracks: Vec<TrackDto> = l.track_ids.iter().filter_map(|t| index.tracks.get(t).map(|e| self.track(t, e))).collect();
        Some(CollectionDto {
            id: id.to_owned(),
            title: l.title.clone(),
            subtitle: l.subtitle.clone(),
            thumb_url: tracks.first().and_then(|t| t.thumb_url.clone()),
            tracks,
            mix: None,
        })
    }

    /// Todo lo descargado: las canciones (la última primero) y las listas.
    pub fn all(&self) -> DownloadsDto {
        let index = self.lock();
        let mut entries: Vec<(&String, &Entry)> = index.tracks.iter().collect();
        entries.sort_by_key(|(_, e)| std::cmp::Reverse(e.added_ms));
        let tracks = entries.into_iter().map(|(id, e)| self.track(id, e)).collect();
        let lists = index
            .lists
            .iter()
            .map(|(id, l)| {
                let thumb = l.track_ids.iter().map(|t| self.art_path(t)).find(|p| p.is_file()).and_then(|p| file_url(&p));
                let target = match l.kind {
                    ListKind::Album => TargetDto::Album { id: id.clone() },
                    ListKind::Playlist => TargetDto::Playlist { id: id.clone() },
                };
                CardDto { title: l.title.clone(), subtitle: l.subtitle.clone(), thumb_url: thumb, target }
            })
            .collect();
        drop(index);
        DownloadsDto { tracks, lists, bytes: self.bytes() }
    }

    pub fn bytes(&self) -> u64 {
        ["audio", "art", "lyrics"].iter().map(|d| dir_bytes(&self.dir.join(d))).sum()
    }

    fn remove_files(&self, id: &str) -> u64 {
        let mut freed = 0;
        let audio = self.audio();
        let paths = [audio.path_for(id, "m4a"), audio.path_for(id, "aac"), self.art_path(id), self.lyrics_path(id)];
        for p in paths {
            if let Ok(m) = std::fs::metadata(&p)
                && std::fs::remove_file(&p).is_ok()
            {
                freed += m.len();
            }
        }
        freed
    }

    /// Quita una canción; las listas que la tienen la muestran sin ella. Devuelve los
    /// bytes liberados.
    pub fn delete_track(&self, id: &str) -> anyhow::Result<u64> {
        let mut index = self.lock();
        index.tracks.remove(id);
        self.save(&index)?;
        drop(index);
        Ok(self.remove_files(id))
    }

    /// Quita una lista y sus canciones, menos las que están en otra lista descargada.
    pub fn delete_list(&self, id: &str) -> anyhow::Result<u64> {
        let mut index = self.lock();
        let Some(list) = index.lists.remove(id) else { return Ok(0) };
        let gone: Vec<String> = list.track_ids.into_iter().filter(|t| !index.lists.values().any(|l| l.track_ids.contains(t))).collect();
        for t in &gone {
            index.tracks.remove(t);
        }
        self.save(&index)?;
        drop(index);
        Ok(gone.iter().map(|t| self.remove_files(t)).sum())
    }

    pub fn delete_all(&self) -> anyhow::Result<u64> {
        let freed = self.bytes();
        let mut index = self.lock();
        *index = Index::default();
        self.save(&index)?;
        for d in ["audio", "art", "lyrics"] {
            let _ = std::fs::remove_dir_all(self.dir.join(d));
        }
        Ok(freed)
    }

    /// Las letras guardadas al descargarla.
    pub fn saved_lyrics(&self, id: &str) -> Option<LyricsDto> {
        serde_json::from_slice(&std::fs::read(self.lyrics_path(id)).ok()?).ok()
    }
}

/// La canción para sonar: la descargada si está, sin pedirle nada a YouTube; si no, la de
/// la caché, bajándola.
pub(crate) async fn prepare_from(dl: &Downloads, r: &impl Resolver, http: &reqwest::Client, cache: &AudioCache, video_id: &str, keep: &[&str]) -> anyhow::Result<Prepared> {
    if let Some(path) = dl.lookup(video_id) {
        return Ok(Prepared::File(AudioFile { path, duration_ms: 0, loudness_db: None }));
    }
    prepare_with(r, http, cache, video_id, keep).await
}

/// Descarga el audio de una canción: la mueve de la caché si ya sonó (sin red) o la baja
/// directo a `audio/`. Si se corta, no queda nada.
pub(crate) async fn download_with(dl: &Downloads, r: &impl Resolver, http: &reqwest::Client, cache: &AudioCache, t: &TrackDto, list: Option<&str>) -> anyhow::Result<DownloadOutcome> {
    let id = t.video_id.as_str();
    if dl.lookup(id).is_some() {
        dl.add_to_list(list, id)?;
        return Ok(DownloadOutcome::AlreadyThere);
    }
    let audio = dl.audio();
    let file = match cache.lookup(id) {
        Some(from) => {
            let ext = from.extension().and_then(|x| x.to_str()).unwrap_or("m4a").to_owned();
            let to = audio.path_for(id, &ext);
            move_into(&from, &to)?;
            to
        }
        None => match prepare_with(r, http, &audio, id, &[]).await? {
            Prepared::File(f) => f.path,
            Prepared::Unplayable(reason) => return Ok(DownloadOutcome::Unplayable { reason }),
        },
    };
    dl.add(t, &file, list)?;
    Ok(DownloadOutcome::Saved)
}

/// La portada y las letras, para verlas sin red. Si fallan, la canción igual queda.
async fn extras(e: &Engine, t: &TrackDto) {
    if let Some(url) = &t.thumb_url {
        let art = async { anyhow::Ok(e.http.get(url).send().await?.error_for_status()?.bytes().await?) };
        match art.await {
            Ok(bytes) => {
                if let Err(err) = write_atomic(&e.downloads.art_path(&t.video_id), &bytes) {
                    log::warn!("couldn't save the cover of {}: {err:#}", t.video_id);
                }
            }
            Err(err) => log::warn!("couldn't download the cover of {}: {err:#}", t.video_id),
        }
    }
    match lyrics_api::fetch(t).await {
        Ok(Some(l)) => {
            if let Err(err) = serde_json::to_vec(&l).map_err(anyhow::Error::from).and_then(|b| write_atomic(&e.downloads.lyrics_path(&t.video_id), &b)) {
                log::warn!("couldn't save the lyrics of {}: {err:#}", t.video_id);
            }
        }
        Ok(None) => {}
        Err(err) => log::warn!("couldn't get the lyrics of {}: {err:#}", t.video_id),
    }
}

/// Descarga una canción con su portada y sus letras; `list`, el álbum o playlist del que es.
pub async fn download_track(t: &TrackDto, list: Option<&str>) -> anyhow::Result<DownloadOutcome> {
    let e = engine()?;
    let out = download_with(&e.downloads, &InnertubeResolver(e), &e.http, &e.cache, t, list).await?;
    if out == DownloadOutcome::Saved {
        extras(e, t).await;
    }
    Ok(out)
}

/// Los bytes libres en el disco de `path`; None si no se sabe.
#[cfg(unix)]
#[allow(clippy::unnecessary_cast)]
pub fn free_bytes(path: &Path) -> Option<u64> {
    use std::os::unix::ffi::OsStrExt;
    let c = std::ffi::CString::new(path.as_os_str().as_bytes()).ok()?;
    // SAFETY: `statvfs` solo escribe en `s`, que es del tamaño que espera.
    let mut s: libc::statvfs = unsafe { std::mem::zeroed() };
    let ok = unsafe { libc::statvfs(c.as_ptr(), &mut s) } == 0;
    ok.then(|| s.f_bavail as u64 * s.f_frsize as u64)
}

#[cfg(not(unix))]
pub fn free_bytes(_: &Path) -> Option<u64> {
    None
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::audio_file::tests::{Fake, Reply, cache, pattern, range, serve, serving};
    use std::sync::Arc;

    const KIB: usize = 1024;

    fn downloads(name: &str) -> Downloads {
        let dir = std::env::temp_dir().join(format!("ytm-mobile-downloads-{name}-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        Downloads::open(dir)
    }

    fn track(id: &str) -> TrackDto {
        TrackDto {
            video_id: id.into(),
            title: format!("Canción {id}"),
            artists: "Bad Bunny".into(),
            artist_names: vec!["Bad Bunny".into()],
            album: None,
            album_id: None,
            duration_ms: Some(1_000),
            thumb_url: None,
            playable: true,
        }
    }

    fn collection(id: &str, ids: &[&str]) -> CollectionDto {
        CollectionDto { id: id.into(), title: id.into(), subtitle: String::new(), thumb_url: None, tracks: ids.iter().map(|t| track(t)).collect(), mix: None }
    }

    async fn served(body: Vec<u8>) -> Fake {
        let len = body.len() as u64;
        let srv = serve(serving(body)).await;
        Fake { file: Some((format!("{srv}/f?x=1"), len)), ..Default::default() }
    }

    #[tokio::test]
    async fn download_survives_cache_eviction() {
        let (dl, cache) = (downloads("evict"), cache("dl-evict", 0));
        let fake = served(pattern(100 * KIB)).await;
        let out = download_with(&dl, &fake, &reqwest::Client::new(), &cache, &track("id1"), None).await.unwrap();
        assert_eq!(out, DownloadOutcome::Saved);
        cache.evict(&[]);
        assert!(dl.lookup("id1").is_some());
    }

    #[tokio::test]
    async fn cached_song_downloads_without_network() {
        let (dl, cache) = (downloads("cached"), cache("dl-cached", u64::MAX));
        std::fs::write(cache.path_for("id2", "m4a"), pattern(10 * KIB)).unwrap();
        // Un resolver que rechaza todo: no se usa.
        let fake = Fake::default();
        let out = download_with(&dl, &fake, &reqwest::Client::new(), &cache, &track("id2"), None).await.unwrap();
        assert_eq!(out, DownloadOutcome::Saved);
        assert_eq!(fake.calls(), 0);
        assert!(cache.lookup("id2").is_none());
        assert_eq!(std::fs::read(dl.lookup("id2").unwrap()).unwrap(), pattern(10 * KIB));
    }

    #[tokio::test]
    async fn downloaded_song_plays_without_resolving() {
        let (dl, cache, http) = (downloads("plays"), cache("dl-plays", u64::MAX), reqwest::Client::new());
        let fake = served(pattern(100 * KIB)).await;
        download_with(&dl, &fake, &http, &cache, &track("id3"), None).await.unwrap();
        let before = fake.calls();
        let Prepared::File(f) = prepare_from(&dl, &fake, &http, &cache, "id3", &[]).await.unwrap() else { panic!() };
        assert_eq!(fake.calls(), before);
        assert!(f.path.starts_with(dl.dir()));
        assert!(cache.lookup("id3").is_none());
    }

    #[tokio::test]
    async fn interrupted_download_leaves_nothing() {
        let body = pattern(700 * KIB);
        let srv = serve(Arc::new(move |t: &str| {
            let (a, b) = range(t);
            if b >= 300 * KIB { Reply::Cut(body[a..(300 * KIB).max(a)].to_vec(), b - a + 1) } else { Reply::Body(body[a..=b].to_vec()) }
        }))
        .await;
        let fake = Fake { file: Some((format!("{srv}/f?x=1"), 700 * KIB as u64)), ..Default::default() };
        let (dl, cache) = (downloads("cut"), cache("dl-cut", u64::MAX));
        assert!(download_with(&dl, &fake, &reqwest::Client::new(), &cache, &track("id4"), None).await.is_err());
        assert!(dl.ids().is_empty());
        let leftovers = std::fs::read_dir(dl.dir().join("audio")).map(|d| d.count()).unwrap_or(0);
        assert_eq!(leftovers, 0);
    }

    #[tokio::test]
    async fn unplayable_is_not_saved() {
        let (dl, cache) = (downloads("unplayable"), cache("dl-unplayable", u64::MAX));
        let out = download_with(&dl, &Fake::default(), &reqwest::Client::new(), &cache, &track("id5"), None).await.unwrap();
        assert!(matches!(out, DownloadOutcome::Unplayable { .. }), "{out:?}");
        assert!(dl.ids().is_empty());
    }

    #[tokio::test]
    async fn a_list_keeps_its_order_and_reopens() {
        let (dl, cache, http) = (downloads("list"), cache("dl-list", u64::MAX), reqwest::Client::new());
        let fake = served(pattern(10 * KIB)).await;
        dl.save_list(&collection("MPREa", &["b", "a"]), ListKind::Album).unwrap();
        for id in ["a", "b"] {
            download_with(&dl, &fake, &http, &cache, &track(id), Some("MPREa")).await.unwrap();
        }
        let again = Downloads::open(dl.dir().to_owned());
        let ids: Vec<String> = again.list("MPREa").unwrap().tracks.into_iter().map(|t| t.video_id).collect();
        assert_eq!(ids, ["b", "a"]);
        let all = again.all();
        assert_eq!(all.lists.len(), 1);
        assert_eq!(all.lists[0].target, TargetDto::Album { id: "MPREa".into() });
        assert_eq!(all.bytes, 20 * KIB as u64);
    }

    #[tokio::test]
    async fn deleting_a_list_keeps_songs_in_another() {
        let (dl, cache, http) = (downloads("delete"), cache("dl-delete", u64::MAX), reqwest::Client::new());
        let fake = served(pattern(10 * KIB)).await;
        dl.save_list(&collection("a", &["x", "y"]), ListKind::Playlist).unwrap();
        dl.save_list(&collection("b", &["y", "z"]), ListKind::Playlist).unwrap();
        for (id, list) in [("x", "a"), ("y", "a"), ("y", "b"), ("z", "b")] {
            download_with(&dl, &fake, &http, &cache, &track(id), Some(list)).await.unwrap();
        }
        assert_eq!(dl.delete_list("a").unwrap(), 10 * KIB as u64);
        assert_eq!(dl.ids(), ["y", "z"]);
        assert!(dl.lookup("x").is_none());
        assert_eq!(dl.delete_all().unwrap(), 20 * KIB as u64);
        assert!(dl.ids().is_empty());
    }

    #[tokio::test]
    async fn fragmented_download_is_plain_m4a() {
        use crate::m4a::tests::{fragmented, samples};
        let (dl, cache) = (downloads("plain"), cache("dl-plain", u64::MAX));
        let fake = served(fragmented(&[samples(10, 1), samples(12, 2)])).await;
        download_with(&dl, &fake, &reqwest::Client::new(), &cache, &track("id6"), None).await.unwrap();
        assert!(!crate::m4a::is_fragmented(&dl.lookup("id6").unwrap()).unwrap());
    }
}
