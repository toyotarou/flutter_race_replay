import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../screens/flat_course_screen.dart';
import '../screens/model_viewer_screen.dart';
import '../screens/race_3d_screen.dart';

final GlobalKey<NavigatorState> rootNavigatorKey = GlobalKey<NavigatorState>();

final GoRouter appRouter = GoRouter(
  navigatorKey: rootNavigatorKey,
  initialLocation: '/',
  routes: <RouteBase>[
    GoRoute(
      path: '/',
      builder: (BuildContext context, GoRouterState state) => const FlatCourseScreen(),
      routes: <RouteBase>[
        GoRoute(path: 'model', builder: (BuildContext context, GoRouterState state) => const ModelViewerScreen()),
        GoRoute(path: 'race3d', builder: (BuildContext context, GoRouterState state) => const Race3dScreen()),
      ],
    ),
  ],
);
