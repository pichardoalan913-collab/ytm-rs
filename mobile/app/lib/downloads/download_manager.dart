import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../engine/dto.dart';
import '../engine/music_engine.dart';
import '../ui/strings.dart';

enum DownloadState { pendiente, descargando, lista, noDisponible, error }

class _Job {
  _Job(this.track, this.list, [this.attempts = 0]);

  factory _Job.fromJson(Map<String, Object?> j) =>
      _Job(TrackDto.fromJson(j['track'] as Map<String, Object?>), j['list'] as String?, (j['attempts'] as num?)?.toInt() ?? 0);

  final TrackDto track;
  final String? list;
  int attempts;

  /// Después de un error de red, no antes de esta hora.
  DateTime? notBefore;

  Map<String, Object?> toJson() => {'track': track.toJson(), 'list': list, 'attempts': attempts};
}

/// Las descargas para escuchar sin conexión: una cola que sobrevive a cerrar la app (en
/// `download_queue.json`, solo los datos de cada canción, nunca URLs), 2 a la vez. Un
/// error de red deja la canción pendiente y la reintenta más tarde, cada vez esperando
/// más; con menos de 1 GB libre se detiene y avisa.
class DownloadManager extends ChangeNotifier {
  DownloadManager(
    this._engine,
    this._dir, {
    Future<int?> Function()? freeBytes,
    this.concurrency = 2,
    Duration Function(int attempts)? backoff,
  })  : _freeBytes = freeBytes ?? _engine.freeBytes,
        _backoff = backoff ?? _defaultBackoff;

  final MusicEngine _engine;

  /// Dónde va la cola; null en las pruebas que no la guardan.
  final Directory? _dir;
  final Future<int?> Function() _freeBytes;
  final Duration Function(int attempts) _backoff;
  final int concurrency;

  static const minFree = 1 << 30;

  static Duration _defaultBackoff(int attempts) => Duration(seconds: min(30 * (1 << min(attempts, 6)), 1800));

  final _states = <String, DownloadState>{};
  final _downloaded = <String>{};
  final _jobs = <_Job>[];

  /// Los álbumes y playlists pedidos (descargados o descargándose).
  final _lists = <String>{};
  final _notice = ValueNotifier<String?>(null);
  int _running = 0;
  bool _noSpace = false;
  Timer? _retry;
  Completer<void>? _idle;

  /// El último guardado de la cola: cada uno espera al anterior, para que dos no
  /// escriban el mismo `.tmp` a la vez.
  Future<void> _saving = Future.value();

  /// [S.sinEspacio] cuando se detuvo por falta de espacio.
  ValueListenable<String?> get notice => _notice;

  bool isDownloaded(String videoId) => _downloaded.contains(videoId);

  bool isListRequested(String id) => _lists.contains(id);

  DownloadState? stateOf(String videoId) => isDownloaded(videoId) ? DownloadState.lista : _states[videoId];

  /// Cuántas canciones de `c` ya bajaron (o no se pueden bajar), de cuántas.
  (int, int) progressOf(CollectionDto c) {
    final done = c.tracks.where((t) => isDownloaded(t.videoId) || _states[t.videoId] == DownloadState.noDisponible).length;
    return (done, c.tracks.length);
  }

  /// Se completa cuando no queda nada bajándose ni listo para empezar.
  Future<void> get idle => _isIdle ? Future.value() : (_idle ??= Completer<void>()).future;

  bool get _isIdle => _running == 0 && (_noSpace || !_jobs.any(_ready));

  File? get _file => _dir == null ? null : File('${_dir.path}${Platform.pathSeparator}download_queue.json');

  /// Lee lo descargado y retoma lo pendiente de la vez anterior.
  Future<void> init() async {
    try {
      _downloaded.addAll(await _engine.downloadedIds());
      _lists.addAll([
        for (final c in (await _engine.downloads()).lists)
          if (c.target case AlbumTarget(:final id) || PlaylistTarget(:final id)) id,
      ]);
    } on Exception catch (e) {
      debugPrint('downloads failed: $e');
    }
    await resume();
  }

  Future<void> resume() async {
    final f = _file;
    if (f != null && f.existsSync()) {
      try {
        final j = jsonDecode(await f.readAsString()) as Map<String, Object?>;
        for (final job in j['jobs'] as List<Object?>? ?? const []) {
          _enqueue(_Job.fromJson(job as Map<String, Object?>));
        }
        _lists.addAll([for (final id in j['lists'] as List<Object?>? ?? const []) id as String]);
      } on Object catch (e) {
        debugPrint('download queue unreadable: $e');
      }
    }
    notifyListeners();
    _pump();
  }

  Future<void> downloadTrack(TrackDto t) async {
    _enqueue(_Job(t, null));
    await _save();
    notifyListeners();
    _pump();
  }

