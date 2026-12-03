import 'dart:async';

import 'package:audio_session/audio_session.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ytm_mobile/player/player_service.dart';
import 'package:ytm_mobile/player/queue_model.dart';
import 'package:ytm_mobile/ui/strings.dart';

import 'fake_engine.dart';
import 'fake_playback.dart';

final a = track('a', 'A');
final b = track('b', 'B');

PlayerService svc(
  FakeEngine e, {
  FakePlayback? player,
  Stream<AudioInterruptionEvent>? interruptions,
  Stream<void>? becomingNoisy,
}) =>
    PlayerService(e, QueueModel(), player: player ?? FakePlayback(), interruptions: interruptions, becomingNoisy: becomingNoisy);

Future<void> pump() => Future<void>.delayed(Duration.zero);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('toca la canción desde el archivo que da el motor', () async {
    final player = FakePlayback();
    final p = svc(FakeEngine(), player: player);
    await p.playTracks([a, b], 0);
    expect(player.file, '/cache/a.m4a');
    expect(p.playbackState.value.playing, isTrue);
    expect(p.mediaItem.value!.title, 'A');
  });

  test('Unplayable salta a la siguiente y avisa', () async {
    final e = FakeEngine(unplayable: {'a'});
    final p = svc(e);
    await p.playTracks([a, b], 0);
    expect(e.calls, contains('prepareAudio:b'));
    expect(p.notice.value, S.noDisponible);
  });

  test('error de red salta y no se cuelga', () async {
    final e = FakeEngine(networkError: {'a'});
    final p = svc(e);
    await p.playTracks([a, b], 0).timeout(const Duration(seconds: 2));
    expect(e.calls, contains('prepareAudio:b'));
    expect(p.mediaItem.value!.id, 'b');
  });

  test('una sola canción arma su radio', () async {
    final e = FakeEngine(songs: [a, b]);
    final p = svc(e);
    await p.playTracks([a], 0);
    await pump();
    expect(e.calls, contains('radio:a'));
    expect(p.queueModel.items.map((t) => t.videoId), ['a', 'b']);
  });

  test('al terminar una canción sigue la próxima, y precarga la que sigue', () async {
    final e = FakeEngine();
    final player = FakePlayback();
    final p = svc(e, player: player);
    await p.playTracks([a, b], 0);
    expect(e.calls.where((c) => c == 'prepareAudio:b'), hasLength(1));
    player.finish();
    await pump();
    await pump();
    expect(player.file, '/cache/b.m4a');
  });

  test('interrupción pausa y reanuda con shouldResume', () async {
    final ctl = StreamController<AudioInterruptionEvent>();
    final p = svc(FakeEngine(), interruptions: ctl.stream);
    await p.playTracks([a], 0);
    ctl.add(AudioInterruptionEvent(true, AudioInterruptionType.pause));
    await pump();
    expect(p.playbackState.value.playing, isFalse);
    ctl.add(AudioInterruptionEvent(false, AudioInterruptionType.pause));
    await pump();
    expect(p.playbackState.value.playing, isTrue);
  });

  test('audífonos desconectados pausa', () async {
    final noisy = StreamController<void>();
    final p = svc(FakeEngine(), becomingNoisy: noisy.stream);
    await p.playTracks([a], 0);
    noisy.add(null);
    await pump();
    expect(p.playbackState.value.playing, isFalse);
  });

  test('resuelve al darle play, no antes', () async {
    final e = FakeEngine();
    final p = svc(e);
    p.queueModel.playList([a, b], 0);
    expect(e.calls.where((c) => c.startsWith('prepareAudio')), isEmpty);
    await p.play();
    expect(e.calls, contains('prepareAudio:a'));
  });
}
