// Lo que devuelve el motor, tal como lo manda en JSON `mobile/core/src/ffi.rs`: los
// mismos nombres que en `mobile/core/src/dto.rs`.

Map<String, Object?> _map(Object? v) => v as Map<String, Object?>;

List<T> _list<T>(Object? v, T Function(Map<String, Object?>) item) =>
    [for (final e in (v as List<Object?>? ?? const [])) item(_map(e))];

int? _int(Object? v) => (v as num?)?.toInt();

class TrackDto {
  const TrackDto({
    required this.videoId,
    required this.title,
    required this.artists,
    this.artistNames = const [],
    this.album,
    this.albumId,
    this.durationMs,
    this.thumbUrl,
    this.playable = true,
  });

  factory TrackDto.fromJson(Map<String, Object?> j) => TrackDto(
        videoId: j['video_id'] as String,
        title: j['title'] as String,
        artists: j['artists'] as String,
        artistNames: [for (final a in (j['artist_names'] as List<Object?>? ?? const [])) a as String],
        album: j['album'] as String?,
        albumId: j['album_id'] as String?,
        durationMs: _int(j['duration_ms']),
        thumbUrl: j['thumb_url'] as String?,
        playable: j['playable'] as bool? ?? true,
      );

  final String videoId;
  final String title;

  /// Los artistas en una línea.
  final String artists;
  final List<String> artistNames;
  final String? album;
  final String? albumId;
  final int? durationMs;
  final String? thumbUrl;
  final bool playable;

  Map<String, Object?> toJson() => {
        'video_id': videoId,
        'title': title,
        'artists': artists,
        'artist_names': artistNames,
        'album': album,
        'album_id': albumId,
        'duration_ms': durationMs,
        'thumb_url': thumbUrl,
        'playable': playable,
      };
}

/// Adónde lleva una tarjeta.
sealed class TargetDto {
  const TargetDto();

  factory TargetDto.fromJson(Map<String, Object?> j) => switch (j['kind']) {
        'song' => SongTarget(j['video_id'] as String),
        'album' => AlbumTarget(j['id'] as String),
        'playlist' => PlaylistTarget(j['id'] as String),
        'artist' => ArtistTarget(j['id'] as String),
        _ => const OtherTarget(),
      };
}

class SongTarget extends TargetDto {
  const SongTarget(this.videoId);
  final String videoId;
}

class AlbumTarget extends TargetDto {
  const AlbumTarget(this.id);
  final String id;
}

class PlaylistTarget extends TargetDto {
  const PlaylistTarget(this.id);
  final String id;
}

class ArtistTarget extends TargetDto {
  const ArtistTarget(this.id);
  final String id;
}

class OtherTarget extends TargetDto {
  const OtherTarget();
}

class CardDto {
  const CardDto({required this.title, this.subtitle = '', this.thumbUrl, this.target = const OtherTarget()});

  factory CardDto.fromJson(Map<String, Object?> j) => CardDto(
        title: j['title'] as String,
        subtitle: j['subtitle'] as String? ?? '',
        thumbUrl: j['thumb_url'] as String?,
        target: TargetDto.fromJson(_map(j['target'])),
      );

  final String title;
  final String subtitle;
  final String? thumbUrl;
  final TargetDto target;
}

class ShelfDto {
  const ShelfDto({required this.title, this.tracks = const [], this.cards = const []});

  factory ShelfDto.fromJson(Map<String, Object?> j) => ShelfDto(
        title: j['title'] as String,
        tracks: _list(j['tracks'], TrackDto.fromJson),
        cards: _list(j['cards'], CardDto.fromJson),
      );

  final String title;
  final List<TrackDto> tracks;
  final List<CardDto> cards;
}

class SearchDto {
  const SearchDto({this.songs = const [], this.albums = const [], this.artists = const [], this.playlists = const []});

  factory SearchDto.fromJson(Map<String, Object?> j) => SearchDto(
        songs: _list(j['songs'], TrackDto.fromJson),
        albums: _list(j['albums'], CardDto.fromJson),
        artists: _list(j['artists'], CardDto.fromJson),
        playlists: _list(j['playlists'], CardDto.fromJson),
      );

  final List<TrackDto> songs;
  final List<CardDto> albums;
  final List<CardDto> artists;
  final List<CardDto> playlists;
}

/// Un álbum o una playlist.
class CollectionDto {
  const CollectionDto({required this.id, required this.title, this.subtitle = '', this.thumbUrl, this.tracks = const [], this.mix});

  factory CollectionDto.fromJson(Map<String, Object?> j) => CollectionDto(
        id: j['id'] as String,
        title: j['title'] as String,
        subtitle: j['subtitle'] as String? ?? '',
        thumbUrl: j['thumb_url'] as String?,
        tracks: _list(j['tracks'], TrackDto.fromJson),
        mix: j['mix'] as String?,
      );

  final String id;
  final String title;
  final String subtitle;
  final String? thumbUrl;
  final List<TrackDto> tracks;

  /// La playlist de la radio de la colección, si tiene.
  final String? mix;

