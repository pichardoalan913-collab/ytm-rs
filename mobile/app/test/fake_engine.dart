import 'dart:async';

import 'package:ytm_mobile/engine/dto.dart';
import 'package:ytm_mobile/engine/music_engine.dart';

TrackDto track(String id, String title, {String artist = 'Bad Bunny'}) =>
    TrackDto(videoId: id, title: title, artists: artist, artistNames: [artist]);

/// Un motor con datos fijos que anota lo que se le pide ("search:titi"). Las canciones
/// de `unplayable` YouTube no las da; las de `networkError` fallan por la red. Con
/// `homeFailsOnce`, Inicio falla la primera vez, como sin conexión. Con `offline`, todo
/// lo que va a la red falla y solo suenan las de `downloaded`. Mientras haya
/// `downloadGate`, cada descarga espera a que se complete.
class FakeEngine implements MusicEngine {
  FakeEngine({
    this.songs = const [],
    this.shelves = const [],
    this.unplayable = const {},
    this.networkError = const {},
    this.signedIn = false,
    this.homeFailsOnce = false,
    this.signedOutOnce = false,
    this.vaultChanges = const [],
    this.offline = false,
    List<TrackDto> downloaded = const [],
  }) {
    for (final t in downloaded) {
      saved[t.videoId] = t;
    }
  }

  final List<TrackDto> songs;
  final List<ShelfDto> shelves;
  final Set<String> unplayable;
  final Set<String> networkError;
  final bool signedIn;
  final bool homeFailsOnce;

  /// Google cerró la sesión: `takeSignedOut` da true la primera vez.
  final bool signedOutOnce;

  /// Lo que `takeVaultChanges` da la primera vez (cookies rotadas).
  final List<VaultChangeDto> vaultChanges;
  final bool offline;
  final calls = <String>[];

  /// Las descargadas, por videoId.
  final saved = <String, TrackDto>{};

  /// Los álbumes y playlists descargados: la lista y si es un álbum.
  final savedLists = <String, (CollectionDto, bool)>{};
  Completer<void>? downloadGate;
  bool _homeFailed = false;
  bool _signedOutTaken = false;
  bool _vaultTaken = false;

  @override
  Future<void> initEngine({
    required String dataDir,
    required String cacheDir,
    required int cacheLimitMb,
    List<VaultEntryDto> vault = const [],
    String? hl,
    String? gl,
  }) async =>
      calls.add('init');

  @override
  Future<SearchDto> search(String query) async {
    calls.add('search:$query');
    _network();
    return SearchDto(songs: songs);
  }

  @override
  Future<List<ShelfDto>> home() async {
    calls.add('home');
    _network();
    if (homeFailsOnce && !_homeFailed) {
      _homeFailed = true;
      throw const EngineException('error sending request');
    }
    return shelves;
  }

  @override
  Future<CollectionDto> album(String id) async {
    calls.add('album:$id');
    _network();
    return CollectionDto(id: id, title: 'Álbum', tracks: songs);
  }

  @override
  Future<CollectionDto> playlist(String id) async {
    calls.add('playlist:$id');
    _network();
    return CollectionDto(id: id, title: 'Playlist', tracks: songs);
  }

  @override
  Future<ArtistDto> artist(String id) async {
    calls.add('artist:$id');
    _network();
    return ArtistDto(id: id, name: 'Artista', top: songs);
  }

  @override
  Future<List<TrackDto>> radio(String videoId) async {
    calls.add('radio:$videoId');
    _network();
    return songs;
  }

  @override
  Future<LibraryDto> library() async {
    calls.add('library');
    _network();
    return const LibraryDto();
  }

  @override
  Future<List<TrackDto>> likedSongs() async {
    calls.add('likedSongs');
    _network();
    return songs;
  }

  @override
  Future<void> setLike(String videoId, {required bool like}) async => calls.add('setLike:$videoId:$like');

