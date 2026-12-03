import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../models/race_search.dart';
import '../screens/flat_course_screen.dart';
import '../screens/home_screen.dart';
import '../screens/model_viewer_screen.dart';
import '../screens/race_3d_screen.dart';

final GlobalKey<NavigatorState> rootNavigatorKey = GlobalKey<NavigatorState>();

final GoRouter appRouter = GoRouter(
  navigatorKey: rootNavigatorKey,
  initialLocation: '/',
  routes: <RouteBase>[
    GoRoute(
      path: '/',
      // ホーム（レースから探す・馬から探す）
      builder: (BuildContext context, GoRouterState state) => const HomeScreen(),
      routes: <RouteBase>[
        // レースから探す
        GoRoute(path: 'raceSearch', builder: (BuildContext context, GoRouterState state) => const RaceSearchScreen()),
        // 馬から探す
        GoRoute(path: 'horseSearch', builder: (BuildContext context, GoRouterState state) => const HorseSearchScreen()),
        // 選んだ馬の出走レース。extra に馬名（String）
        GoRoute(
          path: 'horseRaces',
          builder: (BuildContext context, GoRouterState state) =>
              HorseRaceScreen(horseName: state.extra is String ? state.extra! as String : ''),
        ),
        // 平面のレース再生。extra に ReplayRequest があれば API のレース、なければお試しの桃山S（assets の JSON）
        GoRoute(
          path: 'raceFlat',
          builder: (BuildContext context, GoRouterState state) =>
              FlatCourseScreen(request: state.extra is ReplayRequest ? state.extra! as ReplayRequest : null),
        ),
        // 馬の3Dモデルの確認用（ボタンからは開かない。開発中に URL で開く）
        GoRoute(path: 'model', builder: (BuildContext context, GoRouterState state) => const ModelViewerScreen()),
        // 3Dのレース再生。extra の扱いは平面と同じ
        GoRoute(
          path: 'race3d',
          builder: (BuildContext context, GoRouterState state) =>
              Race3dScreen(request: state.extra is ReplayRequest ? state.extra! as ReplayRequest : null),
        ),
      ],
    ),
  ],
);
