import 'dart:io' show File;

import 'package:material_ui/material_ui.dart';

/// Una portada cuadrada (o redonda, para artistas). Sin imagen o si no carga, una nota.
/// Las de lo descargado vienen como `file://` y se leen del teléfono, sin red.
class ArtThumb extends StatelessWidget {
  const ArtThumb({super.key, this.url, required this.size, this.circle = false});

  final String? url;
  final double size;
  final bool circle;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final empty = SizedBox(
      width: size,
      height: size,
      child: ColoredBox(
        color: scheme.surfaceContainerHighest,
        child: Icon(Icons.music_note, size: size / 2, color: scheme.onSurfaceVariant),
      ),
    );
    final u = url;
    final Widget image;
    if (u == null) {
      image = empty;
    } else if (u.startsWith('file:')) {
      image = Image.file(
        File(Uri.parse(u).toFilePath()),
        width: size,
        height: size,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => empty,
      );
    } else {
      image = Image.network(u, width: size, height: size, fit: BoxFit.cover, errorBuilder: (_, _, _) => empty);
    }
    return circle
        ? ClipOval(child: image)
        : ClipRRect(borderRadius: BorderRadius.circular(size > 100 ? 8 : 4), child: image);
  }
}
