import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ytm_mobile/app.dart';
import 'package:ytm_mobile/engine/dto.dart';
import 'package:ytm_mobile/engine/music_engine.dart';
import 'package:ytm_mobile/player/player_service.dart';
import 'package:ytm_mobile/player/queue_model.dart';
import 'package:ytm_mobile/ui/lyrics_view.dart';
import 'package:ytm_mobile/ui/strings.dart';

import 'fake_engine.dart';
import 'fake_playback.dart';

/// El reproductor de la app, sin dispositivo, que anota qué lista se tocó y desde dónde.
class RecordingPlayer extends PlayerService {
  RecordingPlayer(MusicEngine e) : super(e, QueueModel(), player: FakePlayback());

  (List<String>, int)? played;

  @override
  Future<void> playTracks(List<TrackDto> list, int start) async {
    played = ([for (final t in list) t.videoId], start);
    await super.playTracks(list, start);
  }
}

Finder inNavBar(String text) => find.descendant(of: find.byType(NavigationBar), matching: find.text(text));

Widget lyricsAt(Duration position, {required List<(int, String)> lines}) => MaterialApp(
      home: Scaffold(
        body: LyricsView(
          lyrics: LyricsDto(
            synced: true,
            source: 'LRCLib',
            lines: [for (final (ms, text) in lines) LyricLineDto(startMs: ms, endMs: 0, text: text)],
          ),
          position: position,
        ),
      ),
    );

String? highlighted(WidgetTester t) => t.widget<Text>(find.byKey(LyricsView.currentKey)).data;

void main() {
  testWidgets('tres pestañas en español', (t) async {
    final e = FakeEngine();
    await t.pumpWidget(appWith(e, fakePlayer(e)));
    await t.pumpAndSettle();
    for (final s in [S.inicio, S.buscar, S.biblioteca]) {
      expect(inNavBar(s), findsOneWidget);
    }
  });

  testWidgets('álbum abre su página y reproduce desde la canción tocada', (t) async {
    final e = FakeEngine(
      songs: [track('a', 'Moscow Mule'), track('b', 'Tití Me Preguntó')],
      shelves: const [
        ShelfDto(
          title: 'Álbumes para ti',
          cards: [CardDto(title: 'Un Verano Sin Ti', subtitle: 'Bad Bunny', target: AlbumTarget('MPREx'))],
        ),
      ],
    );
    final player = RecordingPlayer(e);
    await t.pumpWidget(appWith(e, player));
    await t.pumpAndSettle();
    await t.tap(find.text('Un Verano Sin Ti'));
    await t.pumpAndSettle();
    expect(e.calls, contains('album:MPREx'));
    // En la pantalla de 800×600 de las pruebas, la segunda canción queda debajo de la
    // portada y los botones.
    await t.ensureVisible(find.text('Tití Me Preguntó', skipOffstage: false));
    await t.pumpAndSettle();
    await t.tap(find.text('Tití Me Preguntó'));
    await t.pumpAndSettle();
    expect(player.played?.$1, ['a', 'b']);
    expect(player.played?.$2, 1);
  });

  testWidgets('biblioteca sin sesión pide iniciar sesión', (t) async {
    final e = FakeEngine();
    await t.pumpWidget(appWith(e, fakePlayer(e)));
    await t.tap(inNavBar(S.biblioteca));
    await t.pumpAndSettle();
    expect(find.text(S.iniciaSesionBiblioteca), findsOneWidget);
    expect(find.text(S.iniciarSesion), findsOneWidget);
  });

  testWidgets('con sesión, Me gusta abre sus canciones', (t) async {
    final e = FakeEngine(songs: [track('a', 'Moscow Mule')], signedIn: true);
    await t.pumpWidget(appWith(e, fakePlayer(e)));
    await t.tap(inNavBar(S.biblioteca));
    await t.pumpAndSettle();
    await t.tap(find.text(S.meGusta));
    await t.pumpAndSettle();
    expect(find.text('Moscow Mule'), findsOneWidget);
  });

  testWidgets('letras resaltan la línea actual', (t) async {
    await t.pumpWidget(lyricsAt(const Duration(milliseconds: 2600), lines: [(1000, 'hola'), (2500, 'mundo')]));
    await t.pumpAndSettle();
    expect(highlighted(t), 'mundo');
  });

  testWidgets('antes de la primera línea no resalta ninguna', (t) async {
    await t.pumpWidget(lyricsAt(const Duration(milliseconds: 500), lines: [(1000, 'hola'), (2500, 'mundo')]));
    await t.pumpAndSettle();
    expect(find.byKey(LyricsView.currentKey), findsNothing);
  });

  testWidgets('error de red muestra Sin conexión y reintenta', (t) async {
    final e = FakeEngine(homeFailsOnce: true);
    await t.pumpWidget(appWith(e, fakePlayer(e)));
    await t.pumpAndSettle();
    expect(find.text(S.errorRed), findsOneWidget);
    await t.tap(find.text(S.reintentar));
    await t.pumpAndSettle();
    expect(e.calls.where((c) => c == 'home').length, 2);
    expect(find.text(S.errorRed), findsNothing);
  });

  testWidgets('la barra abre Reproduciendo y de ahí la cola', (t) async {
    final e = FakeEngine(songs: [track('a', 'Moscow Mule'), track('b', 'Tití Me Preguntó')]);
    await t.pumpWidget(appWith(e, fakePlayer(e)));
    await t.tap(inNavBar(S.buscar));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'moscow');
    await t.testTextInput.receiveAction(TextInputAction.search);
    await t.pumpAndSettle();
    await t.tap(find.text('Moscow Mule'));
    await t.pumpAndSettle();
    // La barra de abajo, con la que suena.
    await t.tap(find.text('Moscow Mule · Bad Bunny'));
    await t.pumpAndSettle();
    expect(find.text(S.reproduciendo), findsOneWidget);
    expect(find.text('Moscow Mule'), findsOneWidget);
    await t.tap(find.byTooltip(S.cola));
    await t.pumpAndSettle();
    // La radio agregó la otra.
    expect(find.text('Tití Me Preguntó'), findsOneWidget);
  });
}
