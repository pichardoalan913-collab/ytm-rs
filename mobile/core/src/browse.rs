//! Navegar YouTube Music: buscar, Inicio, álbumes, playlists, artistas, radio y la
//! biblioteca, con las funciones de `ytm.rs` tal cual.

use crate::backend::Library;
use crate::dto::{AccountDto, ArtistDto, CollectionDto, LibraryDto, SearchDto, ShelfDto, TrackDto, cards, tracks};
use crate::engine::{auth, engine};
use crate::ytm::{self, Filter};

/// Las canciones y las mejores coincidencias de álbumes, artistas y playlists. Si solo
/// fallan las tarjetas, se devuelven las canciones.
pub async fn search(q: &str) -> anyhow::Result<SearchDto> {
    let e = engine()?;
    let a = auth(e);
    let (songs, albums, artists, playlists) = tokio::join!(
        ytm::search_songs(&e.api, q, a),
        ytm::search_cards(&e.api, q, Filter::Albums, a),
        ytm::search_cards(&e.api, q, Filter::Artists, a),
        ytm::search_cards(&e.api, q, Filter::Playlists, a),
    );
    let or_empty = |r: anyhow::Result<Vec<_>>, what: &str| {
        r.inspect_err(|err| log::warn!("buscar {what}: {err:#}")).unwrap_or_default()
    };
    Ok(SearchDto {
        songs: tracks(&songs?),
        albums: cards(&or_empty(albums, "álbumes")),
        artists: cards(&or_empty(artists, "artistas")),
        playlists: cards(&or_empty(playlists, "playlists")),
    })
}

/// Las repisas de Inicio.
pub async fn home() -> anyhow::Result<Vec<ShelfDto>> {
    let e = engine()?;
    Ok(ytm::home(&e.api, None, auth(e)).await?.shelves.iter().map(ShelfDto::from).collect())
}

pub async fn album(id: &str) -> anyhow::Result<CollectionDto> {
    let e = engine()?;
    Ok(CollectionDto::from(&ytm::album(&e.api, id).await?))
}

/// Una playlist, hasta 500 canciones.
pub async fn playlist(id: &str) -> anyhow::Result<CollectionDto> {
    let e = engine()?;
    Ok(CollectionDto::from(&ytm::playlist(&e.api, id, auth(e), Some(500)).await?))
}

pub async fn artist(id: &str) -> anyhow::Result<ArtistDto> {
    let e = engine()?;
    Ok(ArtistDto::from(&ytm::artist(&e.api, id, auth(e)).await?))
}

/// La radio de una canción: hasta 50.
pub async fn radio(video_id: &str) -> anyhow::Result<Vec<TrackDto>> {
    let e = engine()?;
    Ok(tracks(&ytm::radio(&e.api, video_id, None, auth(e), 50).await?))
}

/// Las playlists, los álbumes guardados y los artistas a los que la cuenta se suscribió.
/// Lo que no cargue queda vacío; si no carga nada, es un error.
pub async fn library() -> anyhow::Result<LibraryDto> {
    let e = engine()?;
    anyhow::ensure!(auth(e), "sin sesión");
    let (playlists, albums, artists) = tokio::join!(ytm::saved_playlists(&e.api), ytm::saved_albums(&e.api), ytm::subscribed_artists(&e.api));
    if let (Err(err), Err(_), Err(_)) = (&playlists, &albums, &artists) {
        anyhow::bail!("no cargó la biblioteca: {err:#}");
    }
    let (playlists_failed, albums_failed, artists_failed) = (playlists.is_err(), albums.is_err(), artists.is_err());
    let library = Library {
        playlists: playlists.unwrap_or_default(),
        albums: albums.unwrap_or_default(),
        podcasts: Vec::new(),
        artists: artists.unwrap_or_default(),
        playlists_failed,
        albums_failed,
        artists_failed,
    };
    Ok(LibraryDto::from(&library))
}

/// "Me gusta": hasta 500 canciones.
pub async fn liked_songs() -> anyhow::Result<Vec<TrackDto>> {
    let e = engine()?;
    anyhow::ensure!(auth(e), "sin sesión");
    Ok(tracks(&ytm::playlist(&e.api, "LM", true, Some(500)).await?.tracks))
}

pub async fn set_like(video_id: &str, like: bool) -> anyhow::Result<()> {
    let e = engine()?;
    anyhow::ensure!(auth(e), "sin sesión");
    ytm::set_like(&e.api, video_id, like).await
}

/// El nombre y la foto de la cuenta; `None` sin sesión.
pub async fn account() -> anyhow::Result<Option<AccountDto>> {
    let e = engine()?;
    if !auth(e) {
        return Ok(None);
    }
    let (name, photo_url) = ytm::account(&e.api).await?;
    Ok(Some(AccountDto { name: name.unwrap_or_default(), photo_url }))
}
