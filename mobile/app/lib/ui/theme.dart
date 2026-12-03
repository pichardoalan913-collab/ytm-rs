import 'package:material_ui/material_ui.dart';

/// Oscuro, Material 3, con el rojo de ytm-rs de acento.
ThemeData ytmTheme() => ThemeData(
      colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFFFF4E45), brightness: Brightness.dark),
      useMaterial3: true,
    );
