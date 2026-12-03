import 'dart:async';

import 'package:just_audio/just_audio.dart';

/// Lo que [PlayerService] usa del reproductor. El de verdad es just_audio; las pruebas
/// usan uno falso, sin dispositivo.
abstract interface class Playback {
  bool get playing;
  Duration get position;
  Stream<bool> get playingStream;
  Stream<Duration> get positionStream;

  /// Avisa cuando la canción termina sola.
  Stream<void> get completedStream;

  /// Carga el archivo y devuelve su duración, si la sabe.
  Future<Duration?> setFile(String path);

  /// Empieza a sonar y vuelve enseguida.
  Future<void> play();
  Future<void> pause();
  Future<void> seek(Duration position);
  Future<void> stop();
  Future<void> dispose();
}

class JustAudioPlayback implements Playback {
  JustAudioPlayback([AudioPlayer? player]) : _player = player ?? AudioPlayer();

  final AudioPlayer _player;

  @override
  bool get playing => _player.playing;

  @override
  Duration get position => _player.position;

  @override
  Stream<bool> get playingStream => _player.playingStream;

  @override
  Stream<Duration> get positionStream => _player.positionStream;

  @override
  Stream<void> get completedStream => _player.processingStateStream.where((s) => s == ProcessingState.completed);

  @override
  Future<Duration?> setFile(String path) => _player.setFilePath(path);

  // El play de just_audio no vuelve hasta que la canción se pausa o termina.
  @override
  Future<void> play() async => unawaited(_player.play());

  @override
  Future<void> pause() => _player.pause();

  @override
  Future<void> seek(Duration position) => _player.seek(position);

  @override
  Future<void> stop() => _player.stop();

  @override
  Future<void> dispose() => _player.dispose();
}
