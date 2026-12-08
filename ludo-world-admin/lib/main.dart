import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'admin_api.dart';

const ink = Color(0xFF080F1F);
const panel = Color(0xFF10192B);
const panel2 = Color(0xFF0D1729);
const line = Color(0xFF25334A);
const muted = Color(0xFF8997AE);
const cyan = Color(0xFF51D8E6);
const green = Color(0xFF57D3A6);
const amber = Color(0xFFF9C84E);
const purple = Color(0xFFB995FF);

const categories = [
  'Maintenance Break',
  'New Feature',
  'Special Event',
  'Urgent Alert',
];
const categoryIcons = {
  'Maintenance Break': '🔧',
  'New Feature': '✨',
  'Special Event': '🎉',
  'Urgent Alert': '🚨',
};

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations([
    DeviceOrientation.portraitUp,
    DeviceOrientation.portraitDown,
  ]);
  runApp(const LudoWorldAdminApp());
}

class LudoWorldAdminApp extends StatelessWidget {
  const LudoWorldAdminApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'ludo-world-admin',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          useMaterial3: true,
          brightness: Brightness.dark,
          scaffoldBackgroundColor: ink,
          colorScheme: const ColorScheme.dark(
            primary: cyan,
            secondary: green,
            surface: panel,
            error: Color(0xFFFF7777),
          ),
          appBarTheme: const AppBarTheme(
            backgroundColor: ink,
            foregroundColor: Colors.white,
            centerTitle: false,
            elevation: 0,
            titleTextStyle: TextStyle(
              color: Colors.white,
              fontSize: 18,
              fontWeight: FontWeight.w700,
            ),
          ),
          inputDecorationTheme: InputDecorationTheme(
            filled: true,
            fillColor: panel2,
            hintStyle: const TextStyle(color: muted),
            labelStyle: const TextStyle(color: muted),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 14,
              vertical: 14,
            ),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(13),
              borderSide: const BorderSide(color: line),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(13),
              borderSide: const BorderSide(color: line),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(13),
              borderSide: const BorderSide(color: cyan),
            ),
          ),
          cardTheme: CardThemeData(
            color: panel,
            margin: EdgeInsets.zero,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
              side: const BorderSide(color: line),
            ),
          ),
          navigationBarTheme: NavigationBarThemeData(
            backgroundColor: const Color(0xFF0B1425),
            indicatorColor: cyan.withValues(alpha: .14),
            labelTextStyle: WidgetStateProperty.resolveWith(
              (states) => TextStyle(
                fontSize: 10,
                fontWeight: states.contains(WidgetState.selected)
                    ? FontWeight.w700
                    : FontWeight.w500,
                color: states.contains(WidgetState.selected) ? cyan : muted,
              ),
            ),
          ),
        ),
        home: const AdminRoot(),
      );
}

class AdminRoot extends StatefulWidget {
  const AdminRoot({super.key});

  @override
  State<AdminRoot> createState() => _AdminRootState();
}

