import 'package:material_ui/material_ui.dart';

import '../downloads/download_manager.dart';
import '../engine/dto.dart';
import '../engine/music_engine.dart';
import 'app_scope.dart';
import 'collection_page.dart';
import 'strings.dart';
import 'widgets/loader.dart';
import 'widgets/thumb.dart';

/// Abre Descargas en la pestaña donde se está.
void openDownloads(BuildContext context) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const DownloadsPage()));

/// Lo descargado, que suena sin red: "Canciones descargadas" y los álbumes y playlists.
class DownloadsPage extends StatefulWidget {
  const DownloadsPage({super.key});

  @override
  State<DownloadsPage> createState() => _DownloadsPageState();
}

class _DownloadsPageState extends State<DownloadsPage> {
  MusicEngine? _engine;
  DownloadManager? _downloads;
  late Future<DownloadsDto> _future;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_downloads == null) {
      final scope = AppScope.of(context);
      _engine = scope.engine;
      // Cada descarga que termina o se quita se ve al momento.
      _downloads = scope.downloads..addListener(_reload);
      _future = scope.engine.downloads();
    }
  }

  void _reload() {
    final engine = _engine;
    if (engine != null && mounted) {
      setState(() {
        _future = engine.downloads();
      });
    }
  }

  @override
  void dispose() {
    _downloads?.removeListener(_reload);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text(S.descargas)),
      body: FutureBuilder<DownloadsDto>(
        future: _future,
        builder: (context, snap) {
          // Al volver a leer, sigue mostrando lo anterior.
          final d = snap.data;
          if (d == null) {
            return snap.hasError
                ? OfflineView(onRetry: _reload)
                : const Center(child: CircularProgressIndicator());
          }
          return _Downloads(d);
        },
      ),
    );
  }
}

class _Downloads extends StatelessWidget {
  const _Downloads(this.d);

  final DownloadsDto d;

  @override
  Widget build(BuildContext context) {
    final engine = AppScope.of(context).engine;
    final nav = Navigator.of(context);
    if (d.tracks.isEmpty && d.lists.isEmpty) {
      return const Center(child: Text(S.sinDescargas));
    }
    return ListView(
      children: [
        if (d.tracks.isNotEmpty)
          ListTile(
            leading: const Icon(Icons.download_done),
            title: const Text(S.cancionesDescargadas),
            subtitle: Text('${S.nCanciones(d.tracks.length)} · ${S.tamano(d.bytes)}'),
            onTap: () => nav.push(
              MaterialPageRoute<void>(
                builder: (_) => CollectionPage(
                  load: () async => CollectionDto(id: 'downloads', title: S.cancionesDescargadas, tracks: d.tracks),
                  downloadable: false,
                ),
              ),
            ),
          ),
        for (final card in d.lists)
          if (card.target case AlbumTarget(:final id) || PlaylistTarget(:final id))
            ListTile(
              leading: ArtThumb(url: card.thumbUrl, size: 48),
              title: Text(card.title, maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: card.subtitle.isEmpty ? null : Text(card.subtitle, maxLines: 1, overflow: TextOverflow.ellipsis),
              onTap: () => nav.push(
                MaterialPageRoute<void>(
                  builder: (_) => CollectionPage(
                    load: () async => await engine.downloadedList(id) ?? CollectionDto(id: id, title: card.title),
                    album: card.target is AlbumTarget,
                  ),
                ),
              ),
            ),
      ],
    );
  }
}
