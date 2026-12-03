import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:material_ui/material_ui.dart';

import '../engine/dto.dart';
import '../engine/music_engine.dart';
import '../player/player_service.dart';
import 'strings.dart';

/// Buscar canciones y tocar una con su radio.
class SearchPage extends StatefulWidget {
  const SearchPage({super.key, required this.engine, required this.player});

  final MusicEngine engine;
  final PlayerService player;

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  List<TrackDto> _songs = const [];
  String? _error;
  bool _searching = false;

  /// La que se está bajando para empezar a sonar.
  String? _preparing;

  @override
  void initState() {
    super.initState();
    widget.player.notice.addListener(_onNotice);
  }

  @override
  void dispose() {
    widget.player.notice.removeListener(_onNotice);
    super.dispose();
  }

  void _onNotice() {
    final text = widget.player.notice.value;
    if (text != null && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
    }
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
      await widget.player.playTrack(t);
    } finally {
      if (mounted) {
        setState(() => _preparing = null);
      }
    }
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
            child: StreamBuilder<MediaItem?>(
              stream: widget.player.mediaItem,
              builder: (context, now) => ListView.builder(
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
                        : now.data?.id == t.videoId
                            ? const Icon(Icons.volume_up)
                            : null,
                    enabled: t.playable && _preparing == null,
                    onTap: () => _play(t),
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}
