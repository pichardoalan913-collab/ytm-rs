//! El audio de una canción, bajado completo a la caché para reproducirlo desde el archivo,
//! como ytm-rs en la PC. Solo AAC (el iPhone no reproduce Opus) y solo por las rutas sin
//! sesión, en este orden:
//!
//! 1. el archivo del cliente visionOS (itag 140/139), por bloques y 4 a la vez;
//! 2. su HLS (itag 234), donde YouTube corta ese archivo pasado 1 MiB (ver `src/hls.rs`);
//! 3. el cliente iOS Producer, para las canciones "Made for Kids".
//!
//! Si YouTube rechaza las tres, la canción no se puede reproducir en el iPhone. Un
//! problema de red es un error: la app salta a la siguiente y no se queda colgada. Nunca
//! queda un archivo a medias: todo se baja a memoria y se escribe al final.

use std::collections::HashMap;
use std::path::{Path, PathBuf};
use std::sync::{Arc, LazyLock, Mutex};
use std::time::{Duration, SystemTime};

use crate::engine::{Engine, engine};
use crate::innertube::{self, HlsStream, Stream, Want};

/// El primer bloque es más chico, como en `src/stream.rs`.
const FIRST: u64 = 64 * 1024;
const BLOCK: u64 = 256 * 1024;
const WORKERS: usize = 4;
/// Intentos por bloque ante un error de red, esperando 0.5 s y luego 1 s.
const TRIES: u32 = 3;
/// Una respuesta que no manda nada en este tiempo está muerta.
const STALL: Duration = Duration::from_secs(20);
/// Los archivos terminados: `.m4a` (progresivo) o `.aac` (HLS, tramas ADTS).
const EXTS: [&str; 2] = ["m4a", "aac"];

/// La carpeta de la caché de audio y su límite.
pub struct AudioCache {
    dir: PathBuf,
    limit_bytes: u64,
}

impl AudioCache {
    pub fn new(dir: PathBuf, limit_bytes: u64) -> Self {
        Self { dir, limit_bytes }
    }

    pub fn dir(&self) -> &Path {
        &self.dir
    }

    pub fn limit_bytes(&self) -> u64 {
        self.limit_bytes
    }

    pub fn path_for(&self, video_id: &str, ext: &str) -> PathBuf {
        self.dir.join(format!("{video_id}.{ext}"))
    }

    /// El archivo terminado de la canción, si está.
    pub fn lookup(&self, video_id: &str) -> Option<PathBuf> {
        EXTS.iter().map(|ext| self.path_for(video_id, ext)).find(|p| p.is_file())
    }

    /// Borra de la más vieja (por fecha de modificación) a la más nueva hasta quedar en el
    /// límite. Nunca las de `keep`.
    pub fn evict(&self, keep: &[&str]) {
        let Ok(entries) = std::fs::read_dir(&self.dir) else { return };
        let mut files: Vec<(SystemTime, u64, PathBuf)> = entries
            .flatten()
            .filter_map(|e| {
                let path = e.path();
                let finished = path.extension().and_then(|x| x.to_str()).is_some_and(|x| EXTS.contains(&x));
                let meta = e.metadata().ok().filter(|m| m.is_file() && finished)?;
                Some((meta.modified().ok()?, meta.len(), path))
            })
            .collect();
        let mut total: u64 = files.iter().map(|f| f.1).sum();
        files.sort_by_key(|f| f.0);
        for (_, len, path) in files {
            if total <= self.limit_bytes {
                break;
            }
            let id = path.file_stem().and_then(|s| s.to_str()).unwrap_or_default();
            if !keep.contains(&id) && std::fs::remove_file(&path).is_ok() {
                total -= len;
            }
        }
    }

    /// Vacía la caché; devuelve los bytes liberados.
    pub fn clear(&self) -> anyhow::Result<u64> {
        let mut freed = 0;
        let Ok(entries) = std::fs::read_dir(&self.dir) else { return Ok(0) };
        for e in entries.flatten() {
            let Ok(meta) = e.metadata() else { continue };
            if meta.is_file() && std::fs::remove_file(e.path()).is_ok() {
                freed += meta.len();
            }
        }
        Ok(freed)
    }
}