  @override
  Future<PreparedDto> prepareAudio(String videoId, {List<String> keep = const []}) async {
    calls.add('prepareAudio:$videoId');
    if (saved.containsKey(videoId)) {
      return PreparedFile(path: '/downloads/$videoId.m4a', durationMs: 180000);
    }
    _network();
    if (networkError.contains(videoId)) {
      throw const EngineException('error sending request');
    }
    if (unplayable.contains(videoId)) {
      return const PreparedUnplayable('LOGIN_REQUIRED');
    }
    return PreparedFile(path: '/cache/$videoId.m4a', durationMs: 180000);
  }

  @override
  Future<LyricsDto?> lyrics(TrackDto track) async {
    calls.add('lyrics:${track.videoId}');
    return null;
  }

  @override
  Future<AccountDto> signInWithCookie(String cookie) async {
    calls.add('signIn');
    return const AccountDto(name: 'Alan');
  }

  @override
  Future<AccountDto?> account() async {
    calls.add('account');
    return signedIn ? const AccountDto(name: 'Cuenta de prueba') : null;
  }

  @override
  Future<void> signOut() async => calls.add('signOut');

  @override
  Future<bool> takeSignedOut() async {
    final first = signedOutOnce && !_signedOutTaken;
    _signedOutTaken = true;
    return first;
  }

  @override
  Future<List<VaultChangeDto>> takeVaultChanges() async {
    final first = _vaultTaken ? const <VaultChangeDto>[] : vaultChanges;
    _vaultTaken = true;
    return first;
  }

  @override
  Future<int> clearCache() async {
    calls.add('clearCache');
    return 0;
  }

  @override
  Future<DownloadOutcome> downloadTrack(TrackDto track, {String? list}) async {
    final id = track.videoId;
    calls.add('downloadTrack:$id');
    final gate = downloadGate;
    if (gate != null) {
      await gate.future;
    }
    if (saved.containsKey(id)) {
      return DownloadOutcome.alreadyThere;
    }
    _network();
    if (networkError.contains(id)) {
      throw const EngineException('error sending request');
    }
    if (unplayable.contains(id)) {
      return DownloadOutcome.unplayable;
    }
    saved[id] = track;
    return DownloadOutcome.saved;
  }

  @override
  Future<void> saveList(CollectionDto collection, {required bool album}) async {
    calls.add('saveList:${collection.id}');
    savedLists[collection.id] = (collection, album);
  }

  @override
  Future<DownloadsDto> downloads() async => DownloadsDto(
        tracks: [...saved.values],
        lists: [
          for (final (c, album) in savedLists.values)
            CardDto(title: c.title, subtitle: c.subtitle, target: album ? AlbumTarget(c.id) : PlaylistTarget(c.id)),
        ],
        bytes: saved.length * 4000000,
      );

  @override
  Future<CollectionDto?> downloadedList(String id) async {
    final c = savedLists[id]?.$1;
    if (c == null) {
      return null;
    }
    return CollectionDto(id: c.id, title: c.title, tracks: [
      for (final t in c.tracks)
        if (saved.containsKey(t.videoId)) t,
    ]);
  }

  @override
  Future<List<String>> downloadedIds() async => [...saved.keys];

  @override
  Future<int> deleteDownload(String videoId) async {
    calls.add('deleteDownload:$videoId');
    return saved.remove(videoId) == null ? 0 : 4000000;
  }

  @override
  Future<int> deleteDownloadedList(String id) async {
    calls.add('deleteDownloadedList:$id');
    final c = savedLists.remove(id)?.$1;
    final keep = {
      for (final (other, _) in savedLists.values) ...other.tracks.map((t) => t.videoId),
    };
    var freed = 0;
    for (final t in c?.tracks ?? const <TrackDto>[]) {
      if (!keep.contains(t.videoId) && saved.remove(t.videoId) != null) {
        freed += 4000000;
      }
    }
    return freed;
  }

  @override
  Future<int> deleteAllDownloads() async {
    calls.add('deleteAllDownloads');
    final freed = saved.length * 4000000;
    saved.clear();
    savedLists.clear();
    return freed;
  }

  @override
  Future<int?> freeBytes() async => null;

  void _network() {
    if (offline) {
      throw const EngineException('error sending request');
    }
  }
}
