import 'package:material_ui/material_ui.dart';

import 'engine/music_engine.dart';
import 'ui/search_page.dart';
import 'ui/strings.dart';

/// La app con su motor (el de Rust, o uno falso en las pruebas).
Widget appWith(MusicEngine engine) => MaterialApp(
      title: S.appName,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.red, brightness: Brightness.dark),
        useMaterial3: true,
      ),
      home: SearchPage(engine: engine),
    );
