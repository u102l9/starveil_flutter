import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:provider/provider.dart';
import 'app.dart';
import 'state/app_state.dart';
import 'features/watch_together/room_client.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();

  final ThemeState theme = ThemeState();
  await theme.load(WidgetsBinding.instance.platformDispatcher.platformBrightness);
  // 系统深浅变化由 QixingApp 的 WidgetsBindingObserver 同步，
  // 不覆盖 platformDispatcher 的回调，免得 framework 自己的 MediaQuery 收不到通知。

  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<AppState>(create: (_) => AppState()..init()),
        ChangeNotifierProvider<ThemeState>.value(value: theme),
        ChangeNotifierProvider<WatchSession>(create: (_) => WatchSession()),
      ],
      child: QixingApp(),
    ),
  );
}