/// Una canción lista para reproducir. `duration_ms` es 0 cuando salió de la caché (el
/// reproductor la lee del archivo).
#[derive(Clone, Debug, PartialEq)]
pub struct AudioFile {
    pub path: PathBuf,
    pub duration_ms: u64,
    pub loudness_db: Option<f32>,
}

#[derive(Clone, Debug, PartialEq)]
pub enum Prepared {
    File(AudioFile),
    /// YouTube no la da por ninguna ruta sin sesión; el motivo, para el registro.
    Unplayable(String),
}

/// Por dónde se pide el audio.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) enum Route {
    Progressive,
    Hls,
    IosProducer,
}

/// De dónde salen las URLs del audio. La implementación real es [`InnertubeResolver`];
/// las pruebas ponen una falsa con un servidor local.
pub(crate) trait Resolver {
    async fn progressive(&self, id: &str) -> anyhow::Result<Stream>;
    async fn hls(&self, id: &str) -> anyhow::Result<HlsStream>;
    async fn ios_producer(&self, id: &str) -> anyhow::Result<Stream>;
    /// El `User-Agent` con que se piden a googlevideo las URLs de esa ruta.
    fn ua(&self, route: Route) -> &str;
}

/// Las rutas sin sesión de `innertube.rs`.
pub(crate) struct InnertubeResolver<'a>(pub &'a Engine);

impl Resolver for InnertubeResolver<'_> {
    async fn progressive(&self, id: &str) -> anyhow::Result<Stream> {
        let visitor = self.0.api.visitor_data(false).await?;
        innertube::audio_stream(&self.0.http, id, &visitor, Want::Aac).await
    }

    async fn hls(&self, id: &str) -> anyhow::Result<HlsStream> {
        let visitor = self.0.api.visitor_data(false).await?;
        innertube::hls_audio(&self.0.http, id, &visitor).await
    }

    async fn ios_producer(&self, id: &str) -> anyhow::Result<Stream> {
        let visitor = self.0.api.visitor_data(false).await?;
        innertube::ios_producer_audio_stream(&self.0.http, id, &visitor).await
    }

    fn ua(&self, route: Route) -> &str {
        match route {
            Route::Progressive | Route::Hls => innertube::UA,
            Route::IosProducer => innertube::IOS_PRODUCER_UA,
        }
    }
}

/// Una respuesta que se quedó sin mandar nada.
#[derive(Debug)]
struct Stalled;

impl std::fmt::Display for Stalled {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.write_str("the download stalled")
    }
}

impl std::error::Error for Stalled {}

/// Llegaron menos bytes de los pedidos: la conexión se cortó.
#[derive(Debug)]
struct ShortRead {
    got: usize,
    want: u64,
}

impl std::fmt::Display for ShortRead {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(f, "short read: {} of {} bytes", self.got, self.want)
    }
}

impl std::error::Error for ShortRead {}

/// El código HTTP de un error de reqwest en la cadena, si lo hay.
fn http_status(e: &anyhow::Error) -> Option<reqwest::StatusCode> {
    e.chain().find_map(|c| c.downcast_ref::<reqwest::Error>()?.status())
}

/// googlevideo rechaza la URL (403, 410): esa ruta no sirve, se prueba la siguiente.
fn is_refused_url(e: &anyhow::Error) -> bool {
    http_status(e).is_some_and(|s| s == 403 || s == 410)
}

/// Un problema de la red, no un rechazo de YouTube: sin conexión, se cortó, tardó
/// demasiado o el servidor falló (5xx, 429).
fn is_network(e: &anyhow::Error) -> bool {
    e.chain().any(|c| {
        if let Some(r) = c.downcast_ref::<reqwest::Error>() {
            return r.status().is_none_or(|s| s.is_server_error() || s == 429);
        }
        c.is::<Stalled>() || c.is::<ShortRead>()
    })
}

