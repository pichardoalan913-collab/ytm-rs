import 'package:flutter_test/flutter_test.dart';
import 'package:ytm_mobile/player/queue_model.dart';

import 'fake_engine.dart';

final a = track('a', 'A');
final b = track('b', 'B');
final c = track('c', 'C');
final d = track('d', 'D');

List<String> ids(QueueModel q) => [for (final t in q.items) t.videoId];

void main() {
  test('next al final con repeat off devuelve null', () {
    final q = QueueModel()..playList([a, b], 1);
    expect(q.next(), isNull);
  });

  test('repeat all vuelve a la primera', () {
    final q = QueueModel()
      ..playList([a, b], 1)
      ..repeat = RepeatMode.all;
    expect(q.next()!.videoId, a.videoId);
  });

  test('repeat one repite solo si no lo pidió el usuario', () {
    final q = QueueModel()
      ..playList([a, b], 0)
      ..repeat = RepeatMode.one;
    expect(q.next()!.videoId, a.videoId);
    expect(q.next(user: true)!.videoId, b.videoId);
  });

  test('addRadio no duplica', () {
    final q = QueueModel()
      ..playList([a], 0)
      ..addRadio([a, b]);
    expect(ids(q), [a.videoId, b.videoId]);
  });

  test('shuffle deja la actual en su lugar y al apagarlo vuelve el orden', () {
    final q = QueueModel()
      ..playList([a, b, c, d], 1)
      ..toggleShuffle();
    expect(q.items[q.index].videoId, b.videoId);
    expect(ids(q).toSet(), {'a', 'b', 'c', 'd'});
    q.toggleShuffle();
    expect(ids(q), ['a', 'b', 'c', 'd']);
  });

  test('la cola no guarda URLs', () {
    final q = QueueModel()..playList([a], 0);
    expect(q.items.single, same(a));
  });

  test('skipUnplayable quita la actual y sigue con la próxima', () {
    final q = QueueModel()..playList([a, b], 0);
    expect(q.skipUnplayable()!.videoId, b.videoId);
    expect(ids(q), ['b']);
    expect(q.skipUnplayable(), isNull);
    expect(q.items, isEmpty);
  });

  test('upcoming es la siguiente, o la primera con repeat all', () {
    final q = QueueModel()..playList([a, b], 0);
    expect(q.upcoming!.videoId, b.videoId);
    q.next();
    expect(q.upcoming, isNull);
    q.repeat = RepeatMode.all;
    expect(q.upcoming!.videoId, a.videoId);
  });

  test('previous en la primera se queda', () {
    final q = QueueModel()..playList([a, b], 0);
    expect(q.previous()!.videoId, a.videoId);
  });
}
