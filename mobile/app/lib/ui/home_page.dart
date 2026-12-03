import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../engine/dto.dart';
import 'app_scope.dart';
import 'settings_page.dart';
import 'strings.dart';
import 'widgets/card_tile.dart';
import 'widgets/loader.dart';

/// El feed de YouTube Music: cada estante es una fila que se desliza de lado.
class HomePage extends StatelessWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context) {
    final engine = AppScope.of(context).engine;
    return Scaffold(
      appBar: AppBar(
        title: const Text(S.inicio),
        actions: const [SettingsButton()],
      ),
      body: Loader<List<ShelfDto>>(
        load: engine.home,
        builder: (context, shelves) => ListView(
          children: [
            for (final s in shelves) _Shelf(s),
            const SizedBox(height: 16),
          ],
        ),
      ),
    );
  }
}

class _Shelf extends StatelessWidget {
  const _Shelf(this.shelf);

  final ShelfDto shelf;

  @override
  Widget build(BuildContext context) {
    final player = AppScope.of(context).player;
    return Carousel(
      title: shelf.title,
      children: [
        // Una canción suena con su radio, como en YouTube Music.
        for (final t in shelf.tracks)
          CardTile(
            title: t.title,
            subtitle: t.artists,
            thumbUrl: t.thumbUrl,
            onTap: t.playable ? () => unawaited(player.playTrack(t)) : null,
          ),
        for (final c in shelf.cards) CardTile.card(c, onTap: () => openCard(context, c)),
      ],
    );
  }
}
