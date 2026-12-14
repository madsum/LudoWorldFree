import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/ads/ad_mob_consent_service.dart';
import 'core/audio/game_audio_service.dart';
import 'core/constants/app_constants.dart';
import 'core/network/admin_broadcast_service.dart';
import 'core/storage/secure_storage_service.dart';
import 'core/theme/app_theme.dart';
import 'core/utils/top_notice.dart';
import 'features/auth/presentation/controllers/auth_controller.dart';
import 'features/game/domain/models/game_state.dart';
import 'features/game/presentation/controllers/game_controller.dart';
import 'routes/app_router.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Load .env file for OAuth secrets
  try {
    await dotenv.load(fileName: '.env');
  } catch (_) {
    // If .env file is missing in production/test, dotenv will fallback gracefully
  }

  // Set system UI style for immersive dark theme game feel
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
      systemNavigationBarColor: Colors.black,
      systemNavigationBarIconBrightness: Brightness.light,
    ),
  );

  runApp(
    const ProviderScope(
      child: LudoWorldFreeApp(),
    ),
  );
}

class LudoWorldFreeApp extends ConsumerStatefulWidget {
  const LudoWorldFreeApp({super.key});

  @override
  ConsumerState<LudoWorldFreeApp> createState() => _LudoWorldFreeAppState();
}

