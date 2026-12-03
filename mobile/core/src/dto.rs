//! Lo que la app recibe del motor: datos planos, sin los tipos de `model.rs`, que
//! [`crate::ffi`] pasa a Dart en JSON.

use serde::{Deserialize, Serialize};

use crate::backend::{ArtistPage, Collection, Library};
use crate::backend::ArtistReleaseLoad;
use crate::model::{Card, Shelf, ShelfKind, Target, Thumb, Track};

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct TrackDto {
    pub video_id: String,
    pub title: String,
    /// Los artistas en una línea, como los muestra la app.
    pub artists: String,
    /// Cada artista por separado: un nombre puede tener comas ("Tyler, The Creator").
    pub artist_names: Vec<String>,
    pub album: Option<String>,
    pub album_id: Option<String>,
    pub duration_ms: Option<u64>,
    pub thumb_url: Option<String>,
    pub playable: bool,
}

#[derive(Clone, Debug, PartialEq, Serialize)]
#[serde(tag = "kind", rename_all = "snake_case")]
pub enum TargetDto {
    Song { video_id: String },
    Album { id: String },
    Playlist { id: String },
    Artist { id: String },
    Other,
}

#[derive(Clone, Debug, PartialEq, Serialize)]
pub struct CardDto {
    pub title: String,
    pub subtitle: String,
    pub thumb_url: Option<String>,
    pub target: TargetDto,
}

#[derive(Clone, Debug, PartialEq, Serialize)]
pub struct ShelfDto {
    pub title: String,
    pub tracks: Vec<TrackDto>,
    pub cards: Vec<CardDto>,
}

