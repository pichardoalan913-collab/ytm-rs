import 'package:material_ui/material_ui.dart';

import 'app_scope.dart';
import 'strings.dart';

/// El ⚙ de las pestañas, que abre Ajustes encima de todo.
class SettingsButton extends StatelessWidget {
  const SettingsButton({super.key});

  @override
  Widget build(BuildContext context) {
    return IconButton(
      icon: const Icon(Icons.settings),
      tooltip: S.ajustes,
      onPressed: () => Navigator.of(context, rootNavigator: true)
          .push(MaterialPageRoute<void>(builder: (_) => const SettingsPage())),
    );
  }
}

/// La cuenta (entrar y salir) y vaciar la caché de audio.
class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  Future<void> _clearCache(BuildContext context) async {
    final engine = AppScope.of(context).engine;
    final messenger = ScaffoldMessenger.of(context);
    String text;
    try {
      text = S.liberados(await engine.clearCache());
    } on Exception catch (e) {
      debugPrint('clear cache failed: $e');
      text = S.errorRed;
    }
    messenger.showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _signOut(BuildContext context) async {
    final session = AppScope.of(context).session;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await session.signOut();
    } on Exception catch (e) {
      debugPrint('sign out failed: $e');
      messenger.showSnackBar(const SnackBar(content: Text(S.errorRed)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = AppScope.of(context).session;
    final canSignIn = session.signInFlow != null;
    return Scaffold(
      appBar: AppBar(title: const Text(S.ajustes)),
      body: ListenableBuilder(
        listenable: session,
        builder: (context, _) {
          final account = session.account;
          return ListView(
            children: [
              if (account != null) ...[
                ListTile(
                  leading: const Icon(Icons.account_circle),
                  title: Text(account.name),
                  subtitle: const Text('YouTube Music'),
                ),
                ListTile(
                  leading: const Icon(Icons.logout),
                  title: const Text(S.cerrarSesion),
                  onTap: () => _signOut(context),
                ),
              ] else
                ListTile(
                  leading: const Icon(Icons.login),
                  title: const Text(S.iniciarSesion),
                  enabled: canSignIn,
                  onTap: canSignIn ? () => session.signIn(context) : null,
                ),
              const Divider(),
              ListTile(
                leading: const Icon(Icons.delete_sweep),
                title: const Text(S.vaciarCache),
                onTap: () => _clearCache(context),
              ),
            ],
          );
        },
      ),
    );
  }
}
