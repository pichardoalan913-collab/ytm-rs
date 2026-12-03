import 'package:ytm_mobile/engine/dto.dart';
import 'package:ytm_mobile/engine/music_engine.dart';

TrackDto track(String id, String title, {String artist = 'Bad Bunny'}) =>
    TrackDto(videoId: id, title: title, artists: artist, artistNames: [artist]);

/// Un motor con datos fijos que anota lo que se le pide ("search:titi"). Las canciones
/// de `unplayable` YouTube no las da; las de `networkError` fallan por la red. Con
/// `homeFailsOnce`, Inicio falla la primera vez, como sin conexión.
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
  });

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
  final calls = <String>[];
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
    return SearchDto(songs: songs);
  }

  @override
  Future<List<ShelfDto>> home() async {
    calls.add('home');
    if (homeFailsOnce && !_homeFailed) {
      _homeFailed = true;
      throw const EngineException('error sending request');
    }
    return shelves;
  }

  @override
  Future<CollectionDto> album(String id) async {
    calls.add('album:$id');
    return CollectionDto(id: id, title: 'Álbum', tracks: songs);
  }

  @override
  Future<CollectionDto> playlist(String id) async {
    calls.add('playlist:$id');
    return CollectionDto(id: id, title: 'Playlist', tracks: songs);
  }

  @override
  Future<ArtistDto> artist(String id) async {
    calls.add('artist:$id');
    return ArtistDto(id: id, name: 'Artista', top: songs);
  }

  @override
  Future<List<TrackDto>> radio(String videoId) async {
    calls.add('radio:$videoId');
    return songs;
  }

  @override
  Future<LibraryDto> library() async {
    calls.add('library');
    return const LibraryDto();
  }

  @override
  Future<List<TrackDto>> likedSongs() async {
    calls.add('likedSongs');
    return songs;
  }

  @override
  Future<void> setLike(String videoId, {required bool like}) async => calls.add('setLike:$videoId:$like');

  @override
  Future<PreparedDto> prepareAudio(String videoId, {List<String> keep = const []}) async {
    calls.add('prepareAudio:$videoId');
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
}