  Map<String, Object?> toJson() => {
        'id': id,
        'title': title,
        'subtitle': subtitle,
        'thumb_url': thumbUrl,
        'tracks': [for (final t in tracks) t.toJson()],
        'mix': mix,
      };
}

class ArtistDto {
  const ArtistDto({
    required this.id,
    required this.name,
    this.thumbUrl,
    this.top = const [],
    this.albums = const [],
    this.singles = const [],
    this.mix,
  });

  factory ArtistDto.fromJson(Map<String, Object?> j) => ArtistDto(
        id: j['id'] as String,
        name: j['name'] as String,
        thumbUrl: j['thumb_url'] as String?,
        top: _list(j['top'], TrackDto.fromJson),
        albums: _list(j['albums'], CardDto.fromJson),
        singles: _list(j['singles'], CardDto.fromJson),
        mix: j['mix'] as String?,
      );

  final String id;
  final String name;
  final String? thumbUrl;
  final List<TrackDto> top;
  final List<CardDto> albums;
  final List<CardDto> singles;
  final String? mix;
}

class LibraryDto {
  const LibraryDto({this.playlists = const [], this.albums = const [], this.artists = const []});

  factory LibraryDto.fromJson(Map<String, Object?> j) => LibraryDto(
        playlists: _list(j['playlists'], CardDto.fromJson),
        albums: _list(j['albums'], CardDto.fromJson),
        artists: _list(j['artists'], CardDto.fromJson),
      );

  final List<CardDto> playlists;
  final List<CardDto> albums;
  final List<CardDto> artists;
}

class AccountDto {
  const AccountDto({required this.name, this.photoUrl});

  factory AccountDto.fromJson(Map<String, Object?> j) => AccountDto(name: j['name'] as String, photoUrl: j['photo_url'] as String?);

  final String name;
  final String? photoUrl;
}

/// Una canción lista para reproducir desde su archivo, o que YouTube no da sin sesión.
sealed class PreparedDto {
  const PreparedDto();

  factory PreparedDto.fromJson(Map<String, Object?> j) => switch (j['kind']) {
        'file' => PreparedFile(
            path: j['path'] as String,
            durationMs: _int(j['duration_ms']) ?? 0,
            loudnessDb: (j['loudness_db'] as num?)?.toDouble(),
          ),
        _ => PreparedUnplayable(j['reason'] as String? ?? ''),
      };
}

class PreparedFile extends PreparedDto {
  const PreparedFile({required this.path, this.durationMs = 0, this.loudnessDb});
  final String path;

  /// 0 cuando salió de la caché: el reproductor la lee del archivo.
  final int durationMs;

  /// Cuánto más fuerte que el objetivo de YouTube (-14 LUFS) suena.
  final double? loudnessDb;
}

class PreparedUnplayable extends PreparedDto {
  const PreparedUnplayable(this.reason);
  final String reason;
}

class LyricLineDto {
  const LyricLineDto({required this.startMs, required this.endMs, required this.text});

  factory LyricLineDto.fromJson(Map<String, Object?> j) =>
      LyricLineDto(startMs: _int(j['start_ms']) ?? 0, endMs: _int(j['end_ms']) ?? 0, text: j['text'] as String? ?? '');

  final int startMs;
  final int endMs;
  final String text;
}

class LyricsDto {
  const LyricsDto({required this.synced, required this.lines, required this.source});

  factory LyricsDto.fromJson(Map<String, Object?> j) =>
      LyricsDto(synced: j['synced'] as bool? ?? false, lines: _list(j['lines'], LyricLineDto.fromJson), source: j['source'] as String? ?? '');

  final bool synced;
  final List<LyricLineDto> lines;
  final String source;
}

/// Cómo terminó la descarga de una canción.
enum DownloadOutcome {
  saved,
  alreadyThere,

  /// YouTube no la da sin sesión.
  unplayable;

  static DownloadOutcome fromJson(Map<String, Object?> j) => switch (j['kind']) {
        'saved' => saved,
        'already_there' => alreadyThere,
        _ => unplayable,
      };
}

/// Todo lo descargado.
class DownloadsDto {
  const DownloadsDto({this.tracks = const [], this.lists = const [], this.bytes = 0});

  factory DownloadsDto.fromJson(Map<String, Object?> j) => DownloadsDto(
        tracks: _list(j['tracks'], TrackDto.fromJson),
        lists: _list(j['lists'], CardDto.fromJson),
        bytes: _int(j['bytes']) ?? 0,
      );

  final List<TrackDto> tracks;
  final List<CardDto> lists;

  /// Lo que ocupan, en bytes.
  final int bytes;
}

/// Algo guardado en el Llavero, para dárselo al motor al abrir.
class VaultEntryDto {
  const VaultEntryDto({required this.key, required this.value});
  final String key;
  final List<int> value;
}

/// Lo que cambió en el vault del motor; `value` null si se borró.
class VaultChangeDto {
  const VaultChangeDto({required this.key, this.value});
  final String key;
  final List<int>? value;
}
