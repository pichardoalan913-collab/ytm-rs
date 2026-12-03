import 'dart:async';
import 'dart:math';

import 'package:audio_service/audio_service.dart';
import 'package:material_ui/material_ui.dart';

import '../engine/dto.dart';
import 'app_scope.dart';
import 'strings.dart';
import 'widgets/loader.dart';
import 'widgets/thumb.dart';
import 'widgets/track_tile.dart';

/// Un álbum o una playlist: "Reproducir", "Aleatorio" y sus canciones.
class CollectionPage extends StatelessWidget {
  const CollectionPage({super.key, required this.load});

  final Future<CollectionDto> Function() load;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(),
      body: Loader<CollectionDto>(
        load: load,
        builder: (context, c) => _Collection(c),
      ),
    );
  }
}

class _Collection extends StatelessWidget {
  const _Collection(this.c);

  final CollectionDto c;

  @override
  Widget build(BuildContext context) {
    final player = AppScope.of(context).player;
    final text = Theme.of(context).textTheme;
    final tracks = c.tracks;
    final playable = tracks.any((t) => t.playable);
    return ListView(
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              Thumb(url: c.thumbUrl, size: 200),
              const SizedBox(height: 12),
              Text(c.title, style: text.headlineSmall, textAlign: TextAlign.center),
              if (c.subtitle.isNotEmpty) Text(c.subtitle, style: text.bodyMedium, textAlign: TextAlign.center),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  FilledButton.icon(
                    onPressed: playable
                        ? () async {
                            await player.setShuffleMode(AudioServiceShuffleMode.none);
                            await player.playTracks(tracks, 0);
                          }
                        : null,
                    icon: const Icon(Icons.play_arrow),
                    label: const Text(S.reproducir),
                  ),
                  const SizedBox(width: 12),
                  OutlinedButton.icon(
                    onPressed: playable
                        ? () async {
                            await player.setShuffleMode(AudioServiceShuffleMode.all);
                            await player.playTracks(tracks, Random().nextInt(tracks.length));
                          }
                        : null,
                    icon: const Icon(Icons.shuffle),
                    label: const Text(S.aleatorio),
                  ),
                ],
              ),
            ],
          ),
        ),
        for (var i = 0; i < tracks.length; i++)
          TrackTile(track: tracks[i], onTap: () => unawaited(player.playTracks(tracks, i))),
      ],
    );
  }
}