/// Una petición entera, con `want` bytes si se sabe cuántos son. Los errores no llevan la
/// URL: trae la IP y las firmas.
async fn fetch(http: &reqwest::Client, url: &str, ua: &str, want: Option<u64>) -> anyhow::Result<Vec<u8>> {
    let mut resp = tokio::time::timeout(STALL, http.get(url).header("User-Agent", ua).send())
        .await
        .map_err(|_| Stalled)?
        .and_then(reqwest::Response::error_for_status)
        .map_err(reqwest::Error::without_url)?;
    let mut buf: Vec<u8> = Vec::with_capacity(want.or(resp.content_length()).unwrap_or(0) as usize);
    while let Some(chunk) = tokio::time::timeout(STALL, resp.chunk()).await.map_err(|_| Stalled)?.map_err(reqwest::Error::without_url)? {
        buf.extend_from_slice(&chunk);
    }
    if let Some(want) = want.filter(|&w| buf.len() as u64 != w) {
        return Err(ShortRead { got: buf.len(), want }.into());
    }
    Ok(buf)
}

/// [`fetch`], otra vez si falló la red. Un rechazo no se reintenta.
async fn fetch_retrying(http: &reqwest::Client, url: &str, ua: &str, want: Option<u64>) -> anyhow::Result<Vec<u8>> {
    let mut wait = Duration::from_millis(500);
    let mut tries = 1;
    loop {
        match fetch(http, url, ua, want).await {
            Err(e) if tries < TRIES && is_network(&e) => {
                log::warn!("block failed ({e:#}), retrying");
                tokio::time::sleep(wait).await;
                wait *= 2;
                tries += 1;
            }
            done => return done,
        }
    }
}

/// Las tareas de una descarga, que se cancelan todas si una falla.
struct Tasks(Vec<tokio::task::JoinHandle<anyhow::Result<Vec<u8>>>>);

impl Drop for Tasks {
    fn drop(&mut self) {
        for t in &self.0 {
            t.abort();
        }
    }
}

/// Baja cada URL con `get`, 4 a la vez, y junta los resultados en orden.
async fn in_order<F, Fut>(urls: Vec<String>, get: F) -> anyhow::Result<Vec<u8>>
where
    F: Fn(String) -> Fut,
    Fut: Future<Output = anyhow::Result<Vec<u8>>> + Send + 'static,
{
    let gate = Arc::new(tokio::sync::Semaphore::new(WORKERS));
    let mut tasks = Tasks(
        urls.into_iter()
            .map(|url| {
                let (gate, fut) = (gate.clone(), get(url));
                tokio::spawn(async move {
                    let Ok(_permit) = gate.acquire_owned().await else { anyhow::bail!("download cancelled") };
                    fut.await
                })
            })
            .collect(),
    );
    let mut out: Vec<u8> = Vec::new();
    for t in &mut tasks.0 {
        out.extend_from_slice(&t.await??);
    }
    Ok(out)
}

/// Los rangos de un archivo de `size` bytes: `FIRST` y luego bloques de `BLOCK`.
fn block_ranges(size: u64) -> Vec<(u64, u64)> {
    let (mut out, mut a) = (Vec::new(), 0);
    while a < size {
        let b = (a + if a == 0 { FIRST } else { BLOCK }).min(size) - 1;
        out.push((a, b));
        a = b + 1;
    }
    out
}

/// El archivo entero por rangos (`&range=a-b`, como lo pide googlevideo).
async fn download_file(http: &reqwest::Client, ua: &str, s: &Stream) -> anyhow::Result<Vec<u8>> {
    anyhow::ensure!(s.size > 0, "the stream doesn't say its size");
    let urls = block_ranges(s.size).into_iter().map(|(a, b)| (format!("{}&range={a}-{b}", s.url), b - a + 1));
    let wants: HashMap<String, u64> = urls.clone().collect();
    let (http, ua) = (http.clone(), ua.to_owned());
    in_order(urls.map(|(url, _)| url).collect(), move |url| {
        let (http, ua, want) = (http.clone(), ua.clone(), wants.get(&url).copied());
        async move { fetch_retrying(&http, &url, &ua, want).await }
    })
    .await
}

