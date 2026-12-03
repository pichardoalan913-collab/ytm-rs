import 'package:audio_service/audio_service.dart';
import 'package:material_ui/material_ui.dart';

import '../../engine/dto.dart';
import '../app_scope.dart';
import 'thumb.dart';

/// Una canción en una lista; la que suena lleva un parlante.
class TrackTile extends StatelessWidget {
  const TrackTile({super.key, required this.track, required this.onTap, this.selected = false});

  final TrackDto track;
  final VoidCallback onTap;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final player = AppScope.of(context).player;
    return ListTile(
      leading: Thumb(url: track.thumbUrl, size: 48),
      title: Text(track.title, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(track.artists, maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: StreamBuilder<MediaItem?>(
        stream: player.mediaItem,
        builder: (context, now) => now.data?.id == track.videoId
            ? Icon(Icons.volume_up, color: Theme.of(context).colorScheme.primary)
            : const SizedBox.shrink(),
      ),
      selected: selected,
      enabled: track.playable,
      onTap: onTap,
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