class _AdminRootState extends State<AdminRoot> with WidgetsBindingObserver {
  final _api = AdminApi();
  final _vault = const FlutterSecureStorage();
  Timer? _timer;
  bool _checkingSession = true;
  bool _busy = false;
  String? _token;
  String _username = '';
  String _error = '';
  int _tab = 0;
  Map<String, dynamic> _stats = {};
  List<Map<String, dynamic>> _players = [];
  List<Map<String, dynamic>> _announcements = [];
  List<Map<String, dynamic>> _feedback = [];
  Map<String, dynamic> _cloud = {};
  DateTime? _lastUpdated;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _restoreSession();
  }

  Future<void> _restoreSession() async {
    final saved = await _vault.read(key: 'admin_jwt');
    final user = await _vault.read(key: 'admin_username');
    if (!mounted) return;
    if (saved != null && saved.isNotEmpty) {
      _token = saved;
      _username = user ?? 'Admin';
      _api.setToken(saved);
    }
    setState(() => _checkingSession = false);
    if (_token != null) {
      await _loadAll(showSpinner: true);
      _startRefresh();
    }
  }

  void _startRefresh() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 12), (_) {
      if (_token != null && mounted) _loadAll();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _token != null) _loadAll();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _login(String username, String password) async {
    setState(() {
      _busy = true;
      _error = '';
    });
    try {
      final result = await _api.login(username.trim(), password);
      final token = result['token']?.toString();
      if (token == null || token.isEmpty) throw Exception('Sign in failed.');
      _token = token;
      _username = result['username']?.toString() ?? username.trim();
      _api.setToken(token);
      await _vault.write(key: 'admin_jwt', value: token);
      await _vault.write(key: 'admin_username', value: _username);
      if (!mounted) return;
      setState(() => _busy = false);
      await _loadAll(showSpinner: true);
      _startRefresh();
    } catch (error) {
      if (!mounted) return;
      _token = null;
      _api.setToken(null);
      setState(() {
        _busy = false;
        _error = AdminApi.errorMessage(error);
      });
    }
  }

  Future<void> _logout() async {
    _timer?.cancel();
    await _vault.delete(key: 'admin_jwt');
    await _vault.delete(key: 'admin_username');
    _api.setToken(null);
    if (!mounted) return;
    setState(() {
      _token = null;
      _username = '';
      _stats = {};
      _players = [];
      _announcements = [];
      _feedback = [];
      _cloud = {};
      _tab = 0;
    });
  }

  Future<void> _loadAll({bool showSpinner = false}) async {
    if (_token == null) return;
    if (showSpinner && mounted) setState(() => _busy = true);
    final outcomes = await Future.wait([
      _attempt(_api.stats()),
      _attempt(_api.players()),
      _attempt(_api.announcements()),
      _attempt(_api.feedback()),
      _attempt(_api.cloudOverview()),
    ]);
    if (!mounted) return;
    (Object?, Object?)? failure;
    for (final outcome in outcomes) {
      if (outcome.$2 != null) {
        failure = outcome;
        break;
      }
    }
    if (failure != null && AdminApi.isUnauthorized(failure.$2)) {
      await _logout();
      setState(() => _error = 'Your session expired. Please sign in again.');
      return;
    }
    setState(() {
      if (outcomes[0].$1 != null) {
        _stats = outcomes[0].$1 as Map<String, dynamic>;
      }
      if (outcomes[1].$1 != null) {
        _players = outcomes[1].$1 as List<Map<String, dynamic>>;
      }
      if (outcomes[2].$1 != null) {
        _announcements = outcomes[2].$1 as List<Map<String, dynamic>>;
      }
      if (outcomes[3].$1 != null) {
        _feedback = outcomes[3].$1 as List<Map<String, dynamic>>;
      }
      if (outcomes[4].$1 != null) {
        _cloud = outcomes[4].$1 as Map<String, dynamic>;
      }
      _lastUpdated = DateTime.now();
      _busy = false;
      _error = failure == null ? '' : AdminApi.errorMessage(failure.$2!);
    });
  }

  Future<(Object?, Object?)> _attempt(Future<Object?> future) async {
    try {
      return (await future, null);
    } catch (error) {
      return (null, error);
    }
  }

  Future<void> _publish(Map<String, dynamic> body) async {
    await _api.publish(body);
    await _loadAll();
    if (mounted) _toast('Announcement published to player mailboxes.');
  }

  Future<void> _feedbackUpdate(String id, Map<String, dynamic> fields) async {
    final row = await _api.updateFeedback(id, fields);
    if (!mounted) return;
    setState(() {
      _feedback =
          _feedback.map((item) => item['id'] == id ? row : item).toList();
    });
  }

  Future<void> _deleteFeedback(String id) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete feedback?'),
        content: const Text(
          'This permanently removes the ticket and its conversation.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton.tonal(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await _api.deleteFeedback(id);
      if (!mounted) return;
      Navigator.of(context).maybePop();
      await _loadAll();
      _toast('Feedback deleted.');
    } catch (error) {
      _toast(AdminApi.errorMessage(error));
    }
  }

  void _toast(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  @override
  Widget build(BuildContext context) {
    if (_checkingSession) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (_token == null) {
      return LoginScreen(busy: _busy, error: _error, onSubmit: _login);
    }
    final unread = _feedback.where((row) => row['status'] == 'unread').length;
    final labels = ['Overview', 'Players', 'Broadcasts', 'Feedback', 'Cloud'];
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 18,
        title: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Image.asset(
                'ludo-world-admin.png',
                width: 34,
                height: 34,
                fit: BoxFit.cover,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'LUDO WORLD',
                    style: TextStyle(fontSize: 13, letterSpacing: 1.1),
                  ),
                  Text(
                    labels[_tab],
                    style: const TextStyle(
                      color: muted,
                      fontSize: 11,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: 'Refresh now',
              onPressed: () => _loadAll(showSpinner: true),
              icon: const Icon(Icons.refresh_rounded, color: cyan),
            ),
            PopupMenuButton<String>(
              tooltip: 'Account menu',
              onSelected: (value) {
                if (value == 'logout') _logout();
                if (value == 'settings') _showSettings();
              },
              itemBuilder: (context) => [
                PopupMenuItem(
                  value: 'settings',
                  child: Text('API settings · $_username'),
                ),
                const PopupMenuItem(value: 'logout', child: Text('Sign out')),
              ],
              child: CircleAvatar(
                radius: 16,
                backgroundColor: const Color(0xFF5C7790),
                child: Text(
                  _username.isEmpty ? 'A' : _username[0].toUpperCase(),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
          ],
        ),
      ),
      body: Column(
        children: [
          if (_error.isNotEmpty)
            MaterialBanner(
              backgroundColor: const Color(0xFF35241E),
              content: Text(_error, style: const TextStyle(fontSize: 12)),
              leading: const Icon(Icons.cloud_off_outlined, color: amber),
              actions: [
                TextButton(
                  onPressed: () => _loadAll(showSpinner: true),
                  child: const Text('Retry'),
                ),
              ],
            ),
          Expanded(
            child: IndexedStack(
              index: _tab,
              children: [
                OverviewScreen(
                  username: _username,
                  stats: _stats,
                  announcements: _announcements,
                  feedback: _feedback,
                  lastUpdated: _lastUpdated,
                  onOpenTab: (index) => setState(() => _tab = index),
                ),
                PlayersScreen(
                  players: _players,
                  onlineCount: _stats['onlinePlayers'] ?? _players.length,
                ),
                BroadcastsScreen(
                  rows: _announcements,
                  onPublish: _publish,
                  api: _api,
                  onChanged: _loadAll,
                  toast: _toast,
                ),
                FeedbackScreen(
                  rows: _feedback,
                  api: _api,
                  onUpdate: _feedbackUpdate,
                  onDelete: _deleteFeedback,
                ),
                CloudScreen(data: _cloud),
              ],
            ),
          ),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (index) => setState(() => _tab = index),
        destinations: [
          const NavigationDestination(
            icon: Icon(Icons.space_dashboard_outlined),
            selectedIcon: Icon(Icons.space_dashboard),
            label: 'Home',
          ),
          NavigationDestination(
            icon: _BadgeIcon(
              icon: Icons.people_outline,
              count: _players.length,
            ),
            selectedIcon: _BadgeIcon(
              icon: Icons.people,
              count: _players.length,
            ),
            label: 'Players',
          ),
          const NavigationDestination(
            icon: Icon(Icons.campaign_outlined),
            selectedIcon: Icon(Icons.campaign),
            label: 'Broadcasts',
          ),
          NavigationDestination(
            icon: _BadgeIcon(
              icon: Icons.mark_email_unread_outlined,
              count: unread,
            ),
            selectedIcon: _BadgeIcon(
              icon: Icons.mark_email_unread,
              count: unread,
            ),
            label: 'Feedback',
          ),
          const NavigationDestination(
            icon: Icon(Icons.cloud_outlined),
            selectedIcon: Icon(Icons.cloud),
            label: 'Cloud',
          ),
        ],
      ),
    );
  }

  void _showSettings() {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      backgroundColor: panel,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 6, 20, 26),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Connection settings',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              const Text(
                'Admin API',
                style: TextStyle(color: muted, fontSize: 12),
              ),
              const SizedBox(height: 4),
              const SelectableText(
                defaultApiBaseUrl,
                style: TextStyle(fontSize: 12),
              ),
              const SizedBox(height: 10),
              const Text(
                'Override at build time with --dart-define=API_BASE_URL=https://your-host/api/v1',
                style: TextStyle(color: muted, fontSize: 11),
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: () {
                  Navigator.pop(context);
                  _showIntegrationGuide();
                },
                icon: const Icon(Icons.integration_instructions_outlined),
                label: const Text('Client integration guide'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showIntegrationGuide() {
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Client integration'),
        content: const SingleChildScrollView(
          child: Text(
            'The game client uses the same backend origin for HTTPS and WSS.\n\n'
            '• Connect to /ws and identify the player with their playerId and the game client key.\n\n'
            '• Handle ADMIN_ANNOUNCEMENT_AVAILABLE by syncing the mailbox with GET /api/v1/announcements/mailbox/sync?playerId=…&cursor=….\n\n'
            '• Send the x-game-client-key header on game-client API calls. Keep the key in the game build configuration, never in player-visible settings.\n\n'
            '• Sync announcements and feedback replies at startup, on resume, and after reconnecting.',
            style: TextStyle(fontSize: 13, height: 1.45),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }
}

class _BadgeIcon extends StatelessWidget {
  const _BadgeIcon({required this.icon, required this.count});
  final IconData icon;
  final int count;
  @override
  Widget build(BuildContext context) => Stack(
        clipBehavior: Clip.none,
        children: [
          Icon(icon),
          if (count > 0)
            Positioned(
              right: -7,
              top: -5,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                decoration: BoxDecoration(
                  color: const Color(0xFFD66D65),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  count > 99 ? '99+' : '$count',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 8,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ),
        ],
      );
}

class LoginScreen extends StatefulWidget {
  const LoginScreen({
    super.key,
    required this.busy,
    required this.error,
    required this.onSubmit,
  });
  final bool busy;
  final String error;
  final Future<void> Function(String username, String password) onSubmit;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _form = GlobalKey<FormState>();
  final _user = TextEditingController();
  final _password = TextEditingController();
  bool _obscure = true;
  @override
  void dispose() {
    _user.dispose();
    _password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: DecoratedBox(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFF0C2232), ink, Color(0xFF11182A)],
            ),
          ),
          child: SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(22),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 430),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Center(
                        child: Column(
                          children: [
                            Container(
                              width: 104,
                              height: 104,
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: .06),
                                borderRadius: BorderRadius.circular(28),
                                border: Border.all(color: line),
                              ),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(20),
                                child: Image.asset(
                                  'ludo-world-admin.png',
                                  fit: BoxFit.cover,
                                ),
                              ),
                            ),
                            const SizedBox(height: 18),
                            const Text(
                              'LUDO WORLD',
                              style: TextStyle(
                                fontSize: 18,
                                letterSpacing: 2,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 4),
                            const Text(
                              'ADMIN COMMAND CENTER',
                              style: TextStyle(
                                color: muted,
                                fontSize: 10,
                                letterSpacing: 2,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 40),
                      const Row(
                        children: [
                          Icon(Icons.verified_user_outlined,
                              color: cyan, size: 16),
                          SizedBox(width: 7),
                          Text(
                            'SECURE ADMIN ACCESS',
                            style: TextStyle(
                              color: cyan,
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 1.2,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 11),
                      const Text(
                        'Welcome back',
                        style: TextStyle(
                            fontSize: 29, fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 7),
                      const Text(
                        'Sign in to manage your game and community.',
                        style: TextStyle(color: muted),
                      ),
                      const SizedBox(height: 24),
                      Form(
                        key: _form,
                        child: Column(
                          children: [
                            TextFormField(
                              controller: _user,
                              textInputAction: TextInputAction.next,
                              autofillHints: const [AutofillHints.username],
                              decoration: const InputDecoration(
                                labelText: 'Username',
                                prefixIcon: Icon(Icons.person_outline),
                              ),
                              validator: (value) =>
                                  value == null || value.trim().isEmpty
                                      ? 'Enter your username.'
                                      : null,
                            ),
                            const SizedBox(height: 14),
                            TextFormField(
                              controller: _password,
                              obscureText: _obscure,
                              autofillHints: const [AutofillHints.password],
                              onFieldSubmitted: (_) => _submit(),
                              decoration: InputDecoration(
                                labelText: 'Password',
                                prefixIcon: const Icon(Icons.lock_outline),
                                suffixIcon: IconButton(
                                  onPressed: () =>
                                      setState(() => _obscure = !_obscure),
                                  icon: Icon(
                                    _obscure
                                        ? Icons.visibility_outlined
                                        : Icons.visibility_off_outlined,
                                  ),
                                ),
                              ),
                              validator: (value) =>
                                  value == null || value.isEmpty
                                      ? 'Enter your password.'
                                      : null,
                            ),
                            if (widget.error.isNotEmpty) ...[
                              const SizedBox(height: 12),
                              Container(
                                width: double.infinity,
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: const Color(0xFF3A211F),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Text(
                                  widget.error,
                                  style: const TextStyle(
                                    color: Color(0xFFFFAAA1),
                                    fontSize: 12,
                                  ),
                                ),
                              ),
                            ],
                            const SizedBox(height: 20),
                            SizedBox(
                              width: double.infinity,
                              height: 52,
                              child: FilledButton(
                                onPressed: widget.busy ? null : _submit,
                                child: widget.busy
                                    ? const SizedBox(
                                        width: 20,
                                        height: 20,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                        ),
                                      )
                                    : const Row(
                                        mainAxisAlignment:
                                            MainAxisAlignment.center,
                                        children: [
                                          Text('Sign in'),
                                          SizedBox(width: 8),
                                          Icon(
                                            Icons.arrow_forward_rounded,
                                            size: 18,
                                          ),
                                        ],
                                      ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 18),
                      const Center(
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.circle, size: 7, color: green),
                            SizedBox(width: 7),
                            Text(
                              'Protected with JWT authentication',
                              style: TextStyle(color: muted, fontSize: 11),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );

  void _submit() {
    if (_form.currentState?.validate() ?? false) {
      widget.onSubmit(_user.text, _password.text);
    }
  }
}

class OverviewScreen extends StatelessWidget {
  const OverviewScreen({
    super.key,
    required this.username,
    required this.stats,
    required this.announcements,
    required this.feedback,
    required this.lastUpdated,
    required this.onOpenTab,
  });
  final String username;
  final Map<String, dynamic> stats;
  final List<Map<String, dynamic>> announcements;
  final List<Map<String, dynamic>> feedback;
  final DateTime? lastUpdated;
  final ValueChanged<int> onOpenTab;

  @override
  Widget build(BuildContext context) {
    final online = _number(stats['onlinePlayers']);
    final unreadRows =
        feedback.where((row) => row['status'] == 'unread').toList();
    final active = announcements.where(_isActive).length;
    return RefreshIndicator(
      onRefresh: () async {
        await (context.findAncestorStateOfType<_AdminRootState>()?._loadAll() ??
            Future<void>.value());
      },
      color: cyan,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 30),
        children: [
          Text(
            DateFormatLite.today(),
            style: const TextStyle(
              color: cyan,
              fontSize: 10,
              letterSpacing: 1.3,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            'Good day, ${username.isEmpty ? 'Admin' : username}',
            style: const TextStyle(fontSize: 25, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 5),
          const Text(
            'Here’s what’s happening across your game.',
            style: TextStyle(color: muted, fontSize: 13),
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              Expanded(
                child: _MetricCard(
                  label: 'ONLINE PLAYERS',
                  value: '$online',
                  caption: 'Live right now',
                  icon: Icons.people_alt_outlined,
                  color: cyan,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _MetricCard(
                  label: 'ACTIVE BROADCASTS',
                  value: '$active',
                  caption: '${announcements.length} published',
                  icon: Icons.campaign_outlined,
                  color: amber,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _MetricCard(
                  label: 'UNREAD FEEDBACK',
                  value: '${unreadRows.length}',
                  caption: 'Needs attention',
                  icon: Icons.mark_email_unread_outlined,
                  color: purple,
                ),
              ),
              const SizedBox(width: 10),
              const Expanded(
                child: _MetricCard(
                  label: 'CLIENT CHANNEL',
                  value: 'LIVE',
                  caption: 'HTTP + WSS delivery',
                  icon: Icons.bolt_rounded,
                  color: green,
                ),
              ),
            ],
          ),
          const SizedBox(height: 22),
          _SectionHeader(
            title: 'Live player presence',
            action: 'View players',
            onAction: () => onOpenTab(1),
          ),
          const SizedBox(height: 10),
          _Panel(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Container(
                  width: 46,
                  height: 46,
                  decoration: BoxDecoration(
                    color: cyan.withValues(alpha: .11),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: const Icon(Icons.sensors_rounded, color: cyan),
                ),
                const SizedBox(width: 13),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '$online connected',
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 16,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        'Across all backend instances · refreshed ${lastUpdated == null ? 'just now' : DateFormatLite.time(lastUpdated!)}',
                        style: const TextStyle(color: muted, fontSize: 10),
                      ),
                    ],
                  ),
                ),
                const Icon(Icons.circle, size: 8, color: green),
              ],
            ),
          ),
          const SizedBox(height: 22),
          _SectionHeader(
            title: 'Recent broadcasts',
            action: 'View all',
            onAction: () => onOpenTab(2),
          ),
          const SizedBox(height: 10),
          if (announcements.isEmpty)
            const _EmptyCard(
              icon: Icons.campaign_outlined,
              text: 'Your announcements will appear here.',
            )
          else
            ...announcements.take(3).map(
                  (row) => Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: _BroadcastRow(row: row),
                  ),
                ),
          const SizedBox(height: 14),
          _SectionHeader(
            title: 'Feedback inbox',
            action: 'Open inbox',
            onAction: () => onOpenTab(3),
          ),
          const SizedBox(height: 10),
          if (unreadRows.isEmpty)
            const _EmptyCard(
              icon: Icons.check_circle_outline,
              text: 'You’re all caught up.',
            )
          else
            ...unreadRows.take(3).map(
                  (row) => Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: _FeedbackPeek(row: row),
                  ),
                ),
        ],
      ),
    );
  }
}

class _MetricCard extends StatelessWidget {
  const _MetricCard({
    required this.label,
    required this.value,
    required this.caption,
    required this.icon,
    required this.color,
  });
  final String label, value, caption;
  final IconData icon;
  final Color color;
  @override
  Widget build(BuildContext context) => _Panel(
        padding: const EdgeInsets.all(13),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    label,
                    style: const TextStyle(
                      color: muted,
                      fontSize: 8,
                      letterSpacing: .7,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Icon(icon, size: 17, color: color),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              value,
              style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 3),
            Text(caption, style: TextStyle(color: color, fontSize: 10)),
          ],
        ),
      );
}

class PlayersScreen extends StatefulWidget {
  const PlayersScreen({
    super.key,
    required this.players,
    required this.onlineCount,
  });
  final List<Map<String, dynamic>> players;
  final dynamic onlineCount;
  @override
  State<PlayersScreen> createState() => _PlayersScreenState();
}

class _PlayersScreenState extends State<PlayersScreen> {
  final _search = TextEditingController();
  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final q = _search.text.trim().toLowerCase();
    final rows = widget.players
        .where(
          (row) =>
              q.isEmpty ||
              '${row['displayName']} ${row['playerId']} ${row['country']}'
                  .toLowerCase()
                  .contains(q),
        )
        .toList();
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 15, 18, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const _Eyebrow('LIVE GAME PRESENCE'),
              const SizedBox(height: 5),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Online players  ${widget.onlineCount}',
                      style: const TextStyle(
                        fontSize: 23,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  const Icon(Icons.circle, size: 8, color: green),
                ],
              ),
              const SizedBox(height: 4),
              const Text(
                'Distinct players connected across all instances.',
                style: TextStyle(color: muted, fontSize: 12),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _search,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search),
                  hintText: 'Search name, ID, or country',
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: RefreshIndicator(
            color: cyan,
            onRefresh: () async {
              await (context
                      .findAncestorStateOfType<_AdminRootState>()
                      ?._loadAll() ??
                  Future<void>.value());
            },
            child: rows.isEmpty
                ? ListView(
                    children: [
                      SizedBox(
                        height: 180,
                        child: _EmptyCard(
                          icon: Icons.people_outline,
                          text: q.isEmpty
                              ? 'No active player connections.'
                              : 'No players match your search.',
                        ),
                      ),
                    ],
                  )
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(18, 2, 18, 22),
                    itemCount: rows.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (context, index) =>
                        _PlayerCard(player: rows[index]),
                  ),
          ),
        ),
      ],
    );
  }
}

