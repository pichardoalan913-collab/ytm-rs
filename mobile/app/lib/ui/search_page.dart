import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../engine/dto.dart';
import 'app_scope.dart';
import 'strings.dart';
import 'widgets/card_tile.dart';
import 'widgets/track_tile.dart';

/// Buscar canciones, álbumes, artistas y playlists. Una canción suena con su radio.
class SearchPage extends StatefulWidget {
  const SearchPage({super.key});

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  SearchDto? _found;
  String _query = '';
  bool _searching = false;
  bool _failed = false;

  Future<void> _search(String query) async {
    final q = query.trim();
    if (q.isEmpty) {
      return;
    }
    final engine = AppScope.of(context).engine;
    setState(() {
      _query = q;
      _searching = true;
      _failed = false;
    });
    try {
      final found = await engine.search(q);
      if (mounted && q == _query) {
        setState(() => _found = found);
      }
    } on Exception catch (e) {
      debugPrint('search failed: $e');
      if (mounted && q == _query) {
        setState(() => _failed = true);
      }
    } finally {
      if (mounted && q == _query) {
        setState(() => _searching = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: TextField(
          decoration: const InputDecoration(
            hintText: S.buscarHint,
            prefixIcon: Icon(Icons.search),
            border: InputBorder.none,
          ),
          textInputAction: TextInputAction.search,
          onSubmitted: _search,
        ),
      ),
      body: Column(
        children: [
          if (_searching) const LinearProgressIndicator(),
          Expanded(child: _results()),
        ],
      ),
    );
  }

  Widget _results() {
    if (_failed) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(S.errorRed),
            const SizedBox(height: 12),
            FilledButton(onPressed: () => _search(_query), child: const Text(S.reintentar)),
          ],
        ),
      );
    }
    final found = _found;
    if (found == null) {
      return const SizedBox.shrink();
    }
    if (found.songs.isEmpty && found.albums.isEmpty && found.artists.isEmpty && found.playlists.isEmpty) {
      return const Center(child: Text(S.sinResultados));
    }
    final player = AppScope.of(context).player;
    return ListView(
      children: [
        if (found.songs.isNotEmpty) ...[
          const SectionTitle(S.canciones),
          for (final t in found.songs) TrackTile(track: t, onTap: () => unawaited(player.playTrack(t))),
        ],
        if (found.artists.isNotEmpty) ...[
          const SectionTitle(S.artistas),
          for (final c in found.artists) CardListTile(c),
        ],
        if (found.albums.isNotEmpty) ...[
          const SectionTitle(S.albumes),
          for (final c in found.albums) CardListTile(c),
        ],
        if (found.playlists.isNotEmpty) ...[
          const SectionTitle(S.playlists),
          for (final c in found.playlists) CardListTile(c),
        ],
      ],
    );
  }
}