/// Los segmentos HLS, cada uno pasado a tramas ADTS.
async fn download_hls(http: &reqwest::Client, ua: &str, h: &HlsStream) -> anyhow::Result<Vec<u8>> {
    anyhow::ensure!(!h.segments.is_empty(), "empty HLS audio playlist");
    let (http, ua) = (http.clone(), ua.to_owned());
    in_order(h.segments.iter().map(|(_, url)| url.clone()).collect(), move |url| {
        let (http, ua) = (http.clone(), ua.clone());
        async move { crate::hls::segment_audio(&fetch_retrying(&http, &url, &ua, None).await?) }
    })
    .await
}

/// Escribe a `<id>.<ext>.part` y lo renombra: un cierre a medias no deja un archivo que
/// parezca terminado.
fn save(cache: &AudioCache, video_id: &str, ext: &str, data: &[u8]) -> anyhow::Result<PathBuf> {
    std::fs::create_dir_all(cache.dir())?;
    let (path, part) = (cache.path_for(video_id, ext), cache.path_for(video_id, &format!("{ext}.part")));
    if let Err(e) = std::fs::write(&part, data).and_then(|()| std::fs::rename(&part, &path)) {
        let _ = std::fs::remove_file(&part);
        return Err(e.into());
    }
    Ok(path)
}

/// Guarda el audio y hace lugar en la caché, sin tocar esta canción ni las de `keep`.
fn finish(cache: &AudioCache, video_id: &str, ext: &str, data: &[u8], duration_ms: u64, loudness_db: Option<f32>, keep: &[&str]) -> anyhow::Result<Prepared> {
    let path = save(cache, video_id, ext, data)?;
    let keep: Vec<&str> = keep.iter().copied().chain([video_id]).collect();
    cache.evict(&keep);
    Ok(Prepared::File(AudioFile { path, duration_ms, loudness_db }))
}

/// Un rechazo se anota para probar la ruta siguiente; un problema de red se devuelve.
fn refused(refusals: &mut Vec<String>, route: &str, e: anyhow::Error) -> anyhow::Result<()> {
    if is_network(&e) && !is_refused_url(&e) {
        return Err(e);
    }
    log::info!("{route}: {e:#}");
    refusals.push(format!("{route}: {e:#}"));
    Ok(())
}

/// Una sola descarga a la vez por canción: si la precarga y el play piden la misma, la
/// segunda espera y la encuentra en la caché.
fn song_lock(video_id: &str) -> Arc<tokio::sync::Mutex<()>> {
    static LOCKS: LazyLock<Mutex<HashMap<String, Arc<tokio::sync::Mutex<()>>>>> = LazyLock::new(Mutex::default);
    let mut locks = LOCKS.lock().unwrap_or_else(|e| e.into_inner());
    locks.entry(video_id.to_owned()).or_default().clone()
}

/// La canción en la caché, bajándola si no está. `keep`: las que la limpieza de la caché
/// no debe tocar (la que suena y la siguiente).
pub(crate) async fn prepare_with(r: &impl Resolver, http: &reqwest::Client, cache: &AudioCache, video_id: &str, keep: &[&str]) -> anyhow::Result<Prepared> {
    let lock = song_lock(video_id);
    let _one_at_a_time = lock.lock().await;
    if let Some(path) = cache.lookup(video_id) {
        // Usada hace poco: la última que se borraría.
        let _ = std::fs::File::options().write(true).open(&path).and_then(|f| f.set_modified(SystemTime::now()));
        return Ok(Prepared::File(AudioFile { path, duration_ms: 0, loudness_db: None }));
    }
    let mut refusals = Vec::new();

    // 1. El archivo de visionOS. Si su reproductor rechaza la canción, su HLS también.
    let mut player_refused = false;
    match r.progressive(video_id).await {
        Ok(s) => match download_file(http, r.ua(Route::Progressive), &s).await {
            Ok(mp4) => {
                let m4a = crate::m4a::unfragment(&mp4).unwrap_or(mp4);
                return finish(cache, video_id, "m4a", &m4a, s.duration_ms, s.loudness_db, keep);
            }
            Err(e) => refused(&mut refusals, "visionOS", e)?,
        },
        Err(e) => {
            player_refused = e.is::<innertube::Refused>();
            refused(&mut refusals, "visionOS", e)?;
        }
    }

    // 2. Su HLS, donde YouTube corta el archivo.
    if !player_refused {
        match r.hls(video_id).await {
            Ok(h) => match download_hls(http, r.ua(Route::Hls), &h).await {
                Ok(adts) => return finish(cache, video_id, "aac", &adts, h.duration_ms, h.loudness_db, keep),
                Err(e) => refused(&mut refusals, "visionOS HLS", e)?,
            },
            Err(e) => refused(&mut refusals, "visionOS HLS", e)?,
        }
    }

    // 3. iOS Producer, para las canciones "Made for Kids".
    match r.ios_producer(video_id).await {
        Ok(s) => match download_file(http, r.ua(Route::IosProducer), &s).await {
            Ok(mp4) => {
                let m4a = crate::m4a::unfragment(&mp4).unwrap_or(mp4);
                return finish(cache, video_id, "m4a", &m4a, s.duration_ms, s.loudness_db, keep);
            }
            Err(e) => refused(&mut refusals, "iOS Producer", e)?,
        },
        Err(e) => refused(&mut refusals, "iOS Producer", e)?,
    }

    Ok(Prepared::Unplayable(refusals.join("; ")))
}

