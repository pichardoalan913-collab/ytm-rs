import 'package:material_ui/material_ui.dart';

/// Una portada cuadrada (o redonda, para artistas). Sin imagen o si no carga, una nota.
class Thumb extends StatelessWidget {
  const Thumb({super.key, this.url, required this.size, this.circle = false});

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
    final image = u == null
        ? empty
        : Image.network(u, width: size, height: size, fit: BoxFit.cover, errorBuilder: (_, _, _) => empty);
    return circle
        ? ClipOval(child: image)
        : ClipRRect(borderRadius: BorderRadius.circular(size > 100 ? 8 : 4), child: image);
  }
}
