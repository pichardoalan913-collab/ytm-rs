import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:just_audio/just_audio.dart';

import '../engine/dto.dart';
import '../engine/music_engine.dart';
import 'strings.dart';

/// Buscar canciones y reproducir una: la canción se baja entera a la caché y suena desde
/// el archivo, como en ytm-rs en la PC.
class SearchPage extends StatefulWidget {
  const SearchPage({super.key, required this.engine});

  final MusicEngine engine;

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  List<TrackDto> _songs = const [];
  String? _error;
  bool _searching = false;

  /// La que se está bajando, y la que suena.
  String? _preparing;
  String? _playing;

  /// Se crea con la primera canción: las pruebas de la pantalla no lo necesitan.
  AudioPlayer? _player;

  @override
  void dispose() {
    _player?.dispose();
    super.dispose();
  }

  Future<void> _search(String query) async {
    final q = query.trim();
    if (q.isEmpty) {
      return;
    }
    setState(() {
      _searching = true;
      _error = null;
    });
    try {
      final found = await widget.engine.search(q);
      if (mounted) {
        setState(() => _songs = found.songs);
      }
    } on Exception catch (e) {
      debugPrint('search failed: $e');
      if (mounted) {
        setState(() => _error = S.errorRed);
      }
    } finally {
      if (mounted) {
        setState(() => _searching = false);
      }
    }
  }

  Future<void> _play(TrackDto t) async {
    setState(() => _preparing = t.videoId);
    try {
      final prepared = await widget.engine.prepareAudio(t.videoId, keep: [if (_playing != null) _playing!]);
      if (!mounted) {
        return;
      }
      switch (prepared) {
        case PreparedFile(:final path):
          final player = _player ??= AudioPlayer();
          await player.setFilePath(path);
          unawaited(player.play());
          if (mounted) {
            setState(() => _playing = t.videoId);
          }
        case PreparedUnplayable(:final reason):
          debugPrint('unplayable ${t.videoId}: $reason');
          _say(S.noDisponible);
      }
    } on Exception catch (e) {
      debugPrint('prepare failed: $e');
      if (mounted) {
        _say(S.errorRed);
      }
    } finally {
      if (mounted) {
        setState(() => _preparing = null);
      }
    }
  }

  void _say(String text) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text(S.appName)),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: TextField(
              decoration: const InputDecoration(
                hintText: S.buscarHint,
                prefixIcon: Icon(Icons.search),
                border: OutlineInputBorder(),
              ),
              textInputAction: TextInputAction.search,
              onSubmitted: _search,
            ),
          ),
          if (_searching) const LinearProgressIndicator(),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.all(12),
              child: Text(_error!),
            ),
          Expanded(
            child: ListView.builder(
              itemCount: _songs.length,
              itemBuilder: (context, i) {
                final t = _songs[i];
                final thumb = t.thumbUrl;
                return ListTile(
                  leading: thumb == null
                      ? const Icon(Icons.music_note)
                      : Image.network(thumb, width: 48, height: 48, fit: BoxFit.cover),
                  title: Text(t.title),
                  subtitle: Text(t.artists),
                  trailing: _preparing == t.videoId
                      ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                      : _playing == t.videoId
                          ? const Icon(Icons.volume_up)
                          : null,
                  enabled: t.playable && _preparing == null,
                  onTap: () => _play(t),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