class _PlayerCard extends StatelessWidget {
  const _PlayerCard({required this.player});
  final Map<String, dynamic> player;
  @override
  Widget build(BuildContext context) => InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => showModalBottomSheet<void>(
          context: context,
          isScrollControlled: true,
          showDragHandle: true,
          backgroundColor: panel,
          builder: (_) => _PlayerDetails(player: player),
        ),
        child: _Panel(
          padding: const EdgeInsets.all(13),
          child: Row(
            children: [
              _PlayerAvatar(player: player, size: 46),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            _str(player['displayName'],
                                fallback: 'Unknown player'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        const Icon(Icons.circle, size: 7, color: green),
                        const SizedBox(width: 4),
                        const Text(
                          'Online',
                          style: TextStyle(color: green, fontSize: 10),
                        ),
                      ],
                    ),
                    const SizedBox(height: 5),
                    Text(
                      'ID ${player['playerId'] ?? '—'}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: muted, fontSize: 10),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${player['countryFlag'] ?? ''} ${player['country'] ?? 'Location not set'} · Active ${DateFormatLite.short(player['lastSeenAt'])}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: muted, fontSize: 10),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 4),
              const Icon(Icons.chevron_right, color: muted),
            ],
          ),
        ),
      );
}

class _PlayerDetails extends StatelessWidget {
  const _PlayerDetails({required this.player});
  final Map<String, dynamic> player;
  @override
  Widget build(BuildContext context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 25),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  _PlayerAvatar(player: player, size: 56),
                  const SizedBox(width: 13),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _str(player['displayName'],
                              fallback: 'Unknown player'),
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 4),
                        const Text(
                          '● Online now',
                          style: TextStyle(color: green, fontSize: 11),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 17),
              _DetailField(label: 'PLAYER ID', value: _str(player['playerId'])),
              GridView.count(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                crossAxisCount: 2,
                childAspectRatio: 2.8,
                children: [
                  _DetailField(
                    label: 'COUNTRY',
                    value:
                        '${player['countryFlag'] ?? ''} ${player['country'] ?? 'Not set'}',
                  ),
                  _DetailField(
                    label: 'SIGN IN',
                    value:
                        _str(player['authProvider'], fallback: 'Not available'),
                  ),
                  _DetailField(
                    label: 'ACTIVE CONNECTIONS',
                    value: _str(player['connectionCount'], fallback: '1'),
                  ),
                  _DetailField(
                    label: 'PREFERRED MODE',
                    value:
                        _str(player['preferredGameType'], fallback: 'Not set'),
                  ),
                  _DetailField(
                    label: 'MOST PLAYED MODE',
                    value:
                        _str(player['mostPlayedGameType'], fallback: 'Not set'),
                  ),
                  _DetailField(
                    label: 'CONNECTED SINCE',
                    value: DateFormatLite.short(player['connectedAt']),
                  ),
                  _DetailField(
                    label: 'LAST HEARTBEAT',
                    value: DateFormatLite.short(player['lastSeenAt']),
                  ),
                  _DetailField(
                    label: 'ACCOUNT CREATED',
                    value: DateFormatLite.short(player['accountCreatedAt']),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
}

class _PlayerAvatar extends StatelessWidget {
  const _PlayerAvatar({required this.player, required this.size});
  final Map<String, dynamic> player;
  final double size;
  @override
  Widget build(BuildContext context) {
    final url = player['avatarUrl']?.toString() ?? '';
    final name = _str(player['displayName'], fallback: 'P');
    return CircleAvatar(
      radius: size / 2,
      backgroundColor: const Color(0xFF22334A),
      backgroundImage: url.startsWith('http') ? NetworkImage(url) : null,
      child: url.startsWith('http')
          ? null
          : Text(
              name.substring(0, 1).toUpperCase(),
              style: const TextStyle(color: cyan, fontWeight: FontWeight.bold),
            ),
    );
  }
}

class BroadcastsScreen extends StatefulWidget {
  const BroadcastsScreen({
    super.key,
    required this.rows,
    required this.onPublish,
    required this.api,
    required this.onChanged,
    required this.toast,
  });
  final List<Map<String, dynamic>> rows;
  final Future<void> Function(Map<String, dynamic>) onPublish;
  final AdminApi api;
  final Future<void> Function() onChanged;
  final ValueChanged<String> toast;
  @override
  State<BroadcastsScreen> createState() => _BroadcastsScreenState();
}

class _BroadcastsScreenState extends State<BroadcastsScreen> {
  String _scope = 'Active';
  bool _sending = false;
  @override
  Widget build(BuildContext context) {
    final activeCount = widget.rows.where(_isActive).length;
    final shown = widget.rows
        .where(
          (row) =>
              _scope == 'All' ||
              (_scope == 'Active' ? _isActive(row) : !_isActive(row)),
        )
        .toList();
    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 15, 18, 25),
      children: [
        const _Eyebrow('PLAYER COMMUNICATION'),
        const SizedBox(height: 5),
        const Text(
          'Announcements',
          style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 5),
        const Text(
          'Publish a message to player mailboxes.',
          style: TextStyle(color: muted, fontSize: 12),
        ),
        const SizedBox(height: 15),
        _Panel(
          padding: const EdgeInsets.all(15),
          child: Row(
            children: [
              const Icon(Icons.mark_email_read_outlined, color: cyan),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  '$activeCount active · players sync at launch and resume',
                  style: const TextStyle(fontSize: 12),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                decoration: BoxDecoration(
                  color: green.withValues(alpha: .1),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: const Text(
                  'MAILBOX',
                  style: TextStyle(
                    color: green,
                    fontSize: 9,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        SizedBox(
          height: 50,
          child: FilledButton.icon(
            onPressed: _sending ? null : _compose,
            icon: const Icon(Icons.add),
            label: const Text('Compose announcement'),
          ),
        ),
        const SizedBox(height: 22),
        _SectionHeader(
          title: 'Announcement history',
          action: '${widget.rows.length} total',
        ),
        const SizedBox(height: 9),
        _ScopeTabs(
          value: _scope,
          options: const ['Active', 'Expired', 'All'],
          onChanged: (value) => setState(() => _scope = value),
        ),
        const SizedBox(height: 10),
        if (shown.isEmpty)
          const _EmptyCard(
            icon: Icons.campaign_outlined,
            text: 'No announcements in this view.',
          )
        else
          ...shown.map(
            (row) => Padding(
              padding: const EdgeInsets.only(bottom: 9),
              child: _AnnouncementCard(
                row: row,
                api: widget.api,
                onChanged: widget.onChanged,
                toast: widget.toast,
              ),
            ),
          ),
      ],
    );
  }

  Future<void> _compose() async {
    final form = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: panel,
      builder: (context) => const _ComposeAnnouncementSheet(),
    );
    if (form == null) return;
    setState(() => _sending = true);
    try {
      await widget.onPublish(form);
      if (mounted) setState(() => _scope = 'Active');
    } catch (error) {
      widget.toast(AdminApi.errorMessage(error));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }
}

class _ComposeAnnouncementSheet extends StatefulWidget {
  const _ComposeAnnouncementSheet();
  @override
  State<_ComposeAnnouncementSheet> createState() =>
      _ComposeAnnouncementSheetState();
}

class _ComposeAnnouncementSheetState extends State<_ComposeAnnouncementSheet> {
  final _formKey = GlobalKey<FormState>();
  final _title = TextEditingController(text: '🛠️ Server Maintenance');
  final _message = TextEditingController(
    text:
        'Ludo servers will undergo maintenance in 15 minutes. Please finish your current match!',
  );
  String _category = categories.first;
  int _ttl = 604800;
  @override
  void initState() {
    super.initState();
    _title.addListener(_refreshPreview);
    _message.addListener(_refreshPreview);
  }

  void _refreshPreview() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _title.removeListener(_refreshPreview);
    _message.removeListener(_refreshPreview);
    _title.dispose();
    _message.dispose();
    super.dispose();
  }

  void _template(String category) {
    setState(() {
      _category = category;
      if (category == 'Maintenance Break') {
        _title.text = '🛠️ Server Maintenance';
        _message.text =
            'Ludo servers will undergo maintenance in 15 minutes. Please finish your current match!';
      } else if (category == 'New Feature') {
        _title.text = '✨ New Ludo Board Unlocked!';
        _message.text =
            'Check out the new Royal Palace board now available in the lobby!';
      }
    });
  }

  @override
  Widget build(BuildContext context) => SafeArea(
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            20,
            5,
            20,
            MediaQuery.viewInsetsOf(context).bottom + 20,
          ),
          child: Form(
            key: _formKey,
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'Compose announcement',
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 5),
                  const Text(
                    'The message is saved to player mailboxes.',
                    style: TextStyle(color: muted, fontSize: 12),
                  ),
                  const SizedBox(height: 16),
                  DropdownButtonFormField<String>(
                    initialValue: _category,
                    decoration: const InputDecoration(labelText: 'Category'),
                    items: categories
                        .map(
                          (item) => DropdownMenuItem(
                            value: item,
                            child: Text('${categoryIcons[item]}  $item'),
                          ),
                        )
                        .toList(),
                    onChanged: (value) {
                      if (value != null) _template(value);
                    },
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Quick templates',
                    style: TextStyle(
                      color: muted,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 7),
                  Wrap(
                    spacing: 8,
                    children: [
                      ActionChip(
                        avatar: const Text('🛠️'),
                        label: const Text('Maintenance'),
                        onPressed: () => _template('Maintenance Break'),
                      ),
                      ActionChip(
                        avatar: const Text('✨'),
                        label: const Text('New feature'),
                        onPressed: () => _template('New Feature'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _title,
                    maxLength: 50,
                    decoration: const InputDecoration(
                      labelText: 'Announcement title',
                      counterStyle: TextStyle(color: muted),
                    ),
                    validator: (value) => value == null || value.trim().isEmpty
                        ? 'Add a title.'
                        : null,
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: _message,
                    maxLength: 200,
                    maxLines: 3,
                    minLines: 2,
                    decoration: const InputDecoration(
                      labelText: 'Message',
                      alignLabelWithHint: true,
                      counterStyle: TextStyle(color: muted),
                    ),
                    validator: (value) => value == null || value.trim().isEmpty
                        ? 'Add a message.'
                        : null,
                  ),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<int>(
                    initialValue: _ttl,
                    decoration:
                        const InputDecoration(labelText: 'Available for'),
                    items: const [
                      DropdownMenuItem(value: 3600, child: Text('1 hour')),
                      DropdownMenuItem(value: 86400, child: Text('24 hours')),
                      DropdownMenuItem(value: 604800, child: Text('7 days')),
                    ],
                    onChanged: (value) {
                      if (value != null) setState(() => _ttl = value);
                    },
                  ),
                  const SizedBox(height: 12),
                  _Panel(
                    padding: const EdgeInsets.all(12),
                    child: Row(
                      children: [
                        const Icon(Icons.preview_outlined,
                            color: cyan, size: 18),
                        const SizedBox(width: 9),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _title.text.isEmpty
                                    ? 'Mailbox preview'
                                    : _title.text,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 12,
                                ),
                              ),
                              Text(
                                _message.text,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style:
                                    const TextStyle(color: muted, fontSize: 10),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  SizedBox(
                    width: double.infinity,
                    height: 49,
                    child: FilledButton.icon(
                      onPressed: () {
                        if (_formKey.currentState?.validate() ?? false) {
                          Navigator.pop(context, {
                            'category': _category,
                            'title': _title.text.trim(),
                            'message': _message.text.trim(),
                            'ttlSeconds': _ttl,
                          });
                        }
                      },
                      icon: const Icon(Icons.send_rounded),
                      label: const Text('Publish announcement'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
}

class _AnnouncementCard extends StatelessWidget {
  const _AnnouncementCard({
    required this.row,
    required this.api,
    required this.onChanged,
    required this.toast,
  });
  final Map<String, dynamic> row;
  final AdminApi api;
  final Future<void> Function() onChanged;
  final ValueChanged<String> toast;
  @override
  Widget build(BuildContext context) {
    final active = _isActive(row);
    final category = _str(row['category'], fallback: 'Announcement');
    return _Panel(
      padding: const EdgeInsets.all(13),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: cyan.withValues(alpha: .1),
                  borderRadius: BorderRadius.circular(12),
                ),
                alignment: Alignment.center,
                child: Text(categoryIcons[category] ?? '📣'),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _str(row['title']),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      category,
                      style: const TextStyle(color: muted, fontSize: 10),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: (active ? green : muted).withValues(alpha: .12),
                  borderRadius: BorderRadius.circular(15),
                ),
                child: Text(
                  active ? 'ACTIVE' : 'ENDED',
                  style: TextStyle(
                    color: active ? green : muted,
                    fontSize: 8,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            _str(row['message']),
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Color(0xFFC5D0DF),
              fontSize: 12,
              height: 1.45,
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 10,
            runSpacing: 3,
            children: [
              _MiniInfo(
                icon: Icons.schedule,
                text: 'Expires ${DateFormatLite.short(row['expiresAt'])}',
              ),
              _MiniInfo(
                icon: Icons.people_outline,
                text: '${row['receivedCount'] ?? 0} online at send',
              ),
            ],
          ),
          const SizedBox(height: 7),
          Row(
            children: [
              Text(
                'ID ${_str(row['id']).length > 8 ? _str(row['id']).substring(0, 8) : _str(row['id'])}…',
                style: const TextStyle(color: muted, fontSize: 9),
              ),
              const Spacer(),
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: 'Details',
                onPressed: () => _details(context),
                icon: const Icon(Icons.info_outline, size: 19, color: muted),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: 'Publish a fresh 24-hour copy',
                onPressed: () => _resend(context),
                icon: const Icon(Icons.replay_rounded, size: 19, color: cyan),
              ),
              if (active)
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: 'Deactivate',
                  onPressed: () => _deactivate(context),
                  icon: const Icon(
                    Icons.pause_circle_outline,
                    size: 19,
                    color: amber,
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _details(BuildContext context) async {
    try {
      final detail = await api.announcement(_str(row['id']));
      if (!context.mounted) return;
      showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        backgroundColor: panel,
        builder: (context) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Announcement details',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
                ),
                const SizedBox(height: 14),
                Text(
                  _str(detail['title']),
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  _str(detail['message'], fallback: '—'),
                  style: const TextStyle(color: muted),
                ),
                const SizedBox(height: 14),
                _DetailField(label: 'ID', value: _str(detail['id'])),
                _DetailField(
                  label: 'PUBLISHED',
                  value: DateFormatLite.short(detail['createdAt']),
                ),
                _DetailField(
                  label: 'EXPIRES',
                  value: DateFormatLite.short(detail['expiresAt']),
                ),
                _DetailField(
                  label: 'STATUS',
                  value: _isActive(detail) ? 'Active' : 'Expired',
                ),
              ],
            ),
          ),
        ),
      );
    } catch (error) {
      toast(AdminApi.errorMessage(error));
    }
  }

  Future<void> _resend(BuildContext context) async {
    try {
      await api.resend(_str(row['id']));
      await onChanged();
      toast('A fresh 24-hour announcement was published.');
    } catch (error) {
      toast(AdminApi.errorMessage(error));
    }
  }

  Future<void> _deactivate(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Deactivate announcement?'),
        content: const Text('Players will no longer see this message.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep active'),
          ),
          FilledButton.tonal(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Deactivate'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await api.deactivate(_str(row['id']));
      await onChanged();
      toast('Announcement deactivated.');
    } catch (error) {
      toast(AdminApi.errorMessage(error));
    }
  }
}

class FeedbackScreen extends StatefulWidget {
  const FeedbackScreen({
    super.key,
    required this.rows,
    required this.api,
    required this.onUpdate,
    required this.onDelete,
  });
  final List<Map<String, dynamic>> rows;
  final AdminApi api;
  final Future<void> Function(String id, Map<String, dynamic> fields) onUpdate;
  final Future<void> Function(String id) onDelete;
  @override
  State<FeedbackScreen> createState() => _FeedbackScreenState();
}

class _FeedbackScreenState extends State<FeedbackScreen> {
  String _filter = 'All';
  final _search = TextEditingController();
  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final unread = widget.rows.where((row) => row['status'] == 'unread').length;
    final query = _search.text.trim().toLowerCase();
    final rows = widget.rows.where((row) {
      final filter = _filter == 'All' ||
          (_filter == 'Unread'
              ? row['status'] == 'unread'
              : _filter == 'Resolved'
                  ? row['status'] == 'resolved'
                  : row['category'] == _filter);
      final match = query.isEmpty ||
          '${row['playerName']} ${row['playerId']} ${row['message']}'
              .toLowerCase()
              .contains(query);
      return filter && match;
    }).toList();
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 15, 18, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const _Eyebrow('PLAYER VOICE'),
              const SizedBox(height: 5),
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Feedback inbox',
                      style: TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  Text(
                    '${widget.rows.length} tickets',
                    style: const TextStyle(color: muted, fontSize: 11),
                  ),
                ],
              ),
              const SizedBox(height: 5),
              Text(
                '$unread unread · replies are delivered to the game',
                style: const TextStyle(color: muted, fontSize: 12),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _search,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search),
                  hintText: 'Search player or message',
                ),
              ),
              const SizedBox(height: 10),
              SizedBox(
                height: 37,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  children: [
                    'All',
                    'Unread',
                    'Bug Report',
                    'Feature Request',
                    'Payment/Coins',
                    'General',
                    'Resolved',
                  ]
                      .map(
                        (value) => Padding(
                          padding: const EdgeInsets.only(right: 7),
                          child: ChoiceChip(
                            label: Text(value),
                            selected: _filter == value,
                            onSelected: (_) => setState(() => _filter = value),
                          ),
                        ),
                      )
                      .toList(),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: RefreshIndicator(
            color: cyan,
            onRefresh: () async {
              await (context
                      .findAncestorStateOfType<_AdminRootState>()
                      ?._loadAll() ??
                  Future<void>.value());
            },
            child: rows.isEmpty
                ? ListView(
                    children: [
                      const SizedBox(height: 120),
                      const _EmptyCard(
                        icon: Icons.forum_outlined,
                        text: 'No feedback matches this filter.',
                      ),
                    ],
                  )
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(18, 2, 18, 24),
                    itemCount: rows.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (context, index) => _FeedbackCard(
                      row: rows[index],
                      onOpen: () => _open(rows[index]),
                    ),
                  ),
          ),
        ),
      ],
    );
  }

  Future<void> _open(Map<String, dynamic> row) async {
    var current = row;
    if (row['status'] == 'unread') {
      try {
        await widget.onUpdate(_str(row['id']), {'status': 'read'});
        current = {...row, 'status': 'read'};
      } catch (_) {}
    }
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => FeedbackDetailScreen(
          item: current,
          api: widget.api,
          onUpdate: widget.onUpdate,
          onDelete: widget.onDelete,
        ),
      ),
    );
  }
}

