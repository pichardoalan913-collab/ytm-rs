import 'package:material_ui/material_ui.dart';

import 'engine/music_engine.dart';
import 'player/player_service.dart';
import 'ui/search_page.dart';
import 'ui/strings.dart';

/// La app con su motor y su reproductor (los de verdad, o falsos en las pruebas).
Widget appWith(MusicEngine engine, PlayerService player) => MaterialApp(
      title: S.appName,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.red, brightness: Brightness.dark),
        useMaterial3: true,
      ),
      home: SearchPage(engine: engine, player: player),
    );
