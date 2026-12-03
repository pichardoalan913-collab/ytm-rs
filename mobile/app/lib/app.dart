import 'package:material_ui/material_ui.dart';

import 'downloads/download_manager.dart';
import 'engine/music_engine.dart';
import 'player/player_service.dart';
import 'ui/app_scope.dart';
import 'ui/home_shell.dart';
import 'ui/strings.dart';
import 'ui/theme.dart';

/// La app con su motor y su reproductor (los de verdad, o falsos en las pruebas). Sin
/// `session` ni `downloads`, los arma (las descargas sin guardar su cola).
Widget appWith(MusicEngine engine, PlayerService player, {AppSession? session, DownloadManager? downloads}) => AppScope(
      engine: engine,
      player: player,
      session: session ?? (AppSession(engine)..refresh()),
      downloads: downloads ?? (DownloadManager(engine, null)..init()),
      child: MaterialApp(
        title: S.appName,
        theme: ytmTheme(),
        debugShowCheckedModeBanner: false,
        home: const HomeShell(),
      ),
    );
