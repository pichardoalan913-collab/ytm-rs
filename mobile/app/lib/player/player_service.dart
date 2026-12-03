import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';

import '../engine/dto.dart';
import '../engine/music_engine.dart';
import '../ui/strings.dart';
import 'playback.dart';
import 'queue_model.dart';

/// El reproductor: la cola, la radio, el audio en segundo plano y la pantalla de
/// bloqueo (por audio_service en el iPhone). Cada canción se baja entera a la caché con
/// el motor y suena desde el archivo, como en ytm-rs en la PC.
class PlayerService extends BaseAudioHandler with QueueHandler, SeekHandler {
  PlayerService(
    this._engine,
    this._queue, {
    Playback? player,
    Stream<AudioInterruptionEvent>? interruptions,
    Stream<void>? becomingNoisy,
    bool Function(String videoId)? isDownloaded,
  })  : _player = player ?? JustAudioPlayback(),
        _isDownloaded = isDownloaded {
    _subs = [
      _player.playingStream.listen((_) => _publishState()),
      _player.completedStream.listen((_) => unawaited(_advance(user: false))),
      if (interruptions != null) interruptions.listen(_onInterruption),
      if (becomingNoisy != null) becomingNoisy.listen((_) => unawaited(pause())),
    ];
    _queue.addListener(_publishQueue);
  }

  final MusicEngine _engine;
  final QueueModel _queue;
  final Playback _player;

  /// Si una canción está descargada: sin red, las que no lo están se saltan con aviso.
  final bool Function(String videoId)? _isDownloaded;
  late final List<StreamSubscription<Object?>> _subs;
  final _notice = ValueNotifier<String?>(null);

  /// La canción cargada en el reproductor.
  String? _loaded;

  /// Una canción pedida después invalida a la anterior que todavía se estaba bajando.
  int _generation = 0;
  bool _resumeAfterInterruption = false;

  /// Bajando la canción para que suene.
  bool _busy = false;

  /// Un aviso para mostrar: [S.noDisponible] cuando se saltó una canción, [S.errorRed]
  /// cuando no se pudo bajar.
  ValueListenable<String?> get notice => _notice;

  /// La cola que usa, para las pantallas y las pruebas.
  QueueModel get queueModel => _queue;

  /// Por dónde va la canción, para la barra de progreso y las letras.
  Stream<Duration> get positionStream => _player.positionStream;

  /// Toca `list` desde `start`. Una sola canción arma su radio, como YouTube Music.
  Future<void> playTracks(List<TrackDto> list, int start) async {
    _queue.playList(list, start);
    if (list.length == 1) {
      unawaited(_addRadio(list.single.videoId));
    }
    await _playCurrent();
  }

  Future<void> playTrack(TrackDto t) => playTracks([t], 0);

  @override
  Future<void> play() async {
    final t = _queue.current;
    if (t == null) {
      return;
    }
    // La cola se arma sin bajar nada: la canción se pide recién al darle play.
    if (_loaded != t.videoId) {
      await _playCurrent();
    } else {
      await _player.play();
      _publishState();
    }
  }

  @override
  Future<void> pause() async {
    await _player.pause();
    _publishState();
  }

  @override
  Future<void> seek(Duration position) async {
    await _player.seek(position);
    _publishState();
  }

  @override
  Future<void> stop() async {
    _generation++;
    _busy = false;
    await _player.stop();
    _loaded = null;
    _publishState();
    await super.stop();
  }

  @override
  Future<void> skipToNext() => _advance(user: true);

  @override
  Future<void> skipToPrevious() async {
    // Pasados 3 s vuelve al principio de la misma, como cualquier reproductor.
    if (_player.position > const Duration(seconds: 3)) {
      await seek(Duration.zero);
      return;
    }
    if (_queue.previous() != null) {
      await _playCurrent();
    }
  }

  @override
  Future<void> skipToQueueItem(int index) async {
    if (_queue.jumpTo(index) != null) {
      await _playCurrent();
    }
  }

  @override
  Future<void> setShuffleMode(AudioServiceShuffleMode shuffleMode) async {
    if ((shuffleMode != AudioServiceShuffleMode.none) != _queue.shuffle) {
      _queue.toggleShuffle();
    }
    _publishState();
  }

  @override
  Future<void> setRepeatMode(AudioServiceRepeatMode repeatMode) async {
    _queue.repeat = switch (repeatMode) {
      AudioServiceRepeatMode.none => RepeatMode.off,
      AudioServiceRepeatMode.one => RepeatMode.one,
      AudioServiceRepeatMode.all || AudioServiceRepeatMode.group => RepeatMode.all,
    };
    _publishState();
  }

  Future<void> dispose() async {
    for (final s in _subs) {
      await s.cancel();
    }
    _queue.removeListener(_publishQueue);
    await _player.dispose();
    _notice.dispose();
  }

  Future<void> _advance({required bool user}) async {
    if (_queue.next(user: user) == null) {
      // Se acabó la cola: queda en pausa al principio de la última.
      await _player.pause();
      await _player.seek(Duration.zero);
      _publishState();
      return;
    }
    await _playCurrent();
  }

