import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../engine/dto.dart';
import '../engine/music_engine.dart';

/// El vault del motor (la sesión de Google) guardado en el Llavero de iOS.
class SessionStore {
  SessionStore(this._storage);

  final FlutterSecureStorage _storage;

  static const _prefix = 'vault:';

  /// Lo guardado, para dárselo al motor al abrir.
  Future<List<VaultEntryDto>> load() async {
    final all = await _storage.readAll();
    return [
      for (final e in all.entries)
        if (e.key.startsWith(_prefix)) VaultEntryDto(key: e.key.substring(_prefix.length), value: base64Decode(e.value)),
    ];
  }

  /// Guarda lo que cambió en el vault; `value` null lo borra.
  Future<void> apply(List<VaultChangeDto> changes) async {
    for (final c in changes) {
      final value = c.value;
      if (value == null) {
        await _storage.delete(key: '$_prefix${c.key}');
      } else {
        await _storage.write(key: '$_prefix${c.key}', value: base64Encode(value));
      }
    }
  }

  Future<void> clear() async {
    // Una copia de las claves: borrar mientras se recorre el mapa de readAll() falla si
    // es el mismo que el Llavero modifica (como en el de las pruebas).
    final keys = (await _storage.readAll()).keys.where((k) => k.startsWith(_prefix)).toList();
    for (final key in keys) {
      await _storage.delete(key: key);
    }
  }
}

/// Cada 5 s y al pasar a segundo plano, guarda en el Llavero las cookies que Google rotó.
/// Si Google cerró la sesión, borra lo guardado y avisa una sola vez.
class SessionSync with WidgetsBindingObserver {
  SessionSync(this._engine, this._store, {this.onSignedOut});

  final MusicEngine _engine;
  final SessionStore _store;

  /// Se llama cuando Google cerró la sesión.
  final void Function()? onSignedOut;

  /// Cuántas veces avisó que la sesión se cerró.
  int bannerShows = 0;

  Timer? _timer;
  bool _ticking = false;

  void start() {
    _timer ??= Timer.periodic(const Duration(seconds: 5), (_) => unawaited(tick()));
    WidgetsBinding.instance.addObserver(this);
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
    WidgetsBinding.instance.removeObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      unawaited(tick());
    }
  }

  Future<void> tick() async {
    if (_ticking) {
      return;
    }
    _ticking = true;
    try {
      await _store.apply(await _engine.takeVaultChanges());
      if (await _engine.takeSignedOut()) {
        await _store.clear();
        bannerShows++;
        onSignedOut?.call();
      }
    } on Exception catch (e) {
      debugPrint('session sync failed: $e');
    } finally {
      _ticking = false;
    }
  }
}
