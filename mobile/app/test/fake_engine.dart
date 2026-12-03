import 'package:ytm_mobile/engine/dto.dart';
import 'package:ytm_mobile/engine/music_engine.dart';

TrackDto track(String id, String title, {String artist = 'Bad Bunny'}) =>
    TrackDto(videoId: id, title: title, artists: artist, artistNames: [artist]);

/// Un motor con datos fijos que anota lo que se le pide ("search:titi").
class FakeEngine implements MusicEngine {
  FakeEngine({this.songs = const []});

  final List<TrackDto> songs;
  final calls = <String>[];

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
    return const [];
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
    return const PreparedUnplayable('fake');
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
    return null;
  }

  @override
  Future<void> signOut() async => calls.add('signOut');

  @override
  Future<bool> takeSignedOut() async => false;

  @override
  Future<List<VaultChangeDto>> takeVaultChanges() async => const [];

  @override
  Future<int> clearCache() async {
    calls.add('clearCache');
    return 0;
  }
}
