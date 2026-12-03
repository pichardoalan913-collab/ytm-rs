import 'dto.dart';

/// Lo que la app le pide al motor. [RustEngine] es el de verdad; las pruebas usan uno
/// falso (`test/fake_engine.dart`).
abstract interface class MusicEngine {
  /// Inicia el motor: dónde guarda sus datos y el audio, cuánto audio, lo que había en
  /// el Llavero, y el idioma y país del teléfono para YouTube Music.
  Future<void> initEngine({
    required String dataDir,
    required String cacheDir,
    required int cacheLimitMb,
    List<VaultEntryDto> vault = const [],
    String? hl,
    String? gl,
  });

  Future<SearchDto> search(String query);
  Future<List<ShelfDto>> home();
  Future<CollectionDto> album(String id);
  Future<CollectionDto> playlist(String id);
  Future<ArtistDto> artist(String id);
  Future<List<TrackDto>> radio(String videoId);
  Future<LibraryDto> library();
  Future<List<TrackDto>> likedSongs();
  Future<void> setLike(String videoId, {required bool like});

  /// Baja la canción a la caché (si no está) y da su archivo. `keep`: las que la limpieza
  /// de la caché no debe borrar.
  Future<PreparedDto> prepareAudio(String videoId, {List<String> keep = const []});
  Future<LyricsDto?> lyrics(TrackDto track);
  Future<AccountDto> signInWithCookie(String cookie);
  Future<AccountDto?> account();
  Future<void> signOut();
  Future<bool> takeSignedOut();
  Future<List<VaultChangeDto>> takeVaultChanges();

  /// Vacía la caché de audio; devuelve los bytes liberados.
  Future<int> clearCache();
}

/// Un error del motor, con su motivo (en inglés, como en el registro de ytm-rs).
class EngineException implements Exception {
  const EngineException(this.message);
  final String message;

  @override
  String toString() => message;
}
