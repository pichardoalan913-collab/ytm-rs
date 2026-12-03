import 'package:material_ui/material_ui.dart';

import '../engine/dto.dart';
import 'app_scope.dart';
import 'collection_page.dart';
import 'downloads_page.dart';
import 'settings_page.dart';
import 'strings.dart';
import 'widgets/card_tile.dart';
import 'widgets/loader.dart';
import 'widgets/track_tile.dart';

/// Descargas (siempre, también sin sesión ni red) y luego "Me gusta", playlists, álbumes
/// y artistas de la cuenta. Sin sesión, pide entrar.
class LibraryPage extends StatelessWidget {
  const LibraryPage({super.key});

  @override
  Widget build(BuildContext context) {
    final session = AppScope.of(context).session;
    return Scaffold(
      appBar: AppBar(
        title: const Text(S.biblioteca),
        actions: const [SettingsButton()],
      ),
      body: Column(
        children: [
          ListTile(
            leading: const Icon(Icons.download_done),
            title: const Text(S.descargas),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => openDownloads(context),
          ),
          const Divider(height: 1),
          Expanded(
            child: ListenableBuilder(
              listenable: session,
              builder: (context, _) {
                if (!session.ready) {
                  return const Center(child: CircularProgressIndicator());
                }
                final account = session.account;
                if (account == null) {
                  return const _SignedOut();
                }
                // Otra cuenta, otra biblioteca.
                return _Library(key: ValueKey(account.name));
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _SignedOut extends StatelessWidget {
  const _SignedOut();

  @override
  Widget build(BuildContext context) {
    final session = AppScope.of(context).session;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(S.iniciaSesionBiblioteca, textAlign: TextAlign.center),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: session.signInFlow == null ? null : () => session.signIn(context),
              icon: const Icon(Icons.login),
              label: const Text(S.iniciarSesion),
            ),
          ],
        ),
      ),
    );
  }
}

class _Library extends StatelessWidget {
  const _Library({super.key});

  @override
  Widget build(BuildContext context) {
    final engine = AppScope.of(context).engine;
    return Loader<LibraryDto>(
      load: engine.library,
      builder: (context, lib) => ListView(
        children: [
          ListTile(
            leading: const Icon(Icons.favorite),
            title: const Text(S.meGusta),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => CollectionPage(
                  load: () async => CollectionDto(id: 'LM', title: S.meGusta, tracks: await engine.likedSongs()),
                ),
              ),
            ),
          ),
          if (lib.playlists.isNotEmpty) ...[
            const SectionTitle(S.playlists),
            for (final c in lib.playlists) CardListTile(c),
          ],
          if (lib.albums.isNotEmpty) ...[
            const SectionTitle(S.albumes),
            for (final c in lib.albums) CardListTile(c),
          ],
          if (lib.artists.isNotEmpty) ...[
            const SectionTitle(S.artistas),
            for (final c in lib.artists) CardListTile(c),
          ],
        ],
      ),
    );
  }
}