  /// Un álbum o una playlist entera (también "Me gusta", id `LM`).
  Future<void> downloadCollection(CollectionDto c, {required bool album}) async {
    await _engine.saveList(c, album: album);
    _lists.add(c.id);
    for (final t in c.tracks) {
      if (t.playable) {
        _enqueue(_Job(t, c.id));
      }
    }
    await _save();
    notifyListeners();
    _pump();
  }

  Future<void> removeTrack(String videoId) async {
    _jobs.removeWhere((j) => j.track.videoId == videoId);
    await _engine.deleteDownload(videoId);
    _downloaded.remove(videoId);
    _states.remove(videoId);
    await _save();
    notifyListeners();
  }

  Future<void> removeList(CollectionDto c) async {
    _jobs.removeWhere((j) => j.list == c.id);
    _lists.remove(c.id);
    await _engine.deleteDownloadedList(c.id);
    _downloaded
      ..clear()
      ..addAll(await _engine.downloadedIds());
    for (final t in c.tracks) {
      _states.remove(t.videoId);
    }
    await _save();
    notifyListeners();
  }

  /// Devuelve los bytes liberados.
  Future<int> removeAll() async {
    _jobs.clear();
    _lists.clear();
    _states.clear();
    _downloaded.clear();
    final freed = await _engine.deleteAllDownloads();
    await _save();
    notifyListeners();
    return freed;
  }

  void _enqueue(_Job job) {
    final id = job.track.videoId;
    if (isDownloaded(id)) {
      // Ya está: solo queda también en la lista.
      if (job.list != null) {
        unawaited(_engine.downloadTrack(job.track, list: job.list).then<void>((_) {}, onError: (Object _) {}));
      }
      return;
    }
    if (_jobs.any((j) => j.track.videoId == id && j.list == job.list)) {
      return;
    }
    _jobs.add(job);
    _states[id] = DownloadState.pendiente;
    // Pedirla otra vez la retoma aunque se haya detenido por espacio.
    _noSpace = false;
  }

  bool _ready(_Job j) {
    final at = j.notBefore;
    return _states[j.track.videoId] != DownloadState.descargando && (at == null || !at.isAfter(DateTime.now()));
  }

  void _pump() {
    while (!_noSpace && _running < concurrency) {
      final i = _jobs.indexWhere(_ready);
      if (i < 0) {
        break;
      }
      final job = _jobs[i];
      _running++;
      _states[job.track.videoId] = DownloadState.descargando;
      unawaited(_run(job));
    }
    _checkIdle();
  }

  Future<void> _run(_Job job) async {
    final id = job.track.videoId;
    try {
      final free = await _freeBytes();
      if (free != null && free < minFree) {
        _states[id] = DownloadState.pendiente;
        if (!_noSpace) {
          _noSpace = true;
          _notice.value = null;
          _notice.value = S.sinEspacio;
        }
        return;
      }
      final out = await _engine.downloadTrack(job.track, list: job.list);
      _jobs.remove(job);
      if (out == DownloadOutcome.unplayable) {
        _states[id] = DownloadState.noDisponible;
      } else {
        _downloaded.add(id);
        _states.remove(id);
      }
    } on Exception catch (e) {
      debugPrint('download $id failed: $e');
      // Sin red: pendiente, y se reintenta más tarde.
      job.attempts++;
      job.notBefore = DateTime.now().add(_backoff(job.attempts));
      _states[id] = DownloadState.pendiente;
      _scheduleRetry();
    } finally {
      _running--;
      await _save();
      notifyListeners();
      _pump();
    }
  }

  void _scheduleRetry() {
    final next = _jobs.map((j) => j.notBefore).whereType<DateTime>().fold<DateTime?>(
          null,
          (a, b) => a == null || b.isBefore(a) ? b : a,
        );
    if (next == null) {
      return;
    }
    _retry?.cancel();
    _retry = Timer(next.difference(DateTime.now()) + const Duration(milliseconds: 10), _pump);
  }

  void _checkIdle() {
    final c = _idle;
    if (c != null && _isIdle) {
      _idle = null;
      c.complete();
    }
  }

  Future<void> _save() {
    final next = _saving.then((_) => _write());
    _saving = next;
    return next;
  }

  /// Escribe la cola tal como está en este momento. Nunca falla: si no se puede, lo anota.
  Future<void> _write() async {
    final f = _file;
    if (f == null) {
      return;
    }
    final body = jsonEncode({
      'jobs': [for (final j in _jobs) j.toJson()],
      'lists': [..._lists],
    });
    try {
      final tmp = File('${f.path}.tmp');
      await tmp.writeAsString(body, flush: true);
      await tmp.rename(f.path);
    } on Exception catch (e) {
      debugPrint('download queue not saved: $e');
    }
  }

  @override
  void dispose() {
    _retry?.cancel();
    _notice.dispose();
    super.dispose();
  }
}