class _FeedbackCard extends StatelessWidget {
  const _FeedbackCard({required this.row, required this.onOpen});
  final Map<String, dynamic> row;
  final VoidCallback onOpen;
  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onOpen,
        borderRadius: BorderRadius.circular(16),
        child: _Panel(
          padding: const EdgeInsets.all(13),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  CircleAvatar(
                    radius: 17,
                    backgroundColor: const Color(0xFF22334A),
                    child: Text(
                      _initial(row['playerName']),
                      style: const TextStyle(
                        color: cyan,
                        fontWeight: FontWeight.bold,
                        fontSize: 12,
                      ),
                    ),
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _str(row['playerName'], fallback: 'Player'),
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 13,
                          ),
                        ),
                        Text(
                          'ID ${_str(row['playerId'])}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: muted, fontSize: 9),
                        ),
                      ],
                    ),
                  ),
                  Text(
                    DateFormatLite.short(row['createdAt']),
                    style: const TextStyle(color: muted, fontSize: 9),
                  ),
                  if (row['status'] == 'unread') ...[
                    const SizedBox(width: 7),
                    const Icon(Icons.circle, size: 8, color: cyan),
                  ],
                ],
              ),
              const SizedBox(height: 10),
              Text(
                _str(row['message']),
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12, height: 1.4),
              ),
              const SizedBox(height: 9),
              Row(
                children: [
                  _Tag(
                    _str(row['category'], fallback: 'General'),
                    color: _feedbackColor(_str(row['category'])),
                  ),
                  const SizedBox(width: 6),
                  _Tag(_str(row['platform'], fallback: 'Platform'),
                      color: muted),
                  const SizedBox(width: 6),
                  _Tag('v${_str(row['appVersion'], fallback: '—')}',
                      color: muted),
                  const Spacer(),
                  if (row['status'] == 'resolved')
                    const Icon(Icons.check_circle, color: green, size: 15),
                ],
              ),
            ],
          ),
        ),
      );
}

