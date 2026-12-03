import 'dart:convert';

import 'package:flutter_inappwebview/flutter_inappwebview.dart' show Cookie;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ytm_mobile/engine/dto.dart';
import 'package:ytm_mobile/session/cookies.dart';
import 'package:ytm_mobile/session/session_store.dart';

import 'fake_engine.dart';

Cookie c(String name, String value, String domain) => Cookie(name: name, value: value, domain: domain);

VaultChangeDto change(String key, String value) => VaultChangeDto(key: key, value: utf8.encode(value));

/// Un Llavero vacío en memoria.
SessionStore emptyStore() {
  FlutterSecureStorage.setMockInitialValues({});
  return SessionStore(const FlutterSecureStorage());
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('la regla de dominios es la de login.rs', () {
    expect(domainMatches('music.youtube.com', '.youtube.com'), isTrue);
    expect(domainMatches('music.youtube.com', 'youtube.com'), isTrue);
    expect(domainMatches('music.youtube.com', 'music.youtube.com'), isTrue);
    expect(domainMatches('music.youtube.com', 'accounts.google.com'), isFalse);
    expect(domainMatches('music.youtube.com', 'tube.com'), isFalse);
    expect(domainMatches('evilyoutube.com', '.youtube.com'), isFalse);
  });

  test('cookieHeader solo toma cookies del dominio', () {
    expect(
      cookieHeader([c('SAPISID', '1', '.youtube.com'), c('X', '2', 'accounts.google.com')], 'music.youtube.com'),
      'SAPISID=1',
    );
  });

  test('cookieHeader prefiere el dominio más específico', () {
    expect(cookieHeader([c('A', '1', '.youtube.com'), c('A', '2', 'music.youtube.com')], 'music.youtube.com'), 'A=2');
    expect(cookieHeader([c('A', '2', 'music.youtube.com'), c('A', '1', '.youtube.com')], 'music.youtube.com'), 'A=2');
  });

  test('sin SAPISID no hay sesión', () {
    expect(hasSession('SAPISID=1; HSID=2'), isTrue);
    expect(hasSession('YSC=1; VISITOR_INFO1_LIVE=2'), isFalse);
  });

  test('SessionStore guarda y borra', () async {
    final s = emptyStore();
    await s.apply([change('google session', 'j')]);
    expect((await s.load()).single.key, 'google session');
    await s.apply([const VaultChangeDto(key: 'google session')]);
    expect(await s.load(), isEmpty);
  });

  test('sesión revocada limpia y avisa una vez', () async {
    final e = FakeEngine(signedOutOnce: true);
    final st = emptyStore();
    await st.apply([change('google session', 'j')]);
    var signedOut = 0;
    final sync = SessionSync(e, st, onSignedOut: () => signedOut++);
    await sync.tick();
    await sync.tick();
    expect(await st.load(), isEmpty);
    expect(sync.bannerShows, 1);
    expect(signedOut, 1);
  });

  test('rotación de cookies se persiste', () async {
    final e = FakeEngine(vaultChanges: [change('google session', 'nuevo')]);
    final st = emptyStore();
    await SessionSync(e, st).tick();
    expect(utf8.decode((await st.load()).single.value), 'nuevo');
  });
}
