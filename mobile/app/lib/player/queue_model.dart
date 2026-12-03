import 'dart:math';

import 'package:flutter/foundation.dart';

import '../engine/dto.dart';

enum RepeatMode { off, all, one }

/// La cola: qué suena, qué sigue, aleatorio y repetir. Guarda solo canciones (sus datos
/// y su `videoId`), nunca URLs ni rutas de archivo: el archivo lo da el motor al tocarla.
class QueueModel extends ChangeNotifier {
  QueueModel({Random? random}) : _random = random ?? Random();

  final Random _random;
  List<TrackDto> _items = [];
  int _index = 0;
  bool _shuffle = false;
  RepeatMode _repeat = RepeatMode.off;

  /// El orden de antes de mezclar, para volver a él.
  List<TrackDto>? _ordered;

  List<TrackDto> get items => List.unmodifiable(_items);
  int get index => _index;
  bool get shuffle => _shuffle;
  RepeatMode get repeat => _repeat;

  set repeat(RepeatMode mode) {
    _repeat = mode;
    notifyListeners();
  }

  /// La que suena (o va a sonar).
  TrackDto? get current => _items.isEmpty ? null : _items[_index];

  /// La que sigue en la cola, para bajarla antes de tiempo.
  TrackDto? get upcoming {
    if (_index + 1 < _items.length) {
      return _items[_index + 1];
    }
    return _repeat == RepeatMode.all && _items.length > 1 ? _items.first : null;
  }

  void playList(List<TrackDto> list, int start) {
    _items = List.of(list);
    _index = list.isEmpty ? 0 : start.clamp(0, list.length - 1);
    _ordered = null;
    if (_shuffle) {
      _mixUpcoming();
    }
    notifyListeners();
  }

  /// Agrega las de la radio al final, sin repetir ninguna que ya esté.
  void addRadio(List<TrackDto> more) {
    final seen = {for (final t in _items) t.videoId};
    final fresh = [
      for (final t in more)
        if (seen.add(t.videoId)) t,
    ];
    if (fresh.isEmpty) {
      return;
    }
    _items.addAll(fresh);
    _ordered?.addAll(fresh);
    notifyListeners();
  }

  /// Pasa a la siguiente y la devuelve; null si se acabó la cola. Con "repetir una", al
  /// terminar la canción vuelve a la misma, pero no si el usuario pidió la siguiente.
  TrackDto? next({bool user = false}) {
    if (_items.isEmpty) {
      return null;
    }
    if (_repeat == RepeatMode.one && !user) {
      return current;
    }
    if (_index + 1 < _items.length) {
      _index++;
    } else if (_repeat != RepeatMode.off) {
      _index = 0;
    } else {
      return null;
    }
    notifyListeners();
    return current;
  }

  /// Vuelve a la anterior (en la primera se queda, salvo con "repetir todo").
  TrackDto? previous() {
    if (_items.isEmpty) {
      return null;
    }
    if (_index > 0) {
      _index--;
    } else if (_repeat == RepeatMode.all) {
      _index = _items.length - 1;
    }
    notifyListeners();
    return current;
  }

  /// Salta a la canción `i` de la cola.
  TrackDto? jumpTo(int i) {
    if (i < 0 || i >= _items.length) {
      return null;
    }
    _index = i;
    notifyListeners();
    return current;
  }

  /// Mezcla lo que sigue y deja la actual en su lugar; al apagarlo, lo que sigue vuelve
  /// a su orden.
  void toggleShuffle() {
    _shuffle = !_shuffle;
    if (_items.isNotEmpty) {
      if (_shuffle) {
        _mixUpcoming();
      } else if (_ordered case final ordered?) {
        final played = _items.sublist(0, _index + 1);
        final playedIds = {for (final t in played) t.videoId};
        _items = [
          ...played,
          for (final t in ordered)
            if (!playedIds.contains(t.videoId)) t,
        ];
      }
    }
    if (!_shuffle) {
      _ordered = null;
    }
    notifyListeners();
  }

  /// Quita la actual, que YouTube no da en el iPhone. Devuelve la que pasa a ser la
  /// actual, o null si no seguía ninguna.
  TrackDto? skipUnplayable() {
    if (_items.isEmpty) {
      return null;
    }
    final gone = _items.removeAt(_index);
    _ordered?.removeWhere((t) => t.videoId == gone.videoId);
    TrackDto? now;
    if (_index < _items.length) {
      now = _items[_index];
    } else if (_repeat == RepeatMode.all && _items.isNotEmpty) {
      _index = 0;
      now = _items.first;
    } else {
      _index = max(0, _items.length - 1);
    }
    notifyListeners();
    return now;
  }

  void _mixUpcoming() {
    if (_items.isEmpty) {
      return;
    }
    _ordered = List.of(_items);
    final rest = _items.sublist(_index + 1)..shuffle(_random);
    _items = [..._items.sublist(0, _index + 1), ...rest];
  }
}
