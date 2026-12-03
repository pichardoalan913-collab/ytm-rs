//! Las letras de una canción, de las fuentes de ytm-rs en la PC menos Better Lyrics, que
//! pide resolver un reto de Turnstile en una ventana web (ver `shim::turnstile`): quedan
//! Unison, LRCLib, QQ Music, KuGou, NetEase (si se enciende) y las de YouTube Music.

use std::collections::HashMap;

use serde::{Deserialize, Serialize};

use crate::dto::TrackDto;
use crate::engine::engine;
use crate::lyrics::{self, LyricsSet, Provider, SyncKind};
use crate::model::{Link, Track};
use crate::ytm;

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct LyricLineDto {
    pub start_ms: i32,
    pub end_ms: i32,
    /// Vacío en un tramo sin letra (solo música).
    pub text: String,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct LyricsDto {
    /// Con tiempos: la app resalta la línea que suena.
    pub synced: bool,
    pub lines: Vec<LyricLineDto>,
    /// De dónde son, para darle el crédito.
    pub source: String,
}

/// Better Lyrics no: pide el token de Turnstile. Las de Musixmatch guardadas tampoco: son
/// de las descargas de la PC.
const LEFT_OUT: [Provider; 3] = [Provider::BLyricsRich, Provider::BLyricsSynced, Provider::MusixmatchSaved];

/// El orden de ytm-rs, todas encendidas.
pub(crate) fn order() -> Vec<(Provider, bool)> {
    Provider::ALL.into_iter().filter(|p| !LEFT_OUT.contains(p)).map(|p| (p, true)).collect()
}

/// La mejor letra del conjunto, en el orden `order`, como la elige ytm-rs.
pub(crate) fn lyrics_from_set(order: &[(Provider, bool)], video_id: &str, set: &LyricsSet) -> Option<LyricsDto> {
    let provider = lyrics::choose(order, &HashMap::new(), video_id, set)?;
    let l = set.get(provider)?;
    Some(LyricsDto {
        synced: provider.sync() != SyncKind::Unsynced && l.sync != lyrics::Sync::None,
        lines: l.lines.iter().map(|line| LyricLineDto { start_ms: line.start, end_ms: line.end(), text: line.text.clone() }).collect(),
        source: provider.name().to_owned(),
    })
}

/// La canción como la tiene el motor, para armar la búsqueda de letras igual que ytm-rs.
fn track_of(t: &TrackDto) -> Track {
    Track {
        id: t.video_id.clone(),
        title: t.title.clone(),
        artists: t.artist_names.iter().map(|name| Link { name: name.clone(), id: None }).collect(),
        album: t.album.clone().map(|name| Link { name, id: t.album_id.clone() }),
        duration: t.duration_ms.map(|ms| (ms / 1000) as u32),
        ..Default::default()
    }
}

/// La letra de una canción: la guardada al descargarla (sin red), o la de las fuentes.
pub async fn lyrics(t: &TrackDto) -> anyhow::Result<Option<LyricsDto>> {
    if let Some(saved) = engine()?.downloads.saved_lyrics(&t.video_id) {
        return Ok(Some(saved));
    }
    fetch(t).await
}

/// La letra de las fuentes, o None si ninguna la tiene. Sin duración (algunas filas de
/// Inicio) solo salen letras sin tiempos: la app pone la del reproductor.
pub async fn fetch(t: &TrackDto) -> anyhow::Result<Option<LyricsDto>> {
    let e = engine()?;
    let track = track_of(t);
    let artist = track.artist_line();
    let (bare_song, main_artist) = ytm::lyrics_names(&track);
    let query = lyrics::Query {
        video_id: &track.id,
        song: &track.title,
        artist: &artist,
        album: track.album.as_ref().map(|a| a.name.as_str()),
        duration: track.duration,
        bare_song: &bare_song,
        main_artist: &main_artist,
    };
    let set = e.lyrics.fetch(&query, ytm::lyrics(&e.api, &track.id)).await?;
    Ok(lyrics_from_set(&order(), &track.id, &set))
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::lyrics::{Line, Lyrics};

    fn set_with(provider: Provider, lines: Vec<Line>) -> LyricsSet {
        let sync = if lines.iter().all(|l| l.start == 0) { lyrics::Sync::None } else { lyrics::Sync::Line };
        LyricsSet { sources: vec![Lyrics { lines, sync, provider, language: None, songwriters: vec![], unison: None }] }
    }

    /// Líneas con tiempo, cada una hasta la siguiente (la última, un segundo).
    fn lines(timed: &[(i32, &str)]) -> Vec<Line> {
        timed
            .iter()
            .enumerate()
            .map(|(i, (start, text))| {
                let end = timed.get(i + 1).map_or(start + 1000, |next| next.0);
                Line { start: *start, dur: end - start, text: (*text).into(), ..Default::default() }
            })
            .collect()
    }

    fn plain(text: &str) -> Vec<Line> {
        text.lines().map(|t| Line { text: t.into(), ..Default::default() }).collect()
    }

    #[test]
    fn picks_synced_lrclib_when_only_source() {
        let set = set_with(Provider::LrclibSynced, lines(&[(1000, "hola"), (2500, "mundo")]));
        let d = lyrics_from_set(&order(), "v", &set).unwrap();
        assert!(d.synced);
        assert_eq!(d.lines[1].start_ms, 2500);
        assert_eq!(d.lines[0].end_ms, 2500);
        assert_eq!(d.lines[0].text, "hola");
        assert_eq!(d.source, "LRCLib");
    }

    #[test]
    fn blyrics_never_chosen() {
        let set = set_with(Provider::BLyricsSynced, lines(&[(0, "x"), (500, "y")]));
        assert!(lyrics_from_set(&order(), "v", &set).is_none());
    }

    #[test]
    fn plain_youtube_is_not_synced() {
        let set = set_with(Provider::YoutubePlain, plain("a\nb"));
        let d = lyrics_from_set(&order(), "v", &set).unwrap();
        assert!(!d.synced);
        assert_eq!(d.lines.len(), 2);
        assert_eq!(d.source, "YouTube Music");
    }

    #[test]
    fn earlier_source_in_order_wins() {
        let mut set = set_with(Provider::LrclibSynced, lines(&[(1000, "lrclib")]));
        set.sources.extend(set_with(Provider::UnisonSynced, lines(&[(1000, "unison")])).sources);
        assert_eq!(lyrics_from_set(&order(), "v", &set).unwrap().source, "Unison");
    }

    #[test]
    fn order_is_upstreams_without_better_lyrics() {
        let order = order();
        assert_eq!(order.first(), Some(&(Provider::UnisonRich, true)));
        assert_eq!(order.last(), Some(&(Provider::YoutubePlain, true)));
        assert!(order.iter().all(|(p, on)| *on && !LEFT_OUT.contains(p)));
        assert_eq!(order.len(), Provider::ALL.len() - 2);
    }

    #[test]
    fn lyrics_names_keep_an_artist_with_a_comma() {
        let t = TrackDto {
            video_id: "v".into(),
            title: "Tyler, The Creator - EARFQUAKE".into(),
            artists: "Tyler, The Creator".into(),
            artist_names: vec!["Tyler, The Creator".into()],
            album: None,
            album_id: None,
            duration_ms: Some(190_500),
            thumb_url: None,
            playable: true,
        };
        let track = track_of(&t);
        assert_eq!(track.duration, Some(190));
        assert_eq!(ytm::lyrics_names(&track), ("EARFQUAKE".to_owned(), "Tyler, The Creator".to_owned()));
    }
}
