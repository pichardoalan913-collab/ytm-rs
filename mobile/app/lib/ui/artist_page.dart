import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../engine/dto.dart';
import 'app_scope.dart';
import 'strings.dart';
import 'widgets/card_tile.dart';
import 'widgets/loader.dart';
import 'widgets/thumb.dart';
import 'widgets/track_tile.dart';

/// Un artista: sus canciones más escuchadas, álbumes y sencillos, y su radio.
class ArtistPage extends StatelessWidget {
  const ArtistPage({super.key, required this.id});

  final String id;

  @override
  Widget build(BuildContext context) {
    final engine = AppScope.of(context).engine;
    return Scaffold(
      appBar: AppBar(),
      body: Loader<ArtistDto>(
        load: () => engine.artist(id),
        builder: (context, a) => _Artist(a),
      ),
    );
  }
}

class _Artist extends StatelessWidget {
  const _Artist(this.a);

  final ArtistDto a;

  Future<void> _radio(BuildContext context, String mix) async {
    final scope = AppScope.of(context);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final list = await scope.engine.playlist(mix);
      await scope.player.playTracks(list.tracks, 0);
    } on Exception catch (e) {
      debugPrint('artist radio failed: $e');
      messenger.showSnackBar(const SnackBar(content: Text(S.errorRed)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final player = AppScope.of(context).player;
    final mix = a.mix;
    return ListView(
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              ArtThumb(url: a.thumbUrl, size: 180, circle: true),
              const SizedBox(height: 12),
              Text(a.name, style: Theme.of(context).textTheme.headlineSmall, textAlign: TextAlign.center),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  FilledButton.icon(
                    onPressed: a.top.isEmpty ? null : () => unawaited(player.playTracks(a.top, 0)),
                    icon: const Icon(Icons.play_arrow),
                    label: const Text(S.reproducir),
                  ),
                  if (mix != null) ...[
                    const SizedBox(width: 12),
                    OutlinedButton.icon(
                      onPressed: () => unawaited(_radio(context, mix)),
                      icon: const Icon(Icons.radio),
                      label: const Text(S.radio),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
        if (a.top.isNotEmpty) ...[
          const SectionTitle(S.canciones),
          for (var i = 0; i < a.top.length; i++)
            TrackTile(track: a.top[i], onTap: () => unawaited(player.playTracks(a.top, i))),
        ],
        if (a.albums.isNotEmpty)
          Carousel(
            title: S.albumes,
            children: [for (final c in a.albums) CardTile.card(c, onTap: () => openCard(context, c))],
          ),
        if (a.singles.isNotEmpty)
          Carousel(
            title: S.sencillos,
            children: [for (final c in a.singles) CardTile.card(c, onTap: () => openCard(context, c))],
          ),
        const SizedBox(height: 16),
      ],
    );
  }
}
