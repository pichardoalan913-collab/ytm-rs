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

/// Un álbum o una playlist: "Reproducir", "Aleatorio", "Descargar" y sus canciones.
class CollectionPage extends StatelessWidget {
  const CollectionPage({super.key, required this.load, this.album = false, this.downloadable = true});

  final Future<CollectionDto> Function() load;

  /// Un álbum (si no, una playlist), para guardarla así en las descargas.
  final bool album;

  /// Con el botón "Descargar" (no en "Canciones descargadas").
  final bool downloadable;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(),
      body: Loader<CollectionDto>(
        load: load,
        builder: (context, c) => _Collection(c, album: album, downloadable: downloadable),
      ),
    );
  }
}

class _Collection extends StatelessWidget {
  const _Collection(this.c, {required this.album, required this.downloadable});

  final CollectionDto c;
  final bool album;
  final bool downloadable;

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
              ArtThumb(url: c.thumbUrl, size: 200),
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
              if (downloadable && playable) ...[
                const SizedBox(height: 8),
                _DownloadButton(c, album: album),
              ],
            ],
          ),
        ),
        for (var i = 0; i < tracks.length; i++)
          TrackTile(track: tracks[i], onTap: () => unawaited(player.playTracks(tracks, i))),
      ],
    );
  }
}

/// "Descargar", luego "Descargando 12 de 40" y al final "Descargado" (que la quita).
class _DownloadButton extends StatelessWidget {
  const _DownloadButton(this.c, {required this.album});

  final CollectionDto c;
  final bool album;

  Future<void> _remove(BuildContext context) async {
    final downloads = AppScope.of(context).downloads;
    final remove = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(c.title),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text(S.cancelar)),
          TextButton(onPressed: () => Navigator.of(context).pop(true), child: const Text(S.quitarDescarga)),
        ],
      ),
    );
    if (remove == true) {
      await downloads.removeList(c);
    }
  }

  @override
  Widget build(BuildContext context) {
    final downloads = AppScope.of(context).downloads;
    return ListenableBuilder(
      listenable: downloads,
      builder: (context, _) {
        if (!downloads.isListRequested(c.id)) {
          return TextButton.icon(
            onPressed: () => unawaited(downloads.downloadCollection(c, album: album)),
            icon: const Icon(Icons.download),
            label: const Text(S.descargar),
          );
        }
        final (done, total) = downloads.progressOf(c);
        if (done < total) {
          return TextButton.icon(
            onPressed: null,
            icon: const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
            label: Text(S.descargando(done, total)),
          );
        }
        return TextButton.icon(
          onPressed: () => unawaited(_remove(context)),
          icon: const Icon(Icons.download_done),
          label: const Text(S.descargado),
        );
      },
    );
  }
}
