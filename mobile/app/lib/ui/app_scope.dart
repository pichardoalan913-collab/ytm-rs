import 'package:flutter/foundation.dart' show ChangeNotifier, debugPrint;
import 'package:flutter/widgets.dart' show BuildContext, InheritedWidget;

import '../engine/dto.dart';
import '../engine/music_engine.dart';
import '../player/player_service.dart';

/// La cuenta de YouTube Music en la app: quién entró y qué canciones le gustan.
class AppSession extends ChangeNotifier {
  AppSession(this._engine, {this.signInFlow});

  final MusicEngine _engine;

  /// Abre el inicio de sesión con Google; null mientras la app no lo tenga.
  final Future<void> Function(BuildContext context)? signInFlow;

  AccountDto? _account;
  bool _ready = false;
  final _liked = <String>{};

  AccountDto? get account => _account;

  /// Ya se sabe si hay sesión o no.
  bool get ready => _ready;

  bool isLiked(String videoId) => _liked.contains(videoId);

  /// Lee la cuenta del motor y, con sesión, las canciones que le gustan.
  Future<void> refresh() async {
    try {
      _account = await _engine.account();
      _liked.clear();
      if (_account != null) {
        _liked.addAll([for (final t in await _engine.likedSongs()) t.videoId]);
      }
    } on Exception catch (e) {
      debugPrint('account failed: $e');
    } finally {
      _ready = true;
      notifyListeners();
    }
  }

  Future<void> signOut() async {
    await _engine.signOut();
    _account = null;
    _liked.clear();
    notifyListeners();
  }

  /// Marca o desmarca "Me gusta"; si YouTube no lo acepta, lo deja como estaba.
  Future<void> setLike(String videoId, {required bool like}) async {
    _mark(videoId, like);
    try {
      await _engine.setLike(videoId, like: like);
    } on Exception {
      _mark(videoId, !like);
      rethrow;
    }
  }

  void _mark(String videoId, bool like) {
    if (like) {
      _liked.add(videoId);
    } else {
      _liked.remove(videoId);
    }
    notifyListeners();
  }
}

/// El motor, el reproductor y la cuenta, para cualquier pantalla.
class AppScope extends InheritedWidget {
  const AppScope({super.key, required this.engine, required this.player, required this.session, required super.child});

  final MusicEngine engine;
  final PlayerService player;
  final AppSession session;

  /// No cambian mientras la app está abierta, así que no hace falta depender de ellos.
  static AppScope of(BuildContext context) => context.getInheritedWidgetOfExactType<AppScope>()!;

  @override
  bool updateShouldNotify(AppScope oldWidget) =>
      engine != oldWidget.engine || player != oldWidget.player || session != oldWidget.session;
}
