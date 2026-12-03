import 'dart:async';
import 'dart:math';

import 'package:audio_service/audio_service.dart';
import 'package:material_ui/material_ui.dart';

import '../engine/dto.dart';
import '../player/player_service.dart';
import 'app_scope.dart';
import 'lyrics_view.dart';
import 'queue_page.dart';
import 'strings.dart';
import 'widgets/thumb.dart';

/// "3:07" para una posición en milisegundos.
String clock(num ms) {
  final s = ms ~/ 1000;
  return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
}

/// Lo que suena: portada (o letras), me gusta, progreso y controles.
class NowPlayingPage extends StatefulWidget {
  const NowPlayingPage({super.key});

  @override
  State<NowPlayingPage> createState() => _NowPlayingPageState();
}

class _NowPlayingPageState extends State<NowPlayingPage> {
  bool _showLyrics = false;
  String? _lyricsId;
  Future<LyricsDto?>? _lyrics;

  /// Las letras se piden una vez por canción.
  Future<LyricsDto?> _lyricsOf(TrackDto t) {
    final cached = _lyrics;
    if (cached != null && _lyricsId == t.videoId) {
      return cached;
    }
    _lyricsId = t.videoId;
    return _lyrics = AppScope.of(context).engine.lyrics(t);
  }

  @override
  Widget build(BuildContext context) {
    final player = AppScope.of(context).player;
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.keyboard_arrow_down),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: const Text(S.reproduciendo),
        centerTitle: true,
        actions: [
          IconButton(
            icon: const Icon(Icons.queue_music),
            tooltip: S.cola,
            onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const QueuePage())),
          ),
        ],
      ),
      body: StreamBuilder<MediaItem?>(
        stream: player.mediaItem,
        initialData: player.mediaItem.value,
        builder: (context, snap) {
          final m = snap.data;
          if (m == null) {
            return const SizedBox.shrink();
          }
          final current = player.queueModel.current;
          final track = current?.videoId == m.id ? current : null;
          final text = Theme.of(context).textTheme;
          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Column(
                children: [
                  Expanded(
                    child: _showLyrics && track != null
                        ? _lyricsPane(player, track)
                        : LayoutBuilder(
                            builder: (context, box) => Center(
                              child: ArtThumb(url: m.artUri?.toString(), size: min(box.maxWidth, box.maxHeight)),
                            ),
                          ),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(m.title, style: text.titleLarge, maxLines: 1, overflow: TextOverflow.ellipsis),
                            Text(m.artist ?? '', style: text.bodyMedium, maxLines: 1, overflow: TextOverflow.ellipsis),
                          ],
                        ),
                      ),
                      _LikeButton(videoId: m.id),
                    ],
                  ),
                  _Progress(player: player, duration: m.duration),
                  _Controls(player: player),
                  TextButton.icon(
                    onPressed: () => setState(() => _showLyrics = !_showLyrics),
                    icon: Icon(_showLyrics ? Icons.image : Icons.lyrics),
                    label: const Text(S.letras),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _lyricsPane(PlayerService player, TrackDto track) {
    return FutureBuilder<LyricsDto?>(
      future: _lyricsOf(track),
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snap.hasError) {
          return const Center(child: Text(S.errorRed));
        }
        final lyrics = snap.data;
        if (lyrics == null || lyrics.lines.isEmpty) {
          return const Center(child: Text(S.sinLetras));
        }
        return StreamBuilder<Duration>(
          stream: player.positionStream,
          builder: (context, pos) => LyricsView(lyrics: lyrics, position: pos.data ?? Duration.zero),
        );
      },
    );
  }
}

class _LikeButton extends StatelessWidget {
  const _LikeButton({required this.videoId});

  final String videoId;

