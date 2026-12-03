import 'package:material_ui/material_ui.dart';

import '../downloads_page.dart';
import '../strings.dart';

/// Carga algo del motor y lo muestra. Si falla, "Sin conexión" con "Reintentar" y "Ver
/// descargas", nunca el error técnico.
class Loader<T> extends StatefulWidget {
  const Loader({super.key, required this.load, required this.builder});

  final Future<T> Function() load;
  final Widget Function(BuildContext context, T value) builder;

  @override
  State<Loader<T>> createState() => _LoaderState<T>();
}

class _LoaderState<T> extends State<Loader<T>> {
  late Future<T> _future = _run();

  Future<T> _run() async {
    try {
      return await widget.load();
    } catch (e) {
      debugPrint('load failed: $e');
      rethrow;
    }
  }

  /// Con un bloque: setState no acepta una función que devuelva el Future.
  void _retry() {
    setState(() {
      _future = _run();
    });
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<T>(
      future: _future,
      builder: (context, snap) {
        if (snap.hasError) {
          return OfflineView(onRetry: _retry);
        }
        if (!snap.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        return widget.builder(context, snap.requireData);
      },
    );
  }
}

/// "Sin conexión", con "Reintentar" y "Ver descargas" (lo que sí suena sin red).
class OfflineView extends StatelessWidget {
  const OfflineView({super.key, required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text(S.errorRed),
          const SizedBox(height: 12),
          FilledButton(onPressed: onRetry, child: const Text(S.reintentar)),
          const SizedBox(height: 8),
          TextButton.icon(
            onPressed: () => openDownloads(context),
            icon: const Icon(Icons.download_done),
            label: const Text(S.verDescargas),
          ),
        ],
      ),
    );
  }
}
