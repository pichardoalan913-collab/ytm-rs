import 'dart:io' show Platform;

import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import '../ui/app_scope.dart';
import '../ui/strings.dart';
import 'cookies.dart';

/// La página normal de inicio de sesión de Google dentro de la app, como `login.rs` en la
/// PC. Al llegar a YouTube Music con sesión, le pasa las cookies al motor.
class SignInPage extends StatefulWidget {
  const SignInPage({super.key});

  static const startUrl =
      'https://accounts.google.com/ServiceLogin?service=youtube&continue=https%3A%2F%2Fmusic.youtube.com%2F';
  static const home = 'https://music.youtube.com/';

  /// El user agent propio de WKWebView no trae "Version/… Safari/…" y YouTube Music lo
  /// rechaza; se presenta como Safari, que es el motor que es.
  static const safariUserAgent = 'Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 '
      '(KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1';

  /// Abre la página encima de todo; true si entró.
  static Future<bool> open(BuildContext context) async {
    final ok = await Navigator.of(context, rootNavigator: true)
        .push<bool>(MaterialPageRoute(fullscreenDialog: true, builder: (_) => const SignInPage()));
    return ok ?? false;
  }

  /// Borra las cookies del WebView, para que el próximo inicio de sesión empiece de cero.
  static Future<void> forgetCookies() async {
    await (await _cookieManager()).deleteAllCookies();
  }

  static Future<WebViewEnvironment?>? _env;

  /// En Windows, WebView2 guarda su perfil en una carpeta de la app y, como en la PC, sin
  /// sesiones atadas al dispositivo: con ellas, la copia de las cookies deja de servir
  /// en unas horas. En iOS no hace falta.
  static Future<WebViewEnvironment?> _environment() => _env ??= () async {
        if (!Platform.isWindows) {
          return null;
        }
        final support = await getApplicationSupportDirectory();
        return WebViewEnvironment.create(
          settings: WebViewEnvironmentSettings(
            userDataFolder: '${support.path}${Platform.pathSeparator}webview',
            additionalBrowserArguments: '--disable-features=DeviceBoundSessions,EnableBoundSessionCredentials',
          ),
        );
      }();

  static Future<CookieManager> _cookieManager() async =>
      CookieManager.instance(webViewEnvironment: await _environment());

  @override
  State<SignInPage> createState() => _SignInPageState();
}

class _SignInPageState extends State<SignInPage> {
  final _env = SignInPage._environment();
  bool _busy = false;

  Future<void> _onLoadStop(InAppWebViewController controller, WebUri? url) async {
    if (_busy || url == null || !url.toString().startsWith(SignInPage.home)) {
      return;
    }
    final engine = AppScope.of(context).engine;
    final nav = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    _busy = true;
    try {
      final cookies = await (await SignInPage._cookieManager()).getCookies(url: WebUri(SignInPage.home));
      final header = cookieHeader(cookies, 'music.youtube.com');
      if (!hasSession(header)) {
        return;
      }
      await engine.signInWithCookie(header);
      if (mounted) {
        nav.pop(true);
      }
    } on Exception catch (e) {
      debugPrint('sign in failed: $e');
      messenger.showSnackBar(const SnackBar(content: Text(S.noSePudoIniciar)));
    } finally {
      _busy = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text(S.iniciarSesion)),
      body: FutureBuilder<WebViewEnvironment?>(
        future: _env,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snap.hasError) {
            debugPrint('webview environment failed: ${snap.error}');
            return const Center(child: Text(S.noSePudoIniciar));
          }
          return InAppWebView(
            webViewEnvironment: snap.data,
            initialUrlRequest: URLRequest(url: WebUri(SignInPage.startUrl)),
            initialSettings: InAppWebViewSettings(userAgent: Platform.isIOS ? SignInPage.safariUserAgent : null),
            onLoadStop: _onLoadStop,
          );
        },
      ),
    );
  }
}