class FeedbackDetailScreen extends StatefulWidget {
  const FeedbackDetailScreen({
    super.key,
    required this.item,
    required this.api,
    required this.onUpdate,
    required this.onDelete,
  });
  final Map<String, dynamic> item;
  final AdminApi api;
  final Future<void> Function(String id, Map<String, dynamic> fields) onUpdate;
  final Future<void> Function(String id) onDelete;
  @override
  State<FeedbackDetailScreen> createState() => _FeedbackDetailScreenState();
}

class _FeedbackDetailScreenState extends State<FeedbackDetailScreen> {
  final _reply = TextEditingController();
  final _note = TextEditingController();
  Timer? _poll;
  List<Map<String, dynamic>> _messages = [];
  bool _loading = true;
  bool _saving = false;
  String _error = '';
  String _status = 'read';
  String get _id => _str(widget.item['id']);

  @override
  void initState() {
    super.initState();
    _note.text = _str(widget.item['adminNote']);
    _status = _str(widget.item['status'], fallback: 'read');
    _loadMessages();
    _poll = Timer.periodic(const Duration(seconds: 5), (_) => _loadMessages());
  }

  @override
  void dispose() {
    _poll?.cancel();
    _reply.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _loadMessages() async {
    try {
      final messages = await widget.api.feedbackMessages(_id);
      if (!mounted) return;
      setState(() {
        _messages = messages;
        _loading = false;
        _error = '';
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = AdminApi.errorMessage(error);
      });
    }
  }

  Future<void> _sendReply() async {
    if (_reply.text.trim().isEmpty) return;
    setState(() => _saving = true);
    try {
      await widget.onUpdate(_id, {'reply': _reply.text.trim()});
      _reply.clear();
      await _loadMessages();
      if (mounted) setState(() => _status = 'read');
    } catch (error) {
      _snack(AdminApi.errorMessage(error));
    }
    if (mounted) setState(() => _saving = false);
  }

  Future<void> _saveNote() async {
    setState(() => _saving = true);
    try {
      await widget.onUpdate(_id, {'adminNote': _note.text});
      _snack('Internal note saved.');
    } catch (error) {
      _snack(AdminApi.errorMessage(error));
    }
    if (mounted) setState(() => _saving = false);
  }

  Future<void> _setResolved() async {
    final status = _status == 'resolved' ? 'read' : 'resolved';
    try {
      await widget.onUpdate(_id, {'status': status});
      if (mounted) setState(() => _status = status);
    } catch (error) {
      _snack(AdminApi.errorMessage(error));
    }
  }

  void _snack(String text) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          leading: IconButton(
            onPressed: () => Navigator.pop(context),
            icon: const Icon(Icons.arrow_back),
          ),
          title: const Text('Message details'),
          actions: [
            IconButton(
              tooltip: 'Delete ticket',
              onPressed: () => widget.onDelete(_id),
              icon: const Icon(Icons.delete_outline, color: Color(0xFFFF8980)),
            ),
            const SizedBox(width: 5),
          ],
        ),
        body: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(18, 4, 18, 16),
                children: [
                  _Panel(
                    padding: const EdgeInsets.all(15),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            CircleAvatar(
                              radius: 21,
                              backgroundColor: const Color(0xFF22334A),
                              child: Text(
                                _initial(widget.item['playerName']),
                                style: const TextStyle(
                                  color: cyan,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    _str(
                                      widget.item['playerName'],
                                      fallback: 'Player',
                                    ),
                                    style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  Text(
                                    'Player ID · ${widget.item['playerId'] ?? '—'}',
                                    style: const TextStyle(
                                      color: muted,
                                      fontSize: 10,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            _Tag(
                              _str(widget.item['platform'],
                                  fallback: 'Platform'),
                              color: muted,
                            ),
                          ],
                        ),
                        const SizedBox(height: 15),
                        Wrap(
                          spacing: 7,
                          runSpacing: 7,
                          children: [
                            _Tag(
                              _str(widget.item['category'],
                                  fallback: 'General'),
                              color:
                                  _feedbackColor(_str(widget.item['category'])),
                            ),
                            _Tag(
                              'v${_str(widget.item['appVersion'], fallback: '—')}',
                              color: muted,
                            ),
                            _Tag(
                              _status.toUpperCase(),
                              color: _status == 'resolved' ? green : amber,
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'Received ${DateFormatLite.short(widget.item['createdAt'])}',
                          style: const TextStyle(color: muted, fontSize: 10),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 15),
                  const _SectionHeader(title: 'Conversation history'),
                  const SizedBox(height: 8),
                  if (_loading)
                    const Center(
                      child: Padding(
                        padding: EdgeInsets.all(18),
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    )
                  else if (_messages.isEmpty)
                    const _EmptyCard(
                      icon: Icons.forum_outlined,
                      text: 'No messages in this conversation yet.',
                    )
                  else
                    ..._messages.map(
                      (message) => _ThreadBubble(
                        message: message,
                        playerName: _str(
                          widget.item['playerName'],
                          fallback: 'Player',
                        ),
                      ),
                    ),
                  if (_error.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        _error,
                        style: const TextStyle(color: amber, fontSize: 11),
                      ),
                    ),
                  const SizedBox(height: 14),
                  const _SectionHeader(
                    title: 'Internal note',
                    subtitle: 'Only visible to your team',
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _note,
                    maxLength: 2000,
                    maxLines: 3,
                    decoration: const InputDecoration(
                      hintText: 'Add context for your team…',
                      alignLabelWithHint: true,
                      counterStyle: TextStyle(color: muted),
                    ),
                  ),
                  const SizedBox(height: 7),
                  OutlinedButton.icon(
                    onPressed: _saving ? null : _saveNote,
                    icon: const Icon(Icons.save_outlined),
                    label: const Text('Save internal note'),
                  ),
                ],
              ),
            ),
            SafeArea(
              top: false,
              child: Container(
                padding: const EdgeInsets.fromLTRB(16, 11, 16, 10),
                decoration: const BoxDecoration(
                  color: Color(0xFF0B1425),
                  border: Border(top: BorderSide(color: line)),
                ),
                child: Column(
                  children: [
                    Row(
                      children: [
                        const Expanded(
                          child: Text(
                            'Reply to player',
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 12,
                            ),
                          ),
                        ),
                        TextButton.icon(
                          onPressed: _setResolved,
                          icon: Icon(
                            _status == 'resolved'
                                ? Icons.undo
                                : Icons.check_circle_outline,
                            size: 16,
                          ),
                          label: Text(
                              _status == 'resolved' ? 'Reopen' : 'Resolve'),
                        ),
                      ],
                    ),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _reply,
                            maxLength: 500,
                            minLines: 1,
                            maxLines: 4,
                            decoration: const InputDecoration(
                              hintText: 'Write a personal reply…',
                              counterText: '',
                              contentPadding: EdgeInsets.symmetric(
                                horizontal: 13,
                                vertical: 12,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        SizedBox(
                          height: 48,
                          width: 48,
                          child: FilledButton(
                            onPressed: _saving ? null : _sendReply,
                            style: FilledButton.styleFrom(
                                padding: EdgeInsets.zero),
                            child: _saving
                                ? const SizedBox(
                                    width: 17,
                                    height: 17,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Icon(Icons.send_rounded, size: 19),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      );
}

class _ThreadBubble extends StatelessWidget {
  const _ThreadBubble({required this.message, required this.playerName});
  final Map<String, dynamic> message;
  final String playerName;
  @override
  Widget build(BuildContext context) {
    final admin = message['sender'] == 'ADMIN';
    return Align(
      alignment: admin ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * .82,
        ),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: admin ? const Color(0xFF102421) : panel,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: admin ? const Color(0xFF2B5B59) : line),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    admin ? 'Ludo Support' : playerName,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 10,
                    ),
                  ),
                ),
                Text(
                  DateFormatLite.short(message['createdAt']),
                  style: const TextStyle(color: muted, fontSize: 9),
                ),
              ],
            ),
            const SizedBox(height: 5),
            Text(
              _str(message['message']),
              style: const TextStyle(fontSize: 12, height: 1.4),
            ),
          ],
        ),
      ),
    );
  }
}

class _FeedbackPeek extends StatelessWidget {
  const _FeedbackPeek({required this.row});
  final Map<String, dynamic> row;
  @override
  Widget build(BuildContext context) => _Panel(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            CircleAvatar(
              radius: 16,
              backgroundColor: const Color(0xFF22334A),
              child: Text(
                _initial(row['playerName']),
                style: const TextStyle(color: cyan, fontSize: 11),
              ),
            ),
            const SizedBox(width: 9),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _str(row['playerName'], fallback: 'Player'),
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 12,
                    ),
                  ),
                  Text(
                    _str(row['message']),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: muted, fontSize: 10),
                  ),
                ],
              ),
            ),
            const Icon(Icons.circle, color: cyan, size: 7),
          ],
        ),
      );
}