/// La canción para sonar con las rutas de verdad: la descargada si está, si no la de la
/// caché del motor.
pub async fn prepare(video_id: &str, keep: &[&str]) -> anyhow::Result<Prepared> {
    let e = engine()?;
    crate::downloads::prepare_from(&e.downloads, &InnertubeResolver(e), &e.http, &e.cache, video_id, keep).await
}

/// El servidor y el resolver de prueba también los usan las pruebas de las descargas.
#[cfg(test)]
pub(crate) mod tests {
    use std::sync::atomic::{AtomicUsize, Ordering};

    use tokio::io::{AsyncReadExt, AsyncWriteExt};

    use super::*;

    const AAC_TS: &[u8] = include_bytes!("../../../src/hls/testdata/aac.ts");
    const KIB: usize = 1024;

    /// Lo que contesta el servidor de prueba.
    pub(crate) enum Reply {
        Body(Vec<u8>),
        Status(u16),
        /// Anuncia `declared` bytes, manda estos y cierra.
        Cut(Vec<u8>, usize),
    }

    pub(crate) type Handler = Arc<dyn Fn(&str) -> Reply + Send + Sync>;

    /// Un servidor HTTP mínimo en 127.0.0.1; `handler` recibe la ruta con su consulta.
    pub(crate) async fn serve(handler: Handler) -> String {
        let listener = tokio::net::TcpListener::bind("127.0.0.1:0").await.unwrap();
        let addr = listener.local_addr().unwrap();
        tokio::spawn(async move {
            while let Ok((mut sock, _)) = listener.accept().await {
                let handler = handler.clone();
                tokio::spawn(async move {
                    let (mut req, mut buf) = (Vec::new(), [0u8; 4096]);
                    while !req.windows(4).any(|w| w == b"\r\n\r\n") {
                        match sock.read(&mut buf).await {
                            Ok(0) | Err(_) => return,
                            Ok(n) => req.extend_from_slice(&buf[..n]),
                        }
                    }
                    let head = String::from_utf8_lossy(&req).into_owned();
                    let target = head.split_whitespace().nth(1).unwrap_or("/").to_owned();
                    let (status, declared, body) = match handler(&target) {
                        Reply::Body(b) => (200, b.len(), b),
                        Reply::Status(s) => (s, 0, Vec::new()),
                        Reply::Cut(b, declared) => (200, declared, b),
                    };
                    let head = format!("HTTP/1.1 {status} X\r\nContent-Length: {declared}\r\nConnection: close\r\n\r\n");
                    let _ = sock.write_all(head.as_bytes()).await;
                    let _ = sock.write_all(&body).await;
                    let _ = sock.shutdown().await;
                });
            }
        });
        format!("http://{addr}")
    }

