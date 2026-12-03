import 'package:flutter/foundation.dart' show ChangeNotifier, ValueListenable, ValueNotifier, debugPrint;
import 'package:flutter/widgets.dart' show BuildContext, InheritedWidget;

import '../downloads/download_manager.dart';
import '../engine/dto.dart';
import '../engine/music_engine.dart';
import '../player/player_service.dart';
import '../session/session_store.dart';
import 'strings.dart';

/// La cuenta de YouTube Music en la app: quién entró y qué canciones le gustan.
class AppSession extends ChangeNotifier {
  AppSession(this._engine, {this.store, this.signInFlow, this.forgetWebCookies});

  final MusicEngine _engine;

  /// Dónde se guarda la sesión (el Llavero); null en las pruebas.
  final SessionStore? store;

  /// Abre el inicio de sesión con Google y dice si entró; null si la app no lo tiene.
  final Future<bool> Function(BuildContext context)? signInFlow;

  /// Borra las cookies del WebView del inicio de sesión.
  final Future<void> Function()? forgetWebCookies;

  AccountDto? _account;
  bool _ready = false;
  final _liked = <String>{};
  final _notice = ValueNotifier<String?>(null);

  /// Un aviso para mostrar: [S.sesionCerrada] cuando Google cerró la sesión.
  ValueListenable<String?> get notice => _notice;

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

  /// Abre el inicio de sesión; si entra, guarda la sesión enseguida y lee la cuenta.
  Future<void> signIn(BuildContext context) async {
    final flow = signInFlow;
    if (flow == null || !await flow(context)) {
      return;
    }
    await persist();
    await refresh();
  }

  /// Guarda en el Llavero lo que cambió en el vault del motor.
  Future<void> persist() async {
    final s = store;
    if (s != null) {
      await s.apply(await _engine.takeVaultChanges());
    }
  }

  /// Cerrar sesión borra el Llavero y las cookies del WebView.
  Future<void> signOut() async {
    await _engine.signOut();
    await _forget();
  }

  /// Google cerró la sesión: queda sin sesión y avisa.
  Future<void> revoked() async {
    await _forget();
    _notice.value = null;
    _notice.value = S.sesionCerrada;
  }

  Future<void> _forget() async {
    _account = null;
    _liked.clear();
    notifyListeners();
    await store?.clear();
    try {
      await forgetWebCookies?.call();
    } on Exception catch (e) {
      debugPrint('forget cookies failed: $e');
    }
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

/// El motor, el reproductor, la cuenta y las descargas, para cualquier pantalla.
class AppScope extends InheritedWidget {
  const AppScope({
    super.key,
    required this.engine,
    required this.player,
    required this.session,
    required this.downloads,
    required super.child,
  });

  final MusicEngine engine;
  final PlayerService player;
  final AppSession session;
  final DownloadManager downloads;

  /// No cambian mientras la app está abierta, así que no hace falta depender de ellos.
  static AppScope of(BuildContext context) => context.getInheritedWidgetOfExactType<AppScope>()!;

  @override
  bool updateShouldNotify(AppScope oldWidget) =>
      engine != oldWidget.engine ||
      player != oldWidget.player ||
      session != oldWidget.session ||
      downloads != oldWidget.downloads;
}
