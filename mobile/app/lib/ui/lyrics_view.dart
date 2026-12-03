import 'package:material_ui/material_ui.dart';

import '../engine/dto.dart';

/// La línea que va: la última que ya empezó (-1 antes de la primera).
int currentLine(List<LyricLineDto> lines, Duration position) {
  final ms = position.inMilliseconds;
  return lines.lastIndexWhere((l) => l.startMs <= ms);
}

/// Las letras. Sincronizadas, resalta la línea que va y la sigue con el scroll; si no,
/// como texto normal.
class LyricsView extends StatefulWidget {
  const LyricsView({super.key, required this.lyrics, required this.position});

  final LyricsDto lyrics;
  final Duration position;

  /// La clave de la línea resaltada.
  static const currentKey = ValueKey('lyric-current');

  @override
  State<LyricsView> createState() => _LyricsViewState();
}

class _LyricsViewState extends State<LyricsView> {
  final _current = GlobalKey();
  int _shown = -1;

  int get _now => widget.lyrics.synced ? currentLine(widget.lyrics.lines, widget.position) : -1;

  @override
  void initState() {
    super.initState();
    _follow();
  }

  @override
  void didUpdateWidget(LyricsView oldWidget) {
    super.didUpdateWidget(oldWidget);
    _follow();
  }

  /// Si cambió la línea, la lleva al centro después de dibujarla.
  void _follow() {
    final now = _now;
    if (now == _shown) {
      return;
    }
    _shown = now;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final c = _current.currentContext;
      if (mounted && c != null) {
        Scrollable.ensureVisible(c, alignment: 0.4, duration: const Duration(milliseconds: 300), curve: Curves.easeOut);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = theme.textTheme.titleLarge;
    final now = _now;
    final lines = widget.lyrics.lines;
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(vertical: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < lines.length; i++)
            Padding(
              key: i == now ? _current : null,
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Text(
                lines[i].text,
                key: i == now ? LyricsView.currentKey : null,
                style: i == now
                    ? style?.copyWith(fontWeight: FontWeight.bold, color: theme.colorScheme.onSurface)
                    : style?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
            ),
          if (widget.lyrics.source.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 16),
              child: Text(widget.lyrics.source, style: theme.textTheme.bodySmall),
            ),
        ],
      ),
    );
  }
}