class _BroadcastRow extends StatelessWidget {
  const _BroadcastRow({required this.row});
  final Map<String, dynamic> row;
  @override
  Widget build(BuildContext context) => _Panel(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: amber.withValues(alpha: .1),
                borderRadius: BorderRadius.circular(11),
              ),
              child: Text(categoryIcons[_str(row['category'])] ?? '📣'),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _str(row['title']),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 12,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    '${row['category'] ?? 'Announcement'} · ${DateFormatLite.short(row['createdAt'])}',
                    style: const TextStyle(color: muted, fontSize: 9),
                  ),
                ],
              ),
            ),
            _Tag(
              _isActive(row) ? 'ACTIVE' : 'ENDED',
              color: _isActive(row) ? green : muted,
            ),
          ],
        ),
      );
}

class _Panel extends StatelessWidget {
  const _Panel({required this.child, this.padding = const EdgeInsets.all(14)});
  final Widget child;
  final EdgeInsetsGeometry padding;
  @override
  Widget build(BuildContext context) => Container(
        padding: padding,
        decoration: BoxDecoration(
          color: panel,
          borderRadius: BorderRadius.circular(17),
          border: Border.all(color: line),
        ),
        child: child,
      );
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({
    required this.title,
    this.action,
    this.onAction,
    this.subtitle,
  });
  final String title;
  final String? action, subtitle;
  final VoidCallback? onAction;
  @override
  Widget build(BuildContext context) => Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                      fontSize: 15, fontWeight: FontWeight.w700),
                ),
                if (subtitle != null)
                  Text(
                    subtitle!,
                    style: const TextStyle(color: muted, fontSize: 10),
                  ),
              ],
            ),
          ),
          if (action != null)
            TextButton(
              onPressed: onAction,
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 5),
              ),
              child: Row(
                children: [
                  Text(action!, style: const TextStyle(fontSize: 11)),
                  if (onAction != null)
                    const Icon(Icons.arrow_forward_ios_rounded, size: 11),
                ],
              ),
            ),
        ],
      );
}

