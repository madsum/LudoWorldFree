import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../constants/app_constants.dart';
import '../storage/secure_storage_service.dart';

final adminBroadcastServiceProvider = Provider<AdminBroadcastService>((ref) {
  final service = AdminBroadcastService(
    ref.read(secureStorageServiceProvider),
  );
  ref.onDispose(service.dispose);
  return service;
});

/// Lobby-wide admin notices, independent of the per-match WebSocket.
class AdminBroadcastService {
  AdminBroadcastService(this._storage);

  final SecureStorageService _storage;
  final StreamController<Map<String, dynamic>> _events =
      StreamController<Map<String, dynamic>>.broadcast();
  final Dio _dio = Dio(BaseOptions(
    baseUrl: AppConstants.defaultApiBaseUrl,
    connectTimeout: const Duration(seconds: 10),
    receiveTimeout: const Duration(seconds: 10),
  ));
  final Set<String> _seenAnnouncementIds = <String>{};

  WebSocketChannel? _channel;
  StreamSubscription<dynamic>? _socketSubscription;
  Timer? _reconnectTimer;
  Timer? _heartbeatTimer;
  String? _playerId;
  DateTime _lastPongAt = DateTime.fromMillisecondsSinceEpoch(0);
  int _reconnectAttempts = 0;
  bool _disposed = false;
  Future<void>? _seenIdsLoad;

  Stream<Map<String, dynamic>> get events => _events.stream;
  bool get isConnected => _channel != null;

  Future<void> connect(String playerId) async {
    if (_disposed || AppConstants.gameClientKey.isEmpty || playerId.isEmpty) {
      debugPrint('[AdminBroadcast] Not connecting: game client key or player ID is missing.');
      return;
    }
    if (_playerId == playerId && _channel != null) return;
    await disconnect();
    _playerId = playerId;
    await _fetchLatest();
    await _openSocket();
  }

  Future<void> fetchActiveAnnouncements() async {
    if (_disposed || AppConstants.gameClientKey.isEmpty) {
      debugPrint('[AdminBroadcast] Startup fetch skipped: game client key is missing.');
      return;
    }
    await _ensureSeenIdsLoaded();
    await _fetchLatest();
  }

  Future<void> sendPlayerPresenceHeartbeat(String playerId) async {
    if (_disposed || AppConstants.gameClientKey.isEmpty || playerId.isEmpty) {
      return;
    }
    try {
      await _dio.post<void>(
        'presence/heartbeat',
        data: {'playerId': playerId},
        options: Options(headers: {
          'x-game-client-key': AppConstants.gameClientKey,
        }),
      );
    } on DioException catch (error) {
      debugPrint('[AdminPresence] Heartbeat failed: ' +
          (error.response?.statusCode ?? error.message).toString());
    } catch (error) {
      debugPrint('[AdminPresence] Heartbeat failed: $error');
    }
  }

  Future<List<Map<String, dynamic>>?> fetchFeedbackReplies(String playerId) async {
    if (_disposed || AppConstants.gameClientKey.isEmpty || playerId.isEmpty) {
      return null;
    }
    try {
      final response = await _dio.get<List<dynamic>>(
        'feedback/replies',
        queryParameters: {'playerId': playerId},
        options: Options(headers: {
          'x-game-client-key': AppConstants.gameClientKey,
        }),
      );
      return (response.data ?? const <dynamic>[])
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList(growable: false);
    } on DioException catch (error) {
      debugPrint('[FeedbackReplies] Poll failed: ' +
          (error.response?.statusCode ?? error.message).toString());
      return null;
    } catch (error) {
      debugPrint('[FeedbackReplies] Poll failed: $error');
      return null;
    }
  }

  Future<bool> markFeedbackRepliesRead(
    String playerId,
    List<String> feedbackIds,
  ) async {
    if (_disposed || AppConstants.gameClientKey.isEmpty ||
        playerId.isEmpty || feedbackIds.isEmpty) {
      return false;
    }
    try {
      await _dio.post<void>(
        'feedback/replies/read',
        data: {'playerId': playerId, 'feedbackIds': feedbackIds},
        options: Options(headers: {
          'x-game-client-key': AppConstants.gameClientKey,
        }),
      );
      return true;
    } on DioException catch (error) {
      debugPrint('[FeedbackReplies] Mark read failed: ' +
          (error.response?.statusCode ?? error.message).toString());
      return false;
    } catch (error) {
      debugPrint('[FeedbackReplies] Mark read failed: $error');
      return false;
    }
  }

  Future<void> disconnect() async {
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
    _playerId = null;
    final subscription = _socketSubscription;
    _socketSubscription = null;
    await subscription?.cancel();
    final channel = _channel;
    _channel = null;
    await channel?.sink.close();
  }

