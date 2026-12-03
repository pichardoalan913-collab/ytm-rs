import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:material_ui/material_ui.dart';

import 'app_scope.dart';
import 'home_page.dart';
import 'library_page.dart';
import 'now_playing_page.dart';
import 'search_page.dart';
import 'strings.dart';
import 'widgets/thumb.dart';

/// Las tres pestañas, con la barra de lo que suena encima. Cada pestaña tiene su propia
/// pila de páginas, así un álbum abierto en Inicio sigue ahí al volver de Buscar.
class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  static const _pages = <Widget>[HomePage(), SearchPage(), LibraryPage()];

  final _navigators = List.generate(_pages.length, (_) => GlobalKey<NavigatorState>());

  /// Una pestaña se arma la primera vez que se abre.
  final _visited = <int>{0};
  int _tab = 0;

  /// De dónde vienen los avisos que se muestran abajo: el reproductor y la cuenta.
  AppScope? _scope;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_scope == null) {
      final scope = _scope = AppScope.of(context);
      scope.player.notice.addListener(_onPlayerNotice);
      scope.session.notice.addListener(_onSessionNotice);
      scope.downloads.notice.addListener(_onDownloadsNotice);
    }
  }

  @override
  void dispose() {
    _scope?.player.notice.removeListener(_onPlayerNotice);
    _scope?.session.notice.removeListener(_onSessionNotice);
    _scope?.downloads.notice.removeListener(_onDownloadsNotice);
    super.dispose();
  }

  void _onPlayerNotice() => _show(_scope?.player.notice.value);

  void _onSessionNotice() => _show(_scope?.session.notice.value);

  void _onDownloadsNotice() => _show(_scope?.downloads.notice.value);

  void _show(String? text) {
    if (text != null && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
    }
  }

  void _select(int i) {
    if (i == _tab) {
      // Tocar la pestaña en la que ya está vuelve a su página principal.
      _navigators[i].currentState?.popUntil((r) => r.isFirst);
      return;
    }
    setState(() {
      _tab = i;
      _visited.add(i);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: _tab,
        children: [
          for (var i = 0; i < _pages.length; i++)
            _visited.contains(i)
                ? Navigator(
                    key: _navigators[i],
                    onGenerateRoute: (settings) => MaterialPageRoute<void>(settings: settings, builder: (_) => _pages[i]),
                  )
                : const SizedBox.shrink(),
        ],
      ),
      bottomNavigationBar: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const MiniPlayer(),
          NavigationBar(
            selectedIndex: _tab,
            onDestinationSelected: _select,
            destinations: const [
              NavigationDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home), label: S.inicio),
              NavigationDestination(icon: Icon(Icons.search), label: S.buscar),
              NavigationDestination(
                icon: Icon(Icons.library_music_outlined),
                selectedIcon: Icon(Icons.library_music),
                label: S.biblioteca,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// La barra de "reproduciendo": portada, título · artistas, ⏸ y ⏭. Al tocarla abre
/// Reproduciendo.
class MiniPlayer extends StatelessWidget {
  const MiniPlayer({super.key});

  @override
  Widget build(BuildContext context) {
    final player = AppScope.of(context).player;
    return StreamBuilder<MediaItem?>(
      stream: player.mediaItem,
      initialData: player.mediaItem.value,
      builder: (context, snap) {
        final m = snap.data;
        if (m == null) {
          return const SizedBox.shrink();
        }
        final artist = m.artist;
        return Material(
          color: Theme.of(context).colorScheme.surfaceContainerHigh,
          child: InkWell(
            onTap: () => Navigator.of(context, rootNavigator: true)
                .push(MaterialPageRoute<void>(fullscreenDialog: true, builder: (_) => const NowPlayingPage())),
            child: SizedBox(
              height: 64,
              child: Row(
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: ArtThumb(url: m.artUri?.toString(), size: 48),
                  ),
                  Expanded(
                    child: Text(
                      artist == null || artist.isEmpty ? m.title : '${m.title} · $artist',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  StreamBuilder<PlaybackState>(
                    stream: player.playbackState,
                    initialData: player.playbackState.value,
                    builder: (context, st) {
                      final s = st.requireData;
                      if (s.processingState == AudioProcessingState.loading) {
                        return const SizedBox(
                          width: 48,
                          height: 48,
                          child: Padding(padding: EdgeInsets.all(14), child: CircularProgressIndicator(strokeWidth: 2)),
                        );
                      }
                      return IconButton(
                        icon: Icon(s.playing ? Icons.pause : Icons.play_arrow),
                        onPressed: () => unawaited(s.playing ? player.pause() : player.play()),
                      );
                    },
                  ),
                  IconButton(
                    icon: const Icon(Icons.skip_next),
                    onPressed: () => unawaited(player.skipToNext()),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
