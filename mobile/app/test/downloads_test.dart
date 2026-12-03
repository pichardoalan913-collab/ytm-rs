import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show NavigationBar;
import 'package:ytm_mobile/app.dart';
import 'package:ytm_mobile/downloads/download_manager.dart';
import 'package:ytm_mobile/engine/dto.dart';
import 'package:ytm_mobile/player/player_service.dart';
import 'package:ytm_mobile/player/queue_model.dart';
import 'package:ytm_mobile/ui/strings.dart';

import 'fake_engine.dart';
import 'fake_playback.dart';

final a = track('a', 'Moscow Mule');
final b = track('b', 'Tití Me Preguntó');
final c = track('c', 'Me Porto Bonito');
final album3 = CollectionDto(id: 'MPREx', title: 'Un Verano Sin Ti', tracks: [a, b, c]);

Finder inNavBar(String text) => find.descendant(of: find.byType(NavigationBar), matching: find.text(text));

int downloadCalls(FakeEngine e) => e.calls.where((x) => x.startsWith('downloadTrack:')).length;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('la cola de descargas se retoma al abrir', () async {
    final dir = Directory.systemTemp.createTempSync('ytm_downloads');
    addTearDown(() => dir.deleteSync(recursive: true));
    final e = FakeEngine()..downloadGate = Completer<void>();
    final m1 = DownloadManager(e, dir);
    await m1.downloadCollection(album3, album: true);
    await Future<void>.delayed(Duration.zero);
    // Se cierra la app a la mitad: dos bajándose, una esperando.
    expect(downloadCalls(e), 2);
    e.downloadGate = null;
    final m2 = DownloadManager(e, dir);
    await m2.resume();
    await m2.idle;
    expect(e.calls.where((x) => x.startsWith('downloadTrack:')).toSet().length, 3);
    expect(m2.progressOf(album3), (3, 3));
    expect(m2.isListRequested('MPREx'), isTrue);
  });

  test('la cola guardada queda al día aunque terminen varias a la vez', () async {
    final dir = Directory.systemTemp.createTempSync('ytm_downloads');
    addTearDown(() => dir.deleteSync(recursive: true));
    final e = FakeEngine();
    final m = DownloadManager(e, dir);
    await m.downloadCollection(album3, album: true);
    await m.idle;
    // Lo último que se guardó: nada pendiente y el álbum pedido.
    await Future<void>.delayed(const Duration(milliseconds: 50));
    final saved = jsonDecode(File('${dir.path}${Platform.pathSeparator}download_queue.json').readAsStringSync())
        as Map<String, Object?>;
    expect(saved['jobs'], isEmpty);
    expect(saved['lists'], ['MPREx']);
    expect(dir.listSync().where((f) => f.path.endsWith('.tmp')), isEmpty);
  });

  test('error de red deja pendiente y no repite en bucle', () async {
    final e = FakeEngine(networkError: {'a'});
    final m = DownloadManager(e, null);
    addTearDown(m.dispose);
    await m.downloadTrack(a);
    await m.idle;
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(m.stateOf('a'), DownloadState.pendiente);
    expect(e.calls.where((x) => x == 'downloadTrack:a').length, lessThan(3));
  });

  test('sin espacio se detiene y avisa', () async {
    final e = FakeEngine();
    final m = DownloadManager(e, null, freeBytes: () async => 500 << 20);
    await m.downloadTrack(a);
    await m.idle;
    expect(m.notice.value, S.sinEspacio);
    expect(e.calls, isNot(contains('downloadTrack:a')));
    expect(m.stateOf('a'), DownloadState.pendiente);
  });

  test('quitar un álbum conserva lo que está en otro', () async {
    final e = FakeEngine();
    final m = DownloadManager(e, null);
    final other = CollectionDto(id: 'PL1', title: 'Mix', tracks: [c]);
    await m.downloadCollection(album3, album: true);
    await m.downloadCollection(other, album: false);
    await m.idle;
    await m.removeList(album3);
    expect(m.isDownloaded('a'), isFalse);
    expect(m.isDownloaded('c'), isTrue);
    expect(m.isListRequested('MPREx'), isFalse);
  });

  testWidgets('álbum muestra Descargando n de m y luego Descargado', (t) async {
    final e = FakeEngine(
      songs: [a, b, c],
      shelves: const [
        ShelfDto(
          title: 'Álbumes para ti',
          cards: [CardDto(title: 'Un Verano Sin Ti', subtitle: 'Bad Bunny', target: AlbumTarget('MPREx'))],
        ),
      ],
    )..downloadGate = Completer<void>();
    await t.pumpWidget(appWith(e, fakePlayer(e)));
    await t.pumpAndSettle();
    await t.tap(find.text('Un Verano Sin Ti'));
    await t.pumpAndSettle();
    await t.tap(find.text(S.descargar));
    await t.pump();
    expect(find.text(S.descargando(0, 3)), findsOneWidget);
    e.downloadGate!.complete();
    await t.pump();
    await t.pumpAndSettle();
    expect(find.text(S.descargado), findsOneWidget);
    expect(e.savedLists['MPREx']?.$2, isTrue);
  });

  testWidgets('Descargas se ve sin sesión y sin red', (t) async {
    final e = FakeEngine(offline: true, downloaded: [a]);
    await t.pumpWidget(appWith(e, fakePlayer(e)));
    await t.pumpAndSettle();
    await t.tap(inNavBar(S.biblioteca));
    await t.pumpAndSettle();
    expect(find.text(S.iniciarSesion), findsOneWidget);
    await t.tap(find.text(S.descargas));
    await t.pumpAndSettle();
    expect(find.text(S.cancionesDescargadas), findsOneWidget);
    await t.tap(find.text(S.cancionesDescargadas));
    await t.pumpAndSettle();
    expect(find.text('Moscow Mule'), findsOneWidget);
  });

  testWidgets('Inicio sin red ofrece ver las descargas', (t) async {
    final e = FakeEngine(offline: true, downloaded: [a]);
    await t.pumpWidget(appWith(e, fakePlayer(e)));
    await t.pumpAndSettle();
    expect(find.text(S.errorRed), findsOneWidget);
    await t.tap(find.text(S.verDescargas));
    await t.pumpAndSettle();
    expect(find.text(S.cancionesDescargadas), findsOneWidget);
  });

  test('sin red salta las no descargadas', () async {
    final e = FakeEngine(offline: true, downloaded: [b]);
    final p = PlayerService(e, QueueModel(), player: FakePlayback(), isDownloaded: e.saved.containsKey);
    await p.playTracks([a, b], 0);
    expect(p.notice.value, S.sinConexionCancion);
    expect(e.calls, contains('prepareAudio:b'));
    expect(e.calls.any((x) => x.startsWith('radio:')), isFalse);
  });
}
