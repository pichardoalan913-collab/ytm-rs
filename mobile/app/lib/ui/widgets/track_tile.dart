import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:material_ui/material_ui.dart';

import '../../engine/dto.dart';
import '../app_scope.dart';
import '../strings.dart';
import 'thumb.dart';

/// Una canción en una lista; la que suena lleva un parlante y la descargada, su marca.
/// Manteniéndola presionada: descargar o quitar la descarga.
class TrackTile extends StatelessWidget {
  const TrackTile({super.key, required this.track, required this.onTap, this.selected = false});

  final TrackDto track;
  final VoidCallback onTap;
  final bool selected;

  Future<void> _menu(BuildContext context) async {
    final downloads = AppScope.of(context).downloads;
    final downloaded = downloads.isDownloaded(track.videoId);
    final choice = await showModalBottomSheet<bool>(
      context: context,
      builder: (context) => SafeArea(
        child: ListTile(
          leading: Icon(downloaded ? Icons.delete_outline : Icons.download),
          title: Text(downloaded ? S.quitarDescarga : S.descargar),
          onTap: () => Navigator.of(context).pop(true),
        ),
      ),
    );
    if (choice != true) {
      return;
    }
    unawaited(downloaded ? downloads.removeTrack(track.videoId) : downloads.downloadTrack(track));
  }

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final scheme = Theme.of(context).colorScheme;
    return ListTile(
      leading: ArtThumb(url: track.thumbUrl, size: 48),
      title: Text(track.title, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: ListenableBuilder(
        listenable: scope.downloads,
        builder: (context, _) => Row(
          children: [
            if (scope.downloads.isDownloaded(track.videoId))
              Padding(
                padding: const EdgeInsets.only(right: 4),
                child: Icon(Icons.download_done, size: 16, color: scheme.primary),
              ),
            Expanded(child: Text(track.artists, maxLines: 1, overflow: TextOverflow.ellipsis)),
          ],
        ),
      ),
      trailing: StreamBuilder<MediaItem?>(
        stream: scope.player.mediaItem,
        builder: (context, now) =>
            now.data?.id == track.videoId ? Icon(Icons.volume_up, color: scheme.primary) : const SizedBox.shrink(),
      ),
      selected: selected,
      enabled: track.playable,
      onTap: onTap,
      onLongPress: track.playable ? () => unawaited(_menu(context)) : null,
    );
  }
}

/// El título de una sección de una lista.
class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 8),
      child: Text(text, style: Theme.of(context).textTheme.titleLarge),
    );
  }
}