  /// Toca la actual de la cola. Mientras la baja, el estado dice "cargando".
  Future<void> _playCurrent() async {
    final generation = ++_generation;
    _busy = true;
    _publishState();
    try {
      await _resolveAndPlay(generation);
    } finally {
      // Si ya se pidió otra, la que sigue bajando es esa.
      if (generation == _generation) {
        _busy = false;
        _publishState();
      }
    }
  }

  /// Si YouTube no da la canción, avisa, la quita y sigue con la próxima; un error de
  /// red también pasa a la próxima, para no quedarse colgado.
  Future<void> _resolveAndPlay(int generation) async {
    var tries = _queue.items.length;
    while (tries-- > 0) {
      final t = _queue.current;
      if (t == null) {
        break;
      }
      mediaItem.add(_mediaItem(t));
      final up = _queue.upcoming;
      final PreparedDto prepared;
      try {
        prepared = await _engine.prepareAudio(t.videoId, keep: [t.videoId, if (up != null) up.videoId]);
      } on Exception catch (e) {
        if (generation != _generation) {
          return;
        }
        debugPrint('prepare ${t.videoId} failed: $e');
        _say(_isDownloaded?.call(t.videoId) == false ? S.sinConexionCancion : S.errorRed);
        if (_queue.next(user: true) == null) {
          break;
        }
        continue;
      }
      if (generation != _generation) {
        return;
      }
      if (prepared case PreparedFile(:final path, :final durationMs)) {
        final duration = await _player.setFile(path);
        if (generation != _generation) {
          return;
        }
        _loaded = t.videoId;
        mediaItem.add(_mediaItem(t, duration: durationMs > 0 ? Duration(milliseconds: durationMs) : duration));
        await _player.play();
        _publishState();
        _preloadUpcoming();
        return;
      }
      if (prepared case PreparedUnplayable(:final reason)) {
        debugPrint('unplayable ${t.videoId}: $reason');
      }
      _say(S.noDisponible);
      if (_queue.skipUnplayable() == null) {
        break;
      }
    }
    // No quedó nada que tocar.
    _loaded = null;
    await _player.stop();
    _publishState();
  }

  /// Baja la siguiente mientras suena esta, sin esperarla.
  void _preloadUpcoming() {
    final now = _queue.current;
    final up = _queue.upcoming;
    if (now == null || up == null || up.videoId == now.videoId) {
      return;
    }
    unawaited(
      _engine.prepareAudio(up.videoId, keep: [now.videoId, up.videoId]).then<void>(
        (_) {},
        onError: (Object e) => debugPrint('preload ${up.videoId} failed: $e'),
      ),
    );
  }

  Future<void> _addRadio(String videoId) async {
    try {
      _queue.addRadio(await _engine.radio(videoId));
    } on Exception catch (e) {
      debugPrint('radio $videoId failed: $e');
    }
  }

  /// Avisa aunque el aviso anterior sea el mismo texto.
  void _say(String text) {
    _notice.value = null;
    _notice.value = text;
  }

  void _onInterruption(AudioInterruptionEvent e) {
    if (e.begin) {
      // Una llamada o la alarma: pausa. Si solo baja el volumen de los demás, sigue.
      if (e.type != AudioInterruptionType.duck && _player.playing) {
        _resumeAfterInterruption = true;
        unawaited(pause());
      }
    } else {
      if (e.type == AudioInterruptionType.pause && _resumeAfterInterruption) {
        unawaited(play());
      }
      _resumeAfterInterruption = false;
    }
  }

  void _publishQueue() {
    queue.add([for (final t in _queue.items) _mediaItem(t)]);
    _publishState();
  }

  void _publishState() {
    final playing = _player.playing;
    playbackState.add(
      playbackState.value.copyWith(
        controls: [
          MediaControl.skipToPrevious,
          if (playing) MediaControl.pause else MediaControl.play,
          MediaControl.skipToNext,
        ],
        systemActions: const {MediaAction.seek, MediaAction.seekForward, MediaAction.seekBackward},
        androidCompactActionIndices: const [0, 1, 2],
        processingState: _busy
            ? AudioProcessingState.loading
            : _loaded == null
                ? AudioProcessingState.idle
                : AudioProcessingState.ready,
        playing: playing,
        updatePosition: _player.position,
        shuffleMode: _queue.shuffle ? AudioServiceShuffleMode.all : AudioServiceShuffleMode.none,
        repeatMode: switch (_queue.repeat) {
          RepeatMode.off => AudioServiceRepeatMode.none,
          RepeatMode.one => AudioServiceRepeatMode.one,
          RepeatMode.all => AudioServiceRepeatMode.all,
        },
        queueIndex: _queue.index,
      ),
    );
  }

  MediaItem _mediaItem(TrackDto t, {Duration? duration}) {
    final thumb = t.thumbUrl;
    final ms = t.durationMs;
    return MediaItem(
      id: t.videoId,
      title: t.title,
      artist: t.artists,
      album: t.album,
      artUri: thumb == null ? null : Uri.tryParse(thumb),
      duration: duration ?? (ms == null ? null : Duration(milliseconds: ms)),
    );
  }
}
