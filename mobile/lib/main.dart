import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/ads/ad_mob_consent_service.dart';
import 'core/constants/app_constants.dart';
import 'core/network/admin_broadcast_service.dart';
import 'core/storage/secure_storage_service.dart';
import 'core/theme/app_theme.dart';
import 'core/utils/top_notice.dart';
import 'features/auth/presentation/controllers/auth_controller.dart';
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
  final Map<String, DateTime> _recentFriendLinks = <String, DateTime>{};
  final List<Map<String, dynamic>> _pendingAdminEvents = [];
  final SecureStorageService _secureStorage = SecureStorageService();
  bool _receivedReferralLink = false;
  bool _adminAnnouncementDialogShowing = false;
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
    unawaited(_adminBroadcastService.fetchActiveAnnouncements());
    WidgetsBinding.instance.addPostFrameCallback((_) => _showNextAdminEvent());
    _appLinks = AppLinks();
    _linkSubscription = _appLinks.uriLinkStream.listen(_handleAppLink);
    unawaited(_openInitialLink());
    unawaited(_captureInstallReferral());
  }

  void _handleAdminAuthChanged(AuthState? previous, AuthState next) {
    final playerId = next.user?.id;
    if (playerId == null) {
      unawaited(_adminBroadcastService.disconnect());
      return;
    }
    unawaited(_adminBroadcastService.connect(playerId));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      final playerId = ref.read(authControllerProvider).user?.id;
      if (playerId == null) {
        unawaited(_adminBroadcastService.fetchActiveAnnouncements());
      } else {
        unawaited(_adminBroadcastService.connect(playerId));
      }
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      unawaited(_adminBroadcastService.disconnect());
    }
  }

  void _handleAdminBroadcastEvent(Map<String, dynamic> event) {
    if (!mounted) return;
    _pendingAdminEvents.add(event);
    _showNextAdminEvent();
  }

  void _showNextAdminEvent() {
    if (!mounted ||
        _pendingAdminEvents.isEmpty ||
        _adminAnnouncementDialogShowing) {
      return;
    }
    final context = appNavigatorKey.currentContext;
    if (context == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _showNextAdminEvent());
      return;
    }
    final event = _pendingAdminEvents.removeAt(0);
    if (event['type'] == 'FEEDBACK_REPLY') {
      TopNotice.show(
        context,
        'Admin reply: ${event['message'] ?? 'You have a reply to your feedback.'}',
      );
      _adminAnnouncementDialogShowing = true;
      Future<void>.delayed(const Duration(seconds: 4), () {
        if (!mounted) return;
        _adminAnnouncementDialogShowing = false;
        _showNextAdminEvent();
      });
      return;
    }
    if (event['type'] != 'ADMIN_BROADCAST' || event['announcement'] is! Map) {
      _showNextAdminEvent();
      return;
    }
    final announcement =
        Map<String, dynamic>.from(event['announcement'] as Map);
    final title = announcement['title']?.toString() ?? 'Announcement';
    final message = announcement['message']?.toString() ?? '';
    final announcementId = announcement['id']?.toString();
    if (announcementId != null) {
      unawaited(_adminBroadcastService.markAnnouncementShown(announcementId));
    }
    if (announcement['displayType'] == 'marquee') {
      TopNotice.show(
        context,
        '$title · $message',
        duration: const Duration(seconds: 8),
      );
      _adminAnnouncementDialogShowing = true;
      Future<void>.delayed(const Duration(seconds: 8), () {
        if (!mounted) return;
        _adminAnnouncementDialogShowing = false;
        _showNextAdminEvent();
      });
      return;
    }
    _adminAnnouncementDialogShowing = true;
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: const Color(0xFF10264D),
        title: Text(title, style: const TextStyle(color: Colors.white)),
        content: Text(message, style: const TextStyle(color: Colors.white70)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Got it'),
          ),
        ],
      ),
    ).whenComplete(() {
      _adminAnnouncementDialogShowing = false;
      _showNextAdminEvent();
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
      builder: (context, child) => child ?? const SizedBox.shrink(),
      routerConfig: router,
    );
  }
}