class _LudoWorldFreeAppState extends ConsumerState<LudoWorldFreeApp>
    with WidgetsBindingObserver {
  late final AppLinks _appLinks;
  late final AdminBroadcastService _adminBroadcastService;
  ProviderSubscription<AuthState>? _authSubscription;
  StreamSubscription<Map<String, dynamic>>? _adminBroadcastSubscription;
  StreamSubscription<Uri>? _linkSubscription;
  Timer? _presenceHeartbeatTimer;
  Timer? _announcementSyncTimer;
  Timer? _announcementSoundTimer;
  String? _announcementSyncPlayerId;
  String? _presenceHeartbeatPlayerId;
  final Map<String, DateTime> _recentFriendLinks = <String, DateTime>{};
  final SecureStorageService _secureStorage = SecureStorageService();
  bool _receivedReferralLink = false;
  bool _pendingAnnouncementSound = false;
  static const MethodChannel _referralChannel =
      MethodChannel('nl.iprosoft.ludo/referral');

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _adminBroadcastService = ref.read(adminBroadcastServiceProvider);
    _adminBroadcastSubscription =
        _adminBroadcastService.events.listen(_handleAdminBroadcastEvent);
    _authSubscription = ref.listenManual<AuthState>(
      authControllerProvider,
      _handleAdminAuthChanged,
      fireImmediately: true,
    );
    _appLinks = AppLinks();
    _linkSubscription = _appLinks.uriLinkStream.listen(_handleAppLink);
    unawaited(_openInitialLink());
    unawaited(_captureInstallReferral());
  }

  void _handleAdminAuthChanged(AuthState? previous, AuthState next) {
    final playerId = next.user?.id;
    if (playerId == null) {
      _stopPresenceHeartbeat();
      _announcementSyncTimer?.cancel();
      _announcementSyncTimer = null;
      _announcementSyncPlayerId = null;
      unawaited(_adminBroadcastService.disconnect());
      return;
    }
    unawaited(_adminBroadcastService.connect(playerId));
    _startPresenceHeartbeat(playerId);
    _startAnnouncementSyncTimer(playerId);
  }

  void _startPresenceHeartbeat(String playerId) {
    if (_presenceHeartbeatPlayerId == playerId &&
        _presenceHeartbeatTimer?.isActive == true) {
      return;
    }
    _presenceHeartbeatTimer?.cancel();
    _presenceHeartbeatPlayerId = playerId;
    unawaited(_adminBroadcastService.sendPlayerPresenceHeartbeat(playerId));
    _presenceHeartbeatTimer = Timer.periodic(const Duration(seconds: 20), (_) {
      if (WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed ||
          ref.read(authControllerProvider).user?.id != playerId) {
        return;
      }
      unawaited(_adminBroadcastService.sendPlayerPresenceHeartbeat(playerId));
    });
  }

  void _stopPresenceHeartbeat() {
    _presenceHeartbeatTimer?.cancel();
    _presenceHeartbeatTimer = null;
    _presenceHeartbeatPlayerId = null;
  }

  void _startAnnouncementSyncTimer(String playerId) {
    if (_announcementSyncPlayerId == playerId &&
        _announcementSyncTimer?.isActive == true) {
      return;
    }
    _announcementSyncTimer?.cancel();
    _announcementSyncPlayerId = playerId;
    _announcementSyncTimer = Timer.periodic(const Duration(minutes: 2), (_) {
      if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed &&
          ref.read(authControllerProvider).user?.id == playerId) {
        unawaited(_adminBroadcastService.syncAnnouncements(playerId));
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      final playerId = ref.read(authControllerProvider).user?.id;
      if (playerId != null) {
        unawaited(_adminBroadcastService.connect(playerId));
        unawaited(_adminBroadcastService.syncAnnouncements(playerId));
        _startPresenceHeartbeat(playerId);
        _startAnnouncementSyncTimer(playerId);
      }
      if (_pendingAnnouncementSound) _scheduleAnnouncementSound();
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      _presenceHeartbeatTimer?.cancel();
      _presenceHeartbeatTimer = null;
      _announcementSyncTimer?.cancel();
      _announcementSyncTimer = null;
      _announcementSyncPlayerId = null;
      unawaited(_adminBroadcastService.disconnect());
    }
  }

  void _handleAdminBroadcastEvent(Map<String, dynamic> event) {
    if (!mounted) return;
    if (event['type'] == 'ADMIN_MAILBOX_UPDATED') return;
    if (event['type'] == 'ADMIN_ANNOUNCEMENTS_SYNCED') {
      final count = int.tryParse(event['newCount']?.toString() ?? '');
      if (count != null && count > 0) {
        _scheduleAnnouncementSound();
      }
      return;
    }
    if (event['type'] == 'FEEDBACK_REPLY') {
      ref.read(gameAudioServiceProvider).playEffect('audio/new-msg.mp3');
      final context = appNavigatorKey.currentContext;
      if (context != null) {
        TopNotice.show(
          context,
          'Admin reply: ${event['message'] ?? 'You have a reply to your feedback.'}',
        );
      }
      return;
    }
    if (event['type'] == 'ADMIN_ANNOUNCEMENT_AVAILABLE' ||
        event['type'] == 'ADMIN_BROADCAST') {
      final playerId = ref.read(authControllerProvider).user?.id;
      if (playerId != null) {
        unawaited(_adminBroadcastService.syncAnnouncements(playerId));
      }
    }
  }

  void _scheduleAnnouncementSound() {
    _pendingAnnouncementSound = true;
    if (WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      return;
    }
    _announcementSoundTimer?.cancel();
    _announcementSoundTimer = Timer(const Duration(milliseconds: 250), () {
      if (!mounted ||
          WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed ||
          !_pendingAnnouncementSound) {
        return;
      }
      _pendingAnnouncementSound = false;
      ref.read(gameAudioServiceProvider).playEffect('audio/new-msg.mp3');
    });
  }

  Future<void> _captureInstallReferral() async {
    try {
      final raw =
          await _referralChannel.invokeMethod<String>('getInstallReferrer');
      if (raw == null) return;
      final params = Uri.splitQueryString(raw);
      final code = params['referral_code'];
      if (!_receivedReferralLink &&
          code != null &&
          RegExp(r'^[A-Z0-9]{6,16}$').hasMatch(code)) {
        await _secureStorage.savePendingReferralCode(code);
      }
    } catch (_) {
      // Install referrer is available only on Android installs through Play.
    }
  }

  Future<void> _openInitialLink() async {
    try {
      final initialLink = await _appLinks.getInitialLink();
      if (initialLink != null) _handleAppLink(initialLink);
    } catch (_) {
      // Normal app startup has no initial deep link.
    }
  }

  void _handleAppLink(Uri uri) {
    if (uri.scheme != 'ludoworldfree') return;
    if (uri.host == 'referral') {
      final code = uri.queryParameters['code']?.toUpperCase();
      if (code == null || !RegExp(r'^[A-Z0-9]{6,16}$').hasMatch(code)) return;
      _receivedReferralLink = true;
      unawaited(_secureStorage.savePendingReferralCode(code));
      ref.read(appRouterProvider).go('/home?referralCode=$code');
      return;
    }
    if (uri.host != 'friend-room') return;
    final code = uri.queryParameters['code'] ??
        (uri.pathSegments.isNotEmpty ? uri.pathSegments.first : null);
    if (code == null || !RegExp(r'^\d{8}$').hasMatch(code)) return;
    final now = DateTime.now();
    final previous = _recentFriendLinks[code];
    if (previous != null &&
        now.difference(previous) < const Duration(seconds: 3)) {
      return;
    }
    _recentFriendLinks[code] = now;
    ref.read(appRouterProvider).go('/friend-room?code=$code');
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _stopPresenceHeartbeat();
    _announcementSyncTimer?.cancel();
    _announcementSoundTimer?.cancel();
    _authSubscription?.close();
    _adminBroadcastSubscription?.cancel();
    unawaited(_adminBroadcastService.disconnect());
    _linkSubscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Start the app-scoped SDK and consent flow before any screen can request ads.
    ref.watch(adMobConsentServiceProvider);
    final router = ref.watch(appRouterProvider);

    return MaterialApp.router(
      title: AppConstants.appName,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.darkTheme,
      darkTheme: AppTheme.darkTheme,
      themeMode: ThemeMode.dark,
      builder: (context, child) => Consumer(
        builder: (context, ref, _) {
          final gameState = ref.watch(gameControllerProvider);
          final isGameRoute =
              router.routeInformationProvider.value.uri.path == '/game';
          final canRoll = isGameRoute &&
              gameState.players.isNotEmpty &&
              gameState.isLocalPlayerTurn &&
              !gameState.isCurrentPlayerBot &&
              !gameState.currentPlayer.isEliminated &&
              gameState.turnPhase == GameTurnPhase.rollDice &&
              !gameState.turnTimerPaused &&
              !gameState.isGameOver;

          return Stack(
            fit: StackFit.expand,
            children: [
              child ?? const SizedBox.shrink(),
              ValueListenableBuilder<int>(
                valueListenable: gameOverlayRouteObserver.popupRouteCount,
                builder: (context, popupRouteCount, _) {
                  if (!canRoll || popupRouteCount == 0) {
                    return const SizedBox.shrink();
                  }
                  return Positioned(
                    top: MediaQuery.paddingOf(context).top + 12,
                    right: 12,
                    child: Material(
                      elevation: 8,
                      borderRadius: BorderRadius.circular(24),
                      child: FilledButton.icon(
                        onPressed: () => ref
                            .read(gameControllerProvider.notifier)
                            .rollDice(),
                        icon: const Icon(Icons.casino_rounded),
                        label: const Text('Roll now'),
                      ),
                    ),
                  );
                },
              ),
            ],
          );
        },
      ),
      routerConfig: router,
    );
  }
}
