import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../engine/dto.dart';
import '../app_scope.dart';
import '../artist_page.dart';
import '../collection_page.dart';
import 'thumb.dart';
import 'track_tile.dart';

/// Abre lo que muestra una tarjeta: un álbum o una playlist en su página, un artista en
/// la suya, y una canción la toca con su radio.
void openCard(BuildContext context, CardDto card) {
  final scope = AppScope.of(context);
  final nav = Navigator.of(context);
  switch (card.target) {
    case AlbumTarget(:final id):
      nav.push(MaterialPageRoute<void>(builder: (_) => CollectionPage(load: () => scope.engine.album(id), album: true)));
    case PlaylistTarget(:final id):
      nav.push(MaterialPageRoute<void>(builder: (_) => CollectionPage(load: () => scope.engine.playlist(id))));
    case ArtistTarget(:final id):
      nav.push(MaterialPageRoute<void>(builder: (_) => ArtistPage(id: id)));
    case SongTarget(:final videoId):
      final t = TrackDto(videoId: videoId, title: card.title, artists: card.subtitle, thumbUrl: card.thumbUrl);
      unawaited(scope.player.playTrack(t));
    case OtherTarget():
      break;
  }
}

/// Una tarjeta de un carrusel: portada, título y subtítulo.
class CardTile extends StatelessWidget {
  const CardTile({super.key, required this.title, this.subtitle = '', this.thumbUrl, this.circle = false, this.onTap});

  CardTile.card(CardDto card, {super.key, this.onTap})
      : title = card.title,
        subtitle = card.subtitle,
        thumbUrl = card.thumbUrl,
        circle = card.target is ArtistTarget;

  final String title;
  final String subtitle;
  final String? thumbUrl;
  final bool circle;
  final VoidCallback? onTap;

  static const width = 148.0;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return SizedBox(
      width: width,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: Column(
            crossAxisAlignment: circle ? CrossAxisAlignment.center : CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              ArtThumb(url: thumbUrl, size: width - 8, circle: circle),
              const SizedBox(height: 6),
              Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: text.bodyMedium),
              if (subtitle.isNotEmpty)
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: text.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Una fila de tarjetas que se desliza de lado, con su título.
class Carousel extends StatelessWidget {
  const Carousel({super.key, required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionTitle(title),
        SizedBox(
          height: CardTile.width + 84,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            children: children,
          ),
        ),
      ],
    );
  }
}

/// Una tarjeta en una lista vertical (resultados de búsqueda, biblioteca).
class CardListTile extends StatelessWidget {
  const CardListTile(this.card, {super.key});

  final CardDto card;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: ArtThumb(url: card.thumbUrl, size: 48, circle: card.target is ArtistTarget),
      title: Text(card.title, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: card.subtitle.isEmpty ? null : Text(card.subtitle, maxLines: 1, overflow: TextOverflow.ellipsis),
      enabled: card.target is! OtherTarget,
      onTap: () => openCard(context, card),
    );
  }
}