    /// El `&range=a-b` de una petición.
    pub(crate) fn range(target: &str) -> (usize, usize) {
        let r = target.split("range=").nth(1).unwrap();
        let (a, b) = r.split_once('-').unwrap();
        (a.parse().unwrap(), b.parse().unwrap())
    }

    fn rejected() -> anyhow::Error {
        innertube::Refused { status: "UNPLAYABLE".into(), reason: "test".into() }.into()
    }

    /// Un resolver que da URLs del servidor de prueba y cuenta las llamadas.
    #[derive(Default)]
    pub(crate) struct Fake {
        pub(crate) file: Option<(String, u64)>,
        pub(crate) segments: Vec<String>,
        pub(crate) calls: AtomicUsize,
    }

    impl Fake {
        pub(crate) fn calls(&self) -> usize {
            self.calls.load(Ordering::SeqCst)
        }
    }

    impl Resolver for Fake {
        async fn progressive(&self, _: &str) -> anyhow::Result<Stream> {
            self.calls.fetch_add(1, Ordering::SeqCst);
            let (url, size) = self.file.clone().ok_or_else(rejected)?;
            Ok(Stream { url, size, duration_ms: 1_000, loudness_db: None, opus: false })
        }

        async fn hls(&self, _: &str) -> anyhow::Result<HlsStream> {
            if self.segments.is_empty() {
                return Err(rejected());
            }
            Ok(HlsStream { segments: self.segments.iter().enumerate().map(|(i, u)| (i as f64 * 10.0, u.clone())).collect(), duration_ms: 20_000, loudness_db: None })
        }

        async fn ios_producer(&self, _: &str) -> anyhow::Result<Stream> {
            Err(rejected())
        }

        fn ua(&self, _: Route) -> &str {
            "test"
        }
    }

