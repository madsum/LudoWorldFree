import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../features/auth/presentation/login_screen.dart';
import '../features/game/presentation/game_screen.dart';
import '../features/home/presentation/home_screen.dart';
import '../features/home/presentation/widgets/feature_tutorial_screen.dart';
import '../features/splash/presentation/splash_screen.dart';

final GlobalKey<NavigatorState> appNavigatorKey = GlobalKey<NavigatorState>();

class GameOverlayRouteObserver extends NavigatorObserver {
  final ValueNotifier<int> popupRouteCount = ValueNotifier<int>(0);
  final Set<Route<dynamic>> _popupRoutes = <Route<dynamic>>{};

  void _track(Route<dynamic>? route, {required bool add}) {
    if (route is! PopupRoute<dynamic>) return;
    final changed = add ? _popupRoutes.add(route) : _popupRoutes.remove(route);
    if (changed) popupRouteCount.value = _popupRoutes.length;
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _track(route, add: true);
    super.didPush(route, previousRoute);
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _track(route, add: false);
    super.didPop(route, previousRoute);
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _track(route, add: false);
    super.didRemove(route, previousRoute);
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    _track(oldRoute, add: false);
    _track(newRoute, add: true);
    super.didReplace(newRoute: newRoute, oldRoute: oldRoute);
  }
}

final gameOverlayRouteObserver = GameOverlayRouteObserver();

final appRouterProvider = Provider<GoRouter>((ref) {
  return GoRouter(
    navigatorKey: appNavigatorKey,
    observers: [gameOverlayRouteObserver],
    initialLocation: '/',
    routes: [
      GoRoute(
        path: '/',
        name: 'splash',
        builder: (context, state) => const SplashScreen(),
      ),
      GoRoute(
        path: '/login',
        name: 'login',
        builder: (context, state) => const LoginScreen(),
      ),
      GoRoute(
        path: '/home',
        name: 'home',
        builder: (context, state) => HomeScreen(
          initialReferralCode: state.uri.queryParameters['referralCode'],
        ),
      ),
      GoRoute(
        path: '/friend-room',
        name: 'friend-room',
        builder: (context, state) => HomeScreen(
          initialFriendRoomCode: state.uri.queryParameters['code'],
        ),
      ),
      GoRoute(
        path: '/tutorial',
        name: 'tutorial',
        builder: (context, state) => const FeatureTutorialScreen(),
      ),
      GoRoute(
        path: '/game',
        name: 'game',
        builder: (context, state) => const GameScreen(),
      ),
    ],
    errorBuilder: (context, state) => Scaffold(
      body: Center(
        child: Text('Route not found: ${state.uri}'),
      ),
    ),
  );
});