class _Eyebrow extends StatelessWidget {
  const _Eyebrow(this.label);
  final String label;
  @override
  Widget build(BuildContext context) => Row(
        children: [
          Text(
            label,
            style: const TextStyle(
              color: cyan,
              fontSize: 9,
              letterSpacing: 1.25,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(child: Container(height: 1, color: line)),
        ],
      );
}

class _EmptyCard extends StatelessWidget {
  const _EmptyCard({required this.icon, required this.text});
  final IconData icon;
  final String text;
  @override
  Widget build(BuildContext context) => _Panel(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 23),
        child: Column(
          children: [
            Icon(icon, color: muted, size: 25),
            const SizedBox(height: 8),
            Text(
              text,
              textAlign: TextAlign.center,
              style: const TextStyle(color: muted, fontSize: 11),
            ),
          ],
        ),
      );
}

class _DetailField extends StatelessWidget {
  const _DetailField({required this.label, required this.value});
  final String label, value;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 10, right: 7),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: const TextStyle(
                color: muted,
                fontSize: 8,
                letterSpacing: .8,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 3),
            SelectableText(
              value.isEmpty ? 'Not available' : value,
              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
            ),
          ],
        ),
      );
}

class _MiniInfo extends StatelessWidget {
  const _MiniInfo({required this.icon, required this.text});
  final IconData icon;
  final String text;
  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: muted),
          const SizedBox(width: 4),
          Text(text, style: const TextStyle(color: muted, fontSize: 9)),
        ],
      );
}

class _Tag extends StatelessWidget {
  const _Tag(this.label, {required this.color});
  final String label;
  final Color color;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: color.withValues(alpha: .1),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Text(
          label,
          style:
              TextStyle(color: color, fontSize: 9, fontWeight: FontWeight.w600),
        ),
      );
}

