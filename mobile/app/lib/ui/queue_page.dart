import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'app_scope.dart';
import 'strings.dart';
import 'widgets/track_tile.dart';

/// La cola: la que suena marcada; tocar otra salta a esa.
class QueuePage extends StatelessWidget {
  const QueuePage({super.key});

  @override
  Widget build(BuildContext context) {
    final player = AppScope.of(context).player;
    final queue = player.queueModel;
    return Scaffold(
      appBar: AppBar(title: const Text(S.cola)),
      body: ListenableBuilder(
        listenable: queue,
        builder: (context, _) {
          final items = queue.items;
          return ListView.builder(
            itemCount: items.length,
            itemBuilder: (context, i) => TrackTile(
              track: items[i],
              selected: i == queue.index,
              onTap: () => unawaited(player.skipToQueueItem(i)),
            ),
          );
        },
      ),
    );
  }
}
