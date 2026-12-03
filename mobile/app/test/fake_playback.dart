import 'dart:async';

import 'package:ytm_mobile/engine/music_engine.dart';
import 'package:ytm_mobile/player/playback.dart';
import 'package:ytm_mobile/player/player_service.dart';
import 'package:ytm_mobile/player/queue_model.dart';

/// Un reproductor sin dispositivo: anota el archivo y si suena.
class FakePlayback implements Playback {
  final _playing = StreamController<bool>.broadcast();
  final _completed = StreamController<void>.broadcast();
  final _positions = StreamController<Duration>.broadcast();
  bool _isPlaying = false;
  Duration _position = Duration.zero;
  String? file;

  @override
  bool get playing => _isPlaying;

  @override
  Duration get position => _position;

  @override
  Stream<bool> get playingStream => _playing.stream;

  @override
  Stream<Duration> get positionStream => _positions.stream;

  @override
  Stream<void> get completedStream => _completed.stream;

  @override
  Future<Duration?> setFile(String path) async {
    file = path;
    _position = Duration.zero;
    return const Duration(minutes: 3);
  }

  @override
  Future<void> play() async => _set(true);

  @override
  Future<void> pause() async => _set(false);

  @override
  Future<void> seek(Duration position) async {
    _position = position;
    _positions.add(position);
  }

  @override
  Future<void> stop() async {
    _set(false);
    file = null;
  }

  @override
  Future<void> dispose() async {
    await _playing.close();
    await _completed.close();
    await _positions.close();
  }

  /// La canción terminó sola.
  void finish() => _completed.add(null);

  void _set(bool on) {
    _isPlaying = on;
    _playing.add(on);
  }
}

/// El reproductor de la app con un motor falso y sin dispositivo.
PlayerService fakePlayer(MusicEngine engine) => PlayerService(engine, QueueModel(), player: FakePlayback());