class _ScopeTabs extends StatelessWidget {
  const _ScopeTabs({
    required this.value,
    required this.options,
    required this.onChanged,
  });
  final String value;
  final List<String> options;
  final ValueChanged<String> onChanged;
  @override
  Widget build(BuildContext context) => Row(
        children: options.map((item) {
          final selected = item == value;
          return Expanded(
            child: Padding(
              padding: const EdgeInsets.only(right: 6),
              child: InkWell(
                onTap: () => onChanged(item),
                borderRadius: BorderRadius.circular(12),
                child: Container(
                  height: 38,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: selected ? const Color(0xFF122637) : panel,
                    border: Border.all(
                      color: selected ? cyan.withValues(alpha: .35) : line,
                    ),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    item,
                    style: TextStyle(
                      color: selected ? cyan : muted,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ),
          );
        }).toList(),
      );
}

class DateFormatLite {
  static String today() {
    final now = DateTime.now();
    const days = [
      'MONDAY',
      'TUESDAY',
      'WEDNESDAY',
      'THURSDAY',
      'FRIDAY',
      'SATURDAY',
      'SUNDAY',
    ];
    const months = [
      'JAN',
      'FEB',
      'MAR',
      'APR',
      'MAY',
      'JUN',
      'JUL',
      'AUG',
      'SEP',
      'OCT',
      'NOV',
      'DEC',
    ];
    return '${days[now.weekday - 1]} · ${months[now.month - 1]} ${now.day}';
  }

  static String time(DateTime time) =>
      '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';
  static String short(dynamic value) {
    if (value == null || value.toString().isEmpty) return 'Not available';
    final date = DateTime.tryParse(value.toString())?.toLocal();
    if (date == null) return 'Not available';
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    return '${months[date.month - 1]} ${date.day}, ${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';
  }
}

bool _isActive(Map<String, dynamic> row) =>
    row['active'] == true &&
    (DateTime.tryParse(_str(row['expiresAt']))?.isAfter(DateTime.now()) ??
        false);
int _number(dynamic value) =>
    value is num ? value.toInt() : int.tryParse('$value') ?? 0;
String _str(dynamic value, {String fallback = ''}) =>
    value == null || value.toString().isEmpty ? fallback : value.toString();
String _initial(dynamic value) {
  final text = _str(value, fallback: 'P');
  return text.substring(0, 1).toUpperCase();
}

Color _feedbackColor(String category) => switch (category) {
      'Bug Report' => const Color(0xFFFF8980),
      'Feature Request' => purple,
      'Payment/Coins' => amber,
      _ => cyan,
    };

class CloudScreen extends StatelessWidget {
  const CloudScreen({super.key, required this.data});
  final Map<String, dynamic> data;

  @override
  Widget build(BuildContext context) {
    final cost = Map<String, dynamic>.from(data['cost'] as Map? ?? const {});
    final metrics = Map<String, dynamic>.from(data['metrics'] as Map? ?? const {});
    final backend = Map<String, dynamic>.from(data['backend'] as Map? ?? const {});
    final database = Map<String, dynamic>.from(metrics['database'] as Map? ?? const {});
    final alerts = (metrics['alerts'] as List? ?? const []).map((e) => e.toString()).toList();
    final costAvailable = cost['available'] == true;
    final metricsAvailable = metrics['available'] == true;
    final currency = cost['currency']?.toString() ?? '';
    String amount(dynamic value) => value == null ? '—' : '$currency ${_number(value)}'.trim();
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 24),
      children: [
        const _CloudHeading(title: 'Google Cloud', subtitle: 'Billing and backend capacity'),
        if (alerts.isNotEmpty)
          _CloudCard(
            color: const Color(0xFF332619),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Capacity needs review', style: TextStyle(color: amber, fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              ...alerts.map((alert) => Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(alert, style: const TextStyle(color: Color(0xFFE5CF9A), fontSize: 12)),
              )),
            ]),
          ),
        _CloudCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Month-to-date cost', style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            Text(cost['period']?.toString() ?? 'Google Cloud billing export', style: const TextStyle(color: muted, fontSize: 11)),
            const SizedBox(height: 12),
            if (costAvailable) ...[
              Text(amount(cost['total']), style: const TextStyle(color: cyan, fontSize: 28, fontWeight: FontWeight.w800)),
              const SizedBox(height: 10),
              ...(cost['lineItems'] as List? ?? const []).take(30).map((item) {
                final row = Map<String, dynamic>.from(item as Map);
                return ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(row['service']?.toString() ?? 'Service', style: const TextStyle(fontSize: 12)),
                  subtitle: Text(row['sku']?.toString() ?? '', style: const TextStyle(color: muted, fontSize: 10)),
                  trailing: Text(amount(row['cost']), style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600)),
                );
              }),
              Text(cost['note']?.toString() ?? '', style: const TextStyle(color: muted, fontSize: 10)),
            ] else ...[
              const Text('Billing export needs setup', style: TextStyle(color: amber, fontWeight: FontWeight.w700)),
              const SizedBox(height: 7),
              Text(cost['message']?.toString() ?? 'Enable Cloud Billing export to BigQuery and configure the export table on the backend.', style: const TextStyle(color: muted, fontSize: 12, height: 1.5)),
            ],
          ]),
        ),
        _CloudCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${backend['service'] ?? 'Cloud Run'} backend load', style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            Text('${backend['region'] ?? 'Region unavailable'} · ${metrics['sampleWindow'] ?? 'Live metrics'}', style: const TextStyle(color: muted, fontSize: 11)),
            const SizedBox(height: 12),
            if (metricsAvailable) ...[
              Wrap(spacing: 8, runSpacing: 8, children: [
                _CloudValue(label: 'CPU', value: _value(metrics['cpuPercent'], '%')),
                _CloudValue(label: 'Memory', value: _value(metrics['memoryPercent'], '%')),
                _CloudValue(label: 'Instances', value: '${metrics['instanceCount'] ?? '—'} / ${backend['maxInstances'] ?? '—'}'),
                _CloudValue(label: 'P95 concurrent', value: '${metrics['maxConcurrentRequests'] ?? '—'} / ${backend['concurrencyPerInstance'] ?? '—'}'),
                _CloudValue(label: 'Requests · 5 min', value: _value(metrics['requestsLastFiveMinutes'], '')),
              ]),
              const SizedBox(height: 12),
              Text('Capacity: ${backend['cpu'] ?? '—'} vCPU · ${backend['memory'] ?? '—'} · max ${backend['maxInstances'] ?? '—'} instances', style: const TextStyle(color: muted, fontSize: 10)),
              const SizedBox(height: 6),
              const Text('Alerts recommend configuration changes; they do not scale the service automatically.', style: TextStyle(color: muted, fontSize: 10)),
            ] else
              Text(metrics['message']?.toString() ?? 'Live Cloud Monitoring data is unavailable.', style: const TextStyle(color: muted, fontSize: 12, height: 1.5)),
          ]),
        ),
        _CloudCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Cloud SQL resource use', style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            Text(backend['sqlInstance']?.toString() ?? 'Cloud SQL instance', style: const TextStyle(color: muted, fontSize: 11)),
            const SizedBox(height: 12),
            if (database['available'] == true)
              Wrap(spacing: 8, runSpacing: 8, children: [
                _CloudValue(label: 'CPU', value: _value(database['cpuPercent'], '%')),
                _CloudValue(label: 'Memory', value: _value(database['memoryPercent'], '%')),
                _CloudValue(label: 'PostgreSQL connections', value: _value(database['connections'], '')),
              ])
            else
              Text(database['message']?.toString() ?? 'Cloud SQL metrics are unavailable.', style: const TextStyle(color: muted, fontSize: 12, height: 1.5)),
          ]),
        ),
      ],
    );
  }

  static String _number(dynamic value) {
    if (value is num) return value.toStringAsFixed(2);
    return value?.toString() ?? '—';
  }

  static String _value(dynamic value, String suffix) => value == null ? '—' : '${value is num ? value.toStringAsFixed(1) : value}$suffix';
}

class _CloudHeading extends StatelessWidget {
  const _CloudHeading({required this.title, required this.subtitle});
  final String title;
  final String subtitle;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(2, 8, 2, 14),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(title, style: const TextStyle(fontSize: 23, fontWeight: FontWeight.w800)),
      const SizedBox(height: 3),
      Text(subtitle, style: const TextStyle(color: muted, fontSize: 12)),
    ]),
  );
}

class _CloudCard extends StatelessWidget {
  const _CloudCard({required this.child, this.color});
  final Widget child;
  final Color? color;
  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(bottom: 12),
    padding: const EdgeInsets.all(15),
    decoration: BoxDecoration(color: color ?? panel, borderRadius: BorderRadius.circular(16), border: Border.all(color: line)),
    child: child,
  );
}

class _CloudValue extends StatelessWidget {
  const _CloudValue({required this.label, required this.value});
  final String label;
  final String value;
  @override
  Widget build(BuildContext context) => Container(
    width: 145,
    padding: const EdgeInsets.all(11),
    decoration: BoxDecoration(color: panel2, borderRadius: BorderRadius.circular(12), border: Border.all(color: line)),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(label, style: const TextStyle(color: muted, fontSize: 10)),
      const SizedBox(height: 7),
      Text(value, style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w700)),
    ]),
  );
}
