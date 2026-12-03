import 'package:material_ui/material_ui.dart';

import '../strings.dart';

/// Carga algo del motor y lo muestra. Si falla, "Sin conexión" con "Reintentar", nunca
/// el error técnico.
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

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<T>(
      future: _future,
      builder: (context, snap) {
        if (snap.hasError) {
          return Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(S.errorRed),
                const SizedBox(height: 12),
                FilledButton(
                  onPressed: () => setState(() => _future = _run()),
                  child: const Text(S.reintentar),
                ),
              ],
            ),
          );
        }
        if (!snap.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        return widget.builder(context, snap.requireData);
      },
    );
  }
}