    pub(crate) fn cache(name: &str, limit: u64) -> AudioCache {
        let dir = std::env::temp_dir().join(format!("ytm-mobile-audio-{name}-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        std::fs::create_dir_all(&dir).unwrap();
        AudioCache::new(dir, limit)
    }

    pub(crate) fn pattern(len: usize) -> Vec<u8> {
        (0..len).map(|i| (i % 251) as u8).collect()
    }

    /// Sirve `body` por rangos en `/f`.
    pub(crate) fn serving(body: Vec<u8>) -> Handler {
        Arc::new(move |t: &str| {
            let (a, b) = range(t);
            Reply::Body(body[a..=b].to_vec())
        })
    }

    #[tokio::test]
    async fn progressive_downloads_whole_file_by_ranges() {
        let body = pattern(700 * KIB);
        let srv = serve(serving(body.clone())).await;
        let fake = Fake { file: Some((format!("{srv}/f?x=1"), body.len() as u64)), ..Default::default() };
        let cache = cache("ranges", u64::MAX);
        let Prepared::File(f) = prepare_with(&fake, &reqwest::Client::new(), &cache, "id1", &[]).await.unwrap() else { panic!() };
        assert_eq!(std::fs::read(&f.path).unwrap(), body);
        assert!(f.path.ends_with("id1.m4a"));
    }

    #[tokio::test]
    async fn refused_past_1mib_falls_back_to_hls_adts() {
        let srv = serve(Arc::new(|t: &str| {
            if t.starts_with("/seg") {
                return Reply::Body(AAC_TS.to_vec());
            }
            let (a, b) = range(t);
            if a >= 1024 * KIB { Reply::Status(403) } else { Reply::Body(vec![0; b - a + 1]) }
        }))
        .await;
        let fake = Fake { file: Some((format!("{srv}/f?x=1"), 2 * 1024 * 1024)), segments: vec![format!("{srv}/seg1"), format!("{srv}/seg2")], ..Default::default() };
        let cache = cache("hls", u64::MAX);
        let Prepared::File(f) = prepare_with(&fake, &reqwest::Client::new(), &cache, "id2", &[]).await.unwrap() else { panic!() };
        assert!(f.path.ends_with("id2.aac"));
        let audio = std::fs::read(&f.path).unwrap();
        assert_eq!(audio.len(), 2 * 1379);
        // La palabra de sincronía de ADTS.
        assert_eq!((audio[0], audio[1] & 0xF6), (0xFF, 0xF0));
        assert!(!cache.path_for("id2", "m4a").exists());
        assert!(!cache.path_for("id2", "m4a.part").exists());
    }

    #[tokio::test]
    async fn all_routes_refused_is_unplayable() {
        let cache = cache("unplayable", u64::MAX);
        let p = prepare_with(&Fake::default(), &reqwest::Client::new(), &cache, "id3", &[]).await.unwrap();
        assert!(matches!(p, Prepared::Unplayable(_)), "{p:?}");
    }

    #[tokio::test]
    async fn connection_dropped_midway_leaves_no_file() {
        let body = pattern(700 * KIB);
        let srv = serve(Arc::new(move |t: &str| {
            let (a, b) = range(t);
            // La conexión se corta a los 300 KiB del archivo.
            if b >= 300 * KIB { Reply::Cut(body[a..(300 * KIB).max(a)].to_vec(), b - a + 1) } else { Reply::Body(body[a..=b].to_vec()) }
        }))
        .await;
        let fake = Fake { file: Some((format!("{srv}/f?x=1"), 700 * KIB as u64)), ..Default::default() };
        let cache = cache("dropped", u64::MAX);
        assert!(prepare_with(&fake, &reqwest::Client::new(), &cache, "id4", &[]).await.is_err());
        assert!(cache.lookup("id4").is_none());
        assert!(std::fs::read_dir(cache.dir()).unwrap().next().is_none());
    }

    #[tokio::test]
    async fn cache_hit_does_not_resolve() {
        let body = pattern(100 * KIB);
        let srv = serve(serving(body.clone())).await;
        let fake = Fake { file: Some((format!("{srv}/f?x=1"), body.len() as u64)), ..Default::default() };
        let (cache, http) = (cache("hit", u64::MAX), reqwest::Client::new());
        prepare_with(&fake, &http, &cache, "id5", &[]).await.unwrap();
        prepare_with(&fake, &http, &cache, "id5", &[]).await.unwrap();
        assert_eq!(fake.calls(), 1);
    }

    #[tokio::test]
    async fn fragmented_mp4_is_saved_plain() {
        use crate::m4a::tests::{fragmented, samples};
        let body = fragmented(&[samples(10, 1), samples(12, 2)]);
        let srv = serve(serving(body.clone())).await;
        let fake = Fake { file: Some((format!("{srv}/f?x=1"), body.len() as u64)), ..Default::default() };
        let cache = cache("plain", u64::MAX);
        let Prepared::File(f) = prepare_with(&fake, &reqwest::Client::new(), &cache, "id6", &[]).await.unwrap() else { panic!() };
        assert!(crate::m4a::is_fragmented(&body_file(&cache, &body)).unwrap());
        assert!(!crate::m4a::is_fragmented(&f.path).unwrap());
    }

    /// `body` en un archivo aparte, para comparar.
    fn body_file(cache: &AudioCache, body: &[u8]) -> PathBuf {
        let p = cache.dir().join("original.mp4");
        std::fs::write(&p, body).unwrap();
        p
    }

    #[test]
    fn evict_removes_oldest_but_never_kept() {
        let cache = cache("evict", 900);
        let now = SystemTime::now();
        for (i, id) in ["old", "mid", "new"].iter().enumerate() {
            let path = cache.path_for(id, "m4a");
            std::fs::write(&path, [0u8; 400]).unwrap();
            let at = now - Duration::from_secs(300 - i as u64 * 100);
            std::fs::File::options().write(true).open(&path).unwrap().set_modified(at).unwrap();
        }
        cache.evict(&["old"]);
        assert!(cache.lookup("old").is_some());
        assert!(cache.lookup("mid").is_none());
        assert!(cache.lookup("new").is_some());
    }

    #[test]
    fn blocks_start_small_and_cover_the_file() {
        assert_eq!(block_ranges(100), vec![(0, 99)]);
        assert_eq!(block_ranges(FIRST + BLOCK + 1), vec![(0, FIRST - 1), (FIRST, FIRST + BLOCK - 1), (FIRST + BLOCK, FIRST + BLOCK)]);
    }
}
