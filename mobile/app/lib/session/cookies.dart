import 'package:flutter_inappwebview/flutter_inappwebview.dart' show Cookie;

String _bare(String domain) => domain.replaceFirst(RegExp(r'^\.+'), '').toLowerCase();

/// Si una cookie de `domain` (".youtube.com", "youtube.com", "music.youtube.com") va a
/// `host`: la misma regla que `domain_matches` en `src/login.rs`.
bool domainMatches(String host, String domain) {
  final d = _bare(domain);
  final h = host.toLowerCase();
  return d.isNotEmpty && (h == d || h.endsWith('.$d'));
}

/// El encabezado `Cookie` que el navegador le mandaría a `host` ("name=value; …"), en el
/// formato de `account.cookie` del motor. Si un nombre se repite, gana la cookie del
/// dominio más específico.
String cookieHeader(List<Cookie> cookies, String host) {
  final best = <String, (int, String)>{};
  for (final c in cookies) {
    // Sin dominio, es del mismo host que se pidió.
    final domain = c.domain ?? host;
    if (!domainMatches(host, domain)) {
      continue;
    }
    final specific = _bare(domain).length;
    final seen = best[c.name];
    if (seen == null || specific > seen.$1) {
      best[c.name] = (specific, '${c.value}');
    }
  }
  return [for (final e in best.entries) '${e.key}=${e.value.$2}'].join('; ');
}

/// Llegar a YouTube Music sin sesión también pasa; solo con sesión está SAPISID.
bool hasSession(String header) => header.split('; ').any((kv) => kv.startsWith('SAPISID='));
