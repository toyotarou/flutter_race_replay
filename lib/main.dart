import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'router/app_router.dart';
import 'utility/functions.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // 基本は縦向き。レースの画面（3D・平面）だけ、開いている間は横向きにする（useLandscapeOrientation）
  await SystemChrome.setPreferredOrientations(portraitOrientations);

  runApp(const ProviderScope(child: MyApp()));
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: 'レース展開',
      // 黒ベースの配色
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: Colors.green,
          brightness: Brightness.dark,
        ).copyWith(surface: Colors.black),
        scaffoldBackgroundColor: Colors.black,
      ),
      routerConfig: appRouter,
    );
  }
}
