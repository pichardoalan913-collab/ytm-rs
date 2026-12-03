import 'dart:async';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:just_audio_media_kit/just_audio_media_kit.dart';
import 'package:path_provider/path_provider.dart';

import 'app.dart';
import 'downloads/download_manager.dart';
import 'engine/dto.dart';
import 'engine/music_engine.dart';
import 'engine/rust_engine.dart';
import 'player/player_service.dart';
import 'player/queue_model.dart';
import 'session/session_store.dart';
import 'session/sign_in_page.dart';
import 'ui/app_scope.dart';

Future<void> main() => bootstrap(RustEngine.open);

/// Abre el motor, el reproductor y la app. El audio va a la caché de la app (iOS puede
/// vaciarla si le falta espacio); los datos del motor, a Application Support.
Future<void> bootstrap(MusicEngine Function() makeEngine) async {
  WidgetsFlutterBinding.ensureInitialized();
  if (Platform.isWindows) {
    JustAudioMediaKit.ensureInitialized();
  }
  final engine = makeEngine();
  final data = await getApplicationSupportDirectory();
  final cache = await getApplicationCacheDirectory();
  final locale = WidgetsBinding.instance.platformDispatcher.locale;
  // La sesión de Google, en el Llavero; se puede leer con la pantalla bloqueada después
  // del primer desbloqueo, para que el segundo plano no la pierda.
  final store = SessionStore(
    const FlutterSecureStorage(iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock)),
  );
  var vault = const <VaultEntryDto>[];
  try {
    vault = await store.load();
  } on Exception catch (e) {
    debugPrint('keychain read failed: $e');
  }
  try {
    await engine.initEngine(
      dataDir: data.path,
      cacheDir: '${cache.path}${Platform.pathSeparator}audio',
      cacheLimitMb: 500,
      vault: vault,
      hl: locale.languageCode,
      gl: locale.countryCode,
    );
  } on EngineException catch (e) {
    // La pantalla lo muestra al primer pedido ("motor no iniciado").
    debugPrint('engine init failed: $e');
  }
  final session = AppSession(
    engine,
    store: store,
    signInFlow: SignInPage.open,
    forgetWebCookies: SignInPage.forgetCookies,
  );
  unawaited(session.refresh());
  SessionSync(engine, store, onSignedOut: () => unawaited(session.revoked())).start();
  // La cola de descargas va junto a los datos del motor y se retoma al abrir.
  final downloads = DownloadManager(engine, data);
  unawaited(downloads.init());
  runApp(appWith(engine, await _player(engine, downloads.isDownloaded), session: session, downloads: downloads));
}

/// En el iPhone, el reproductor va por audio_service (segundo plano y pantalla de
/// bloqueo) con la sesión de audio de música: pausa en una llamada y al desconectar los
/// audífonos. En Windows, directo. `isDownloaded` le dice cuáles suenan sin red.
Future<PlayerService> _player(MusicEngine engine, bool Function(String videoId) isDownloaded) async {
  final queue = QueueModel();
  if (!Platform.isIOS) {
    return PlayerService(engine, queue, isDownloaded: isDownloaded);
  }
  final session = await AudioSession.instance;
  await session.configure(const AudioSessionConfiguration.music());
  return AudioService.init(
    builder: () => PlayerService(
      engine,
      queue,
      interruptions: session.interruptionEventStream,
      becomingNoisy: session.becomingNoisyEventStream,
      isDownloaded: isDownloaded,
    ),
    config: const AudioServiceConfig(androidNotificationChannelName: 'ytm-rs'),
  );
}
