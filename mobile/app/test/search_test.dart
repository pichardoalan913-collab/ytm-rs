import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ytm_mobile/app.dart';
import 'package:ytm_mobile/engine/dto.dart';
import 'package:ytm_mobile/engine/music_engine.dart';
import 'package:ytm_mobile/ui/strings.dart';

import 'fake_engine.dart';
import 'fake_playback.dart';

/// Va a la pestaña Buscar.
Future<void> openSearch(WidgetTester t) async {
  await t.tap(find.text(S.buscar));
  await t.pumpAndSettle();
}

void main() {
  testWidgets('buscar muestra canciones', (t) async {
    final e = FakeEngine(songs: [track('a', 'Tití Me Preguntó')]);
    await t.pumpWidget(appWith(e, fakePlayer(e)));
    await openSearch(t);
    await t.enterText(find.byType(TextField), 'titi');
    await t.testTextInput.receiveAction(TextInputAction.search);
    await t.pumpAndSettle();
    expect(find.text('Tití Me Preguntó'), findsOneWidget);
    expect(e.calls, contains('search:titi'));
  });

  testWidgets('una canción que YouTube no da lo dice', (t) async {
    final e = FakeEngine(songs: [track('b', 'Para niños')], unplayable: {'b'});
    await t.pumpWidget(appWith(e, fakePlayer(e)));
    await openSearch(t);
    await t.enterText(find.byType(TextField), 'niños');
    await t.testTextInput.receiveAction(TextInputAction.search);
    await t.pumpAndSettle();
    await t.tap(find.text('Para niños'));
    await t.pumpAndSettle();
    expect(e.calls, contains('prepareAudio:b'));
    expect(find.text(S.noDisponible), findsOneWidget);
  });

  testWidgets('un error al buscar muestra que no hay conexión', (t) async {
    final e = _FailingEngine();
    await t.pumpWidget(appWith(e, fakePlayer(e)));
    await openSearch(t);
    await t.enterText(find.byType(TextField), 'x');
    await t.testTextInput.receiveAction(TextInputAction.search);
    await t.pumpAndSettle();
    expect(find.text(S.errorRed), findsOneWidget);
  });
}

class _FailingEngine extends FakeEngine {
  @override
  Future<SearchDto> search(String query) async => throw const EngineException('offline');
}