  @override
  Widget build(BuildContext context) {
    final session = AppScope.of(context).session;
    return ListenableBuilder(
      listenable: session,
      builder: (context, _) {
        final liked = session.isLiked(videoId);
        return IconButton(
          icon: Icon(liked ? Icons.favorite : Icons.favorite_border),
          tooltip: S.meGusta,
          // Sin sesión, YouTube no guarda los me gusta.
          onPressed: session.account == null
              ? null
              : () async {
                  final messenger = ScaffoldMessenger.of(context);
                  try {
                    await session.setLike(videoId, like: !liked);
                  } on Exception catch (e) {
                    debugPrint('like failed: $e');
                    messenger.showSnackBar(const SnackBar(content: Text(S.errorRed)));
                  }
                },
        );
      },
    );
  }
}

class _Progress extends StatefulWidget {
  const _Progress({required this.player, this.duration});

  final PlayerService player;
  final Duration? duration;

  @override
  State<_Progress> createState() => _ProgressState();
}

class _ProgressState extends State<_Progress> {
  /// Dónde está el dedo mientras arrastra.
  double? _drag;

  @override
  Widget build(BuildContext context) {
    final total = (widget.duration ?? Duration.zero).inMilliseconds.toDouble();
    return StreamBuilder<Duration>(
      stream: widget.player.positionStream,
      builder: (context, snap) {
        final top = max(total, 0.0);
        final at = (_drag ?? (snap.data ?? Duration.zero).inMilliseconds.toDouble()).clamp(0.0, top);
        return Column(
          children: [
            Slider(
              value: at,
              max: total > 0 ? total : 1,
              onChanged: total > 0 ? (v) => setState(() => _drag = v) : null,
              onChangeEnd: (v) {
                unawaited(widget.player.seek(Duration(milliseconds: v.round())));
                setState(() => _drag = null);
              },
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [Text(clock(at)), Text(clock(total))],
              ),
            ),
          ],
        );
      },
    );
  }
}

class _Controls extends StatelessWidget {
  const _Controls({required this.player});

  final PlayerService player;

  static AudioServiceRepeatMode _nextRepeat(AudioServiceRepeatMode m) => switch (m) {
        AudioServiceRepeatMode.none => AudioServiceRepeatMode.all,
        AudioServiceRepeatMode.all || AudioServiceRepeatMode.group => AudioServiceRepeatMode.one,
        AudioServiceRepeatMode.one => AudioServiceRepeatMode.none,
      };

  @override
  Widget build(BuildContext context) {
    final on = Theme.of(context).colorScheme.primary;
    return StreamBuilder<PlaybackState>(
      stream: player.playbackState,
      initialData: player.playbackState.value,
      builder: (context, snap) {
        final st = snap.requireData;
        final shuffled = st.shuffleMode != AudioServiceShuffleMode.none;
        final repeat = st.repeatMode;
        final loading = st.processingState == AudioProcessingState.loading;
        return Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            IconButton(
              icon: Icon(Icons.shuffle, color: shuffled ? on : null),
              onPressed: () => unawaited(
                player.setShuffleMode(shuffled ? AudioServiceShuffleMode.none : AudioServiceShuffleMode.all),
              ),
            ),
            IconButton(
              iconSize: 36,
              icon: const Icon(Icons.skip_previous),
              onPressed: () => unawaited(player.skipToPrevious()),
            ),
            loading
                ? const SizedBox(width: 64, height: 64, child: Padding(padding: EdgeInsets.all(16), child: CircularProgressIndicator()))
                : IconButton.filled(
                    iconSize: 48,
                    icon: Icon(st.playing ? Icons.pause : Icons.play_arrow),
                    onPressed: () => unawaited(st.playing ? player.pause() : player.play()),
                  ),
            IconButton(
              iconSize: 36,
              icon: const Icon(Icons.skip_next),
              onPressed: () => unawaited(player.skipToNext()),
            ),
            IconButton(
              icon: Icon(
                repeat == AudioServiceRepeatMode.one ? Icons.repeat_one : Icons.repeat,
                color: repeat != AudioServiceRepeatMode.none ? on : null,
              ),
              onPressed: () => unawaited(player.setRepeatMode(_nextRepeat(repeat))),
            ),
          ],
        );
      },
    );
  }
}