#[derive(Clone, Debug, PartialEq, Serialize)]
pub struct SearchDto {
    pub songs: Vec<TrackDto>,
    pub albums: Vec<CardDto>,
    pub artists: Vec<CardDto>,
    pub playlists: Vec<CardDto>,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct CollectionDto {
    pub id: String,
    pub title: String,
    pub subtitle: String,
    pub thumb_url: Option<String>,
    pub tracks: Vec<TrackDto>,
    pub mix: Option<String>,
}

#[derive(Clone, Debug, PartialEq, Serialize)]
pub struct ArtistDto {
    pub id: String,
    pub name: String,
    pub thumb_url: Option<String>,
    pub top: Vec<TrackDto>,
    pub albums: Vec<CardDto>,
    pub singles: Vec<CardDto>,
    pub mix: Option<String>,
}

#[derive(Clone, Debug, PartialEq, Serialize)]
pub struct LibraryDto {
    pub playlists: Vec<CardDto>,
    pub albums: Vec<CardDto>,
    pub artists: Vec<CardDto>,
}

#[derive(Clone, Debug, PartialEq, Serialize)]
pub struct AccountDto {
    pub name: String,
    pub photo_url: Option<String>,
}

/// La miniatura más grande.
fn biggest(thumbs: &[Thumb]) -> Option<String> {
    thumbs.iter().max_by_key(|t| t.width).map(|t| t.url.clone())
}

pub(crate) fn tracks(list: &[Track]) -> Vec<TrackDto> {
    list.iter().map(TrackDto::from).collect()
}

pub(crate) fn cards(list: &[Card]) -> Vec<CardDto> {
    list.iter().map(CardDto::from).collect()
}

impl From<&Track> for TrackDto {
    fn from(t: &Track) -> Self {
        Self {
            video_id: t.id.clone(),
            title: t.title.clone(),
            artists: t.artist_line(),
            artist_names: t.artists.iter().map(|a| a.name.clone()).collect(),
            album: t.album.as_ref().map(|a| a.name.clone()),
            album_id: t.album.as_ref().and_then(|a| a.id.clone()),
            duration_ms: t.duration.map(|s| u64::from(s) * 1000),
            thumb_url: biggest(&t.thumbs),
            playable: !t.id.is_empty(),
        }
    }
}

impl From<&Target> for TargetDto {
    fn from(t: &Target) -> Self {
        match t {
            Target::Song(track) if !track.id.is_empty() => TargetDto::Song { video_id: track.id.clone() },
            Target::Song(_) => TargetDto::Other,
            Target::Album(id) => TargetDto::Album { id: id.clone() },
            Target::Playlist(id) => TargetDto::Playlist { id: id.clone() },
            Target::Artist(id) => TargetDto::Artist { id: id.clone() },
        }
    }
}

impl From<&Card> for CardDto {
    fn from(c: &Card) -> Self {
        Self { title: c.title.clone(), subtitle: c.subtitle.clone(), thumb_url: biggest(&c.thumbs), target: TargetDto::from(&c.target) }
    }
}

impl From<&Shelf> for ShelfDto {
    fn from(s: &Shelf) -> Self {
        let (tracks, cards) = match &s.kind {
            ShelfKind::Songs { tracks: list, .. } => (tracks(list), Vec::new()),
            ShelfKind::Cards(list) => (Vec::new(), cards(list)),
        };
        Self { title: s.title.clone(), tracks, cards }
    }
}

impl From<&Collection> for CollectionDto {
    fn from(c: &Collection) -> Self {
        Self {
            id: c.id.clone(),
            title: c.title.clone(),
            subtitle: c.subtitle.clone(),
            thumb_url: biggest(&c.thumbs),
            tracks: tracks(&c.tracks),
            mix: c.mix.clone(),
        }
    }
}

impl From<&ArtistPage> for ArtistDto {
    fn from(a: &ArtistPage) -> Self {
        let (mut albums, mut singles) = (Vec::new(), Vec::new());
        for shelf in &a.releases {
            // La fuente dice si son sencillos; una lista sin más páginas ya no la trae, y
            // entonces lo dice su título, como en `ytm::artist` ("Singles & EPs").
            let single = match &shelf.load {
                ArtistReleaseLoad::Ready(s) | ArtistReleaseLoad::Loading(s) | ArtistReleaseLoad::Failed(s) => s.single,
                ArtistReleaseLoad::Exhausted => shelf.title.starts_with("Single"),
            };
            let into = if single { &mut singles } else { &mut albums };
            into.extend(cards(&shelf.cards));
        }
        Self { id: a.id.clone(), name: a.name.clone(), thumb_url: biggest(&a.banner), top: tracks(&a.top), albums, singles, mix: a.mix.clone() }
    }
}

impl From<&Library> for LibraryDto {
    fn from(l: &Library) -> Self {
        Self { playlists: cards(&l.playlists), albums: cards(&l.albums), artists: cards(&l.artists) }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn thumb(width: u32, url: &str) -> Thumb {
        Thumb { url: url.into(), width, height: width }
    }

    fn track_with(artists: &[&str], thumbs: &[(u32, &str)]) -> Track {
        Track {
            id: "v".into(),
            title: "t".into(),
            artists: artists.iter().map(|a| crate::model::Link { name: (*a).into(), id: None }).collect(),
            thumbs: thumbs.iter().map(|(w, u)| thumb(*w, u)).collect(),
            duration: Some(90),
            ..Default::default()
        }
    }

    fn card(target: Target) -> Card {
        Card { title: "c".into(), subtitle: String::new(), thumbs: Vec::new(), target, round: false, links: Vec::new(), album: None }
    }

    #[test]
    fn track_dto_joins_artists_and_takes_biggest_thumb() {
        let d = TrackDto::from(&track_with(&["A", "B"], &[(60, "s"), (544, "b"), (120, "m")]));
        assert_eq!(d.artists, "A, B");
        assert_eq!(d.artist_names, ["A", "B"]);
        assert_eq!(d.thumb_url.as_deref(), Some("b"));
        assert_eq!(d.duration_ms, Some(90_000));
    }

    #[test]
    fn card_target_album() {
        assert_eq!(CardDto::from(&card(Target::Album("MPREx".into()))).target, TargetDto::Album { id: "MPREx".into() });
    }

    #[test]
    fn card_target_song_is_its_video_id() {
        let song = card(Target::Song(track_with(&["A"], &[])));
        assert_eq!(CardDto::from(&song).target, TargetDto::Song { video_id: "v".into() });
    }

    #[test]
    fn shelf_of_songs_has_tracks_not_cards() {
        let s = Shelf { title: "Quick picks".into(), strapline: None, strap_thumb: None, own: false, kind: ShelfKind::Songs { tracks: vec![track_with(&["A"], &[])], rows: 4 } };
        let d = ShelfDto::from(&s);
        assert_eq!((d.tracks.len(), d.cards.len()), (1, 0));
    }

    #[test]
    fn engine_before_init_is_error() {
        assert!(crate::engine::engine().is_err());
    }
}
