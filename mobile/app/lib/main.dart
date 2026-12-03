import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:flutter/widgets.dart';
import 'package:just_audio_media_kit/just_audio_media_kit.dart';
import 'package:path_provider/path_provider.dart';

import 'app.dart';
import 'engine/music_engine.dart';
import 'engine/rust_engine.dart';
import 'player/player_service.dart';
import 'player/queue_model.dart';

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
  try {
    await engine.initEngine(
      dataDir: data.path,
      cacheDir: '${cache.path}${Platform.pathSeparator}audio',
      cacheLimitMb: 500,
      // Lo guardado en el Llavero llega con el inicio de sesión.
      vault: const [],
      hl: locale.languageCode,
      gl: locale.countryCode,
    );
  } on EngineException catch (e) {
    // La pantalla lo muestra al primer pedido ("motor no iniciado").
    debugPrint('engine init failed: $e');
  }
  runApp(appWith(engine, await _player(engine)));
}

/// En el iPhone, el reproductor va por audio_service (segundo plano y pantalla de
/// bloqueo) con la sesión de audio de música: pausa en una llamada y al desconectar los
/// audífonos. En Windows, directo.
Future<PlayerService> _player(MusicEngine engine) async {
  final queue = QueueModel();
  if (!Platform.isIOS) {
    return PlayerService(engine, queue);
  }
  final session = await AudioSession.instance;
  await session.configure(const AudioSessionConfiguration.music());
  return AudioService.init(
    builder: () => PlayerService(
      engine,
      queue,
      interruptions: session.interruptionEventStream,
      becomingNoisy: session.becomingNoisyEventStream,
    ),
    config: const AudioServiceConfig(androidNotificationChannelName: 'ytm-rs'),
  );
}