  Future<void> _fetchLatest() async {
    try {
      await _ensureSeenIdsLoaded();
      final response = await _dio.get<List<dynamic>>(
        'announcements/latest',
        options: Options(headers: {'x-game-client-key': AppConstants.gameClientKey}),
      );
      final announcements = response.data ?? const <dynamic>[];
      debugPrint('[AdminBroadcast] Startup fetch returned ' +
          announcements.length.toString() + ' active announcement(s).');
      for (final item in announcements) {
        if (item is Map) {
          await _emitAnnouncement(Map<String, dynamic>.from(item));
        }
      }
    } on DioException catch (error) {
      debugPrint('[AdminBroadcast] Startup announcement fetch failed: ' +
          (error.response?.statusCode ?? error.message).toString());
    } catch (error) {
      debugPrint('[AdminBroadcast] Startup announcement fetch failed: $error');
    }
  }

  Future<void> _ensureSeenIdsLoaded() {
    return _seenIdsLoad ??= _storage.getSeenAdminAnnouncementIds().then((ids) {
      _seenAnnouncementIds.addAll(ids);
    });
  }

  Future<void> markAnnouncementShown(String id) async {
    await _ensureSeenIdsLoaded();
    _seenAnnouncementIds.add(id);
    if (_seenAnnouncementIds.length > 200) {
      _seenAnnouncementIds.remove(_seenAnnouncementIds.first);
    }
    await _storage.saveSeenAdminAnnouncementIds(_seenAnnouncementIds.toList());
  }

  Future<void> _openSocket() async {
    final playerId = _playerId;
    if (_disposed || playerId == null) return;
    final channel = WebSocketChannel.connect(Uri.parse(AppConstants.defaultWebSocketUrl));
    _channel = channel;
    debugPrint('[AdminBroadcast] Connecting to ' + AppConstants.defaultWebSocketUrl);
    _socketSubscription = channel.stream.listen(
      _handleSocketMessage,
      onError: (Object error) {
        debugPrint('[AdminBroadcast] WebSocket error: $error');
        _onSocketClosed(channel);
      },
      onDone: () => _onSocketClosed(channel),
      cancelOnError: true,
    );
    try {
      await channel.ready.timeout(const Duration(seconds: 12));
      if (!identical(_channel, channel)) return;
      channel.sink.add(jsonEncode({
        'type': 'identify',
        'playerId': playerId,
        'gameClientKey': AppConstants.gameClientKey,
      }));
      _lastPongAt = DateTime.now();
      _heartbeatTimer?.cancel();
      _heartbeatTimer = Timer.periodic(const Duration(seconds: 25), (_) {
        if (!identical(_channel, channel)) return;
        if (DateTime.now().difference(_lastPongAt) >
            const Duration(seconds: 60)) {
          debugPrint('[AdminBroadcast] Heartbeat timed out; reconnecting.');
          channel.sink.close();
          _onSocketClosed(channel);
          return;
        }
        channel.sink.add(jsonEncode({'type': 'ping'}));
      });
      debugPrint('[AdminBroadcast] Socket connected; player identify sent.');
      _reconnectAttempts = 0;
    } catch (error) {
      debugPrint('[AdminBroadcast] WebSocket handshake failed: $error');
      _onSocketClosed(channel);
    }
  }

  void _handleSocketMessage(dynamic data) {
    try {
      final decoded = jsonDecode(data.toString());
      if (decoded is! Map) return;
      final event = Map<String, dynamic>.from(decoded);
      debugPrint('[AdminBroadcast] Received ' + event['type'].toString());
      if (event['type'] == 'pong') {
        _lastPongAt = DateTime.now();
      } else if (event['type'] == 'ADMIN_BROADCAST' &&
          event['announcement'] is Map) {
        unawaited(_emitAnnouncement(
          Map<String, dynamic>.from(event['announcement'] as Map),
        ));
      } else if (event['type'] == 'FEEDBACK_REPLY') {
        if (!_events.isClosed) _events.add(event);
      } else if (event['type'] == 'error') {
        debugPrint('[AdminBroadcast] Server rejected message: ' +
            event['code'].toString() + ' ' + event['message'].toString());
      }
    } catch (error) {
      debugPrint('[AdminBroadcast] Ignored invalid socket message: $error');
    }
  }

  Future<void> _emitAnnouncement(Map<String, dynamic> announcement) async {
    await _ensureSeenIdsLoaded();
    final id = announcement['id']?.toString();
    if (id == null || id.isEmpty || !_seenAnnouncementIds.add(id)) return;
    if (!_events.isClosed) {
      _events.add({'type': 'ADMIN_BROADCAST', 'announcement': announcement});
    }
  }

  void _onSocketClosed(WebSocketChannel channel) {
    if (!identical(_channel, channel)) return;
    _channel = null;
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
    _socketSubscription?.cancel();
    _socketSubscription = null;
    final playerId = _playerId;
    if (_disposed || playerId == null || _reconnectTimer?.isActive == true) return;
    final seconds = (1 << _reconnectAttempts).clamp(1, 30).toInt();
    _reconnectAttempts = (_reconnectAttempts + 1).clamp(0, 5).toInt();
    debugPrint('[AdminBroadcast] Socket closed; retrying in ' +
        seconds.toString() + 's.');
    _reconnectTimer = Timer(Duration(seconds: seconds), () async {
      _reconnectTimer = null;
      if (_playerId != playerId || _disposed) return;
      await _fetchLatest();
      await _openSocket();
    });
  }

  void dispose() {
    _disposed = true;
    unawaited(disconnect());
    _events.close();
    _dio.close();
  }
}
