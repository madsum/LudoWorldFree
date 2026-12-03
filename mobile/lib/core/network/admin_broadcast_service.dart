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

/// Persistent admin announcements and feedback replies for the game client.
class AdminBroadcastService {
  AdminBroadcastService(
    this._storage, {
    Dio? dio,
    String? apiBaseUrl,
    String? gameClientKey,
  })  : _dio = dio ??
            Dio(BaseOptions(
              connectTimeout: const Duration(seconds: 10),
              receiveTimeout: const Duration(seconds: 10),
            )),
        _gameClientKey = gameClientKey ?? AppConstants.gameClientKey {
    final baseUrl = apiBaseUrl ?? _dio.options.baseUrl;
    _dio.options.baseUrl = _normalizeApiBaseUrl(
      baseUrl.isEmpty ? AppConstants.defaultApiBaseUrl : baseUrl,
    );
  }

  final SecureStorageService _storage;
  final Dio _dio;
  final String _gameClientKey;

  static String _normalizeApiBaseUrl(String baseUrl) =>
      baseUrl.endsWith('/') ? baseUrl : '$baseUrl/';
  final StreamController<Map<String, dynamic>> _events =
      StreamController<Map<String, dynamic>>.broadcast();
  final List<Map<String, dynamic>> _announcementMailbox =
      <Map<String, dynamic>>[];
  final Map<String, Future<int>> _syncsInFlight = <String, Future<int>>{};

  WebSocketChannel? _channel;
  StreamSubscription<dynamic>? _socketSubscription;
  Timer? _reconnectTimer;
  Timer? _heartbeatTimer;
  String? _playerId;
  String? _mailboxPlayerId;
  String? _serverUnreadPlayerId;
  int? _serverUnreadCount;
  DateTime _lastPongAt = DateTime.fromMillisecondsSinceEpoch(0);
  int _reconnectAttempts = 0;
  bool _disposed = false;
  Future<void>? _mailboxLoad;
  Future<void> _mailboxWriteQueue = Future<void>.value();

  Stream<Map<String, dynamic>> get events => _events.stream;
  bool get isConnected => _channel != null;
  int get unreadAnnouncementCount {
    if (_serverUnreadPlayerId == _mailboxPlayerId &&
        _serverUnreadCount != null) {
      return _serverUnreadCount!;
    }
    return _localUnreadAnnouncementCount;
  }

  int get _localUnreadAnnouncementCount => _announcementMailbox
      .where((announcement) =>
          announcement['read'] != true &&
          announcement['deleted'] != true &&
          !_isExpired(announcement, DateTime.now().toUtc()))
      .length;

  Future<void> connect(String playerId) async {
    if (_disposed || playerId.isEmpty || _gameClientKey.isEmpty) {
      return;
    }
    if (_playerId != playerId) {
      await disconnect();
      _playerId = playerId;
      _reconnectAttempts = 0;
    } else if (_channel != null) {
      unawaited(syncAnnouncements(playerId));
      return;
    }
    unawaited(syncAnnouncements(playerId));
    await _openSocket();
  }

  Future<List<Map<String, dynamic>>> loadAnnouncementMailbox(
    String playerId,
  ) async {
    await _ensureMailboxLoaded(playerId);
    return _announcementMailbox
        .where((announcement) =>
            announcement['deleted'] != true &&
            !_isExpired(announcement, DateTime.now().toUtc()))
        .map((announcement) => Map<String, dynamic>.from(announcement))
        .toList(growable: false);
  }

  Future<int> loadUnreadAnnouncementCount(String playerId) async {
    await _ensureMailboxLoaded(playerId);
    return unreadAnnouncementCount;
  }

  /// Synchronizes every page. The durable cursor advances only after each page
  /// has been written to secure storage, so a failed page can be retried safely.
  Future<int> syncAnnouncements(String playerId) async {
    if (_disposed || _gameClientKey.isEmpty || playerId.isEmpty) {
      return 0;
    }
    final running = _syncsInFlight[playerId];
    if (running != null) return running;
    final sync = _performAnnouncementSync(playerId);
    _syncsInFlight[playerId] = sync;
    try {
      return await sync;
    } finally {
      if (identical(_syncsInFlight[playerId], sync)) {
        _syncsInFlight.remove(playerId);
      }
    }
  }

  Future<int> _performAnnouncementSync(String playerId) async {
    var newCount = 0;
    var cursor = 0;
    var serverTime = DateTime.now().toUtc();
    try {
      await _ensureMailboxLoaded(playerId);
      if (_mailboxPlayerId != playerId) return 0;
      await _syncPendingMailboxState(playerId);
      if (_mailboxPlayerId != playerId) return 0;
      cursor = await _storage.getAdminAnnouncementCursor(playerId);

      while (!_disposed) {
        final response = await _dio.get<Map<String, dynamic>>(
          'announcements/mailbox/sync',
          queryParameters: {
            'playerId': playerId,
            'cursor': cursor,
            'limit': 100,
          },
          options: Options(headers: {
            'x-game-client-key': _gameClientKey,
          }),
        );
        if (_mailboxPlayerId != playerId) return 0;
        final payload = response.data;
        if (payload == null) {
          throw const FormatException('Empty mailbox response.');
        }

        final rawAnnouncements = payload['announcements'];
        final page = rawAnnouncements is List
            ? rawAnnouncements
                .whereType<Map>()
                .map((item) => Map<String, dynamic>.from(item))
                .toList(growable: false)
            : const <Map<String, dynamic>>[];
        final nextCursor =
            int.tryParse(payload['nextCursor']?.toString() ?? '');
        if (nextCursor == null || nextCursor < cursor) {
          throw const FormatException('Invalid announcement sync cursor.');
        }
        final previousCursor = cursor;
        serverTime = DateTime.tryParse(payload['serverTime']?.toString() ?? '')
                ?.toUtc() ??
            serverTime;
        final serverUnreadCount =
            int.tryParse(payload['unreadCount']?.toString() ?? '');
        if (serverUnreadCount != null && serverUnreadCount >= 0) {
          _serverUnreadPlayerId = playerId;
          _serverUnreadCount = serverUnreadCount;
        }
        final mailboxBeforePage = _announcementMailbox
            .map((item) => Map<String, dynamic>.from(item))
            .toList(growable: false);
        var newlyAddedInPage = 0;

        for (final announcement in page) {
          final id = announcement['id']?.toString();
          if (id == null || id.isEmpty) continue;
          final existingIndex = _announcementMailbox.indexWhere(
            (item) => item['id']?.toString() == id,
          );
          if (existingIndex >= 0) {
            final existing = _announcementMailbox[existingIndex];
            if (existing['deleted'] == true) continue;
            _announcementMailbox[existingIndex] = {
              ...announcement,
              'read': existing['read'] == true || announcement['read'] == true,
              'deleted': false,
            };
          } else {
            _announcementMailbox.add({
              ...announcement,
              'read': announcement['read'] == true,
              'deleted': false,
            });
            newlyAddedInPage++;
          }
        }

        // Expiration is computed by the backend and its serverTime, not the
        // device clock. The backend also excludes expired notices per page.
        _announcementMailbox.removeWhere((announcement) {
          final expiry = DateTime.tryParse(
            announcement['expiresAt']?.toString() ?? '',
          );
          return expiry != null && !expiry.toUtc().isAfter(serverTime);
        });
        _announcementMailbox.sort(
            (left, right) => _sequenceOf(left).compareTo(_sequenceOf(right)));

        // Persist data first; only then make the returned sequence durable.
        try {
          await _persistMailbox(playerId);
        } catch (_) {
          _announcementMailbox
            ..clear()
            ..addAll(mailboxBeforePage);
          rethrow;
        }
        await _storage.saveAdminAnnouncementCursor(playerId, nextCursor);
        cursor = nextCursor;
        newCount += newlyAddedInPage;

        final hasMore = payload['hasMore'] == true;
        if (!hasMore) break;
        if (nextCursor <= previousCursor) {
          throw const FormatException('Mailbox pagination did not advance.');
        }
      }

      await _syncPendingMailboxState(playerId);
      if (_mailboxPlayerId == playerId) _notifyMailboxChanged();
      if (newCount > 0 && !_events.isClosed) {
        _events.add({
          'type': 'ADMIN_ANNOUNCEMENTS_SYNCED',
          'newCount': newCount,
        });
      }
      return newCount;
    } on DioException catch (error) {
      debugPrint(
        '[AdminMailbox] Sync failed: ${error.response?.statusCode ?? error.message}',
      );
    } catch (error) {
      debugPrint('[AdminMailbox] Sync failed: $error');
    }
    if (newCount > 0 && !_events.isClosed) {
      _events.add({
        'type': 'ADMIN_ANNOUNCEMENTS_SYNCED',
        'newCount': newCount,
      });
    }
    return newCount;
  }

  int _sequenceOf(Map<String, dynamic> announcement) =>
      int.tryParse(announcement['sequence']?.toString() ?? '') ?? 0;

  bool _isExpired(Map<String, dynamic> announcement, DateTime now) {
    final expiresAt = DateTime.tryParse(
      announcement['expiresAt']?.toString() ?? '',
    );
    return expiresAt != null && !expiresAt.toUtc().isAfter(now);
  }

  Future<void> markAnnouncementRead(String playerId, String id) async {
    await _ensureMailboxLoaded(playerId);
    final index = _announcementMailbox
        .indexWhere((announcement) => announcement['id']?.toString() == id);
    if (index < 0 || _announcementMailbox[index]['read'] == true) return;
    if (_serverUnreadPlayerId == playerId && _serverUnreadCount != null) {
      _serverUnreadCount = (_serverUnreadCount! - 1).clamp(0, 1 << 30);
    }
    _announcementMailbox[index] = {
      ..._announcementMailbox[index],
      'read': true,
    };
    await _persistMailbox(playerId);
    _notifyMailboxChanged();
    await _syncReadAnnouncements(playerId, <String>[id]);
  }

  Future<void> deleteAnnouncement(String playerId, String id) async {
    await _ensureMailboxLoaded(playerId);
    final index = _announcementMailbox
        .indexWhere((announcement) => announcement['id']?.toString() == id);
    if (index < 0 || _announcementMailbox[index]['deleted'] == true) return;
    if (_announcementMailbox[index]['read'] != true &&
        _serverUnreadPlayerId == playerId &&
        _serverUnreadCount != null) {
      _serverUnreadCount = (_serverUnreadCount! - 1).clamp(0, 1 << 30);
    }
    _announcementMailbox[index] = {
      ..._announcementMailbox[index],
      'deleted': true,
    };
    await _persistMailbox(playerId);
    _notifyMailboxChanged();
    await _syncDeletedAnnouncements(playerId, <String>[id]);
  }

  Future<void> _syncPendingMailboxState(String playerId) async {
    final deleted = _announcementMailbox
        .where((item) => item['deleted'] == true)
        .map((item) => item['id']?.toString())
        .whereType<String>()
        .toList(growable: false);
    if (deleted.isNotEmpty) {
      await _syncDeletedAnnouncements(playerId, deleted);
    }
    final read = _announcementMailbox
        .where((item) => item['read'] == true && item['deleted'] != true)
        .map((item) => item['id']?.toString())
        .whereType<String>()
        .toList(growable: false);
    if (read.isNotEmpty) await _syncReadAnnouncements(playerId, read);
  }

  Future<void> _syncReadAnnouncements(
    String playerId,
    List<String> announcementIds,
  ) async {
    if (_disposed || _gameClientKey.isEmpty || announcementIds.isEmpty) {
      return;
    }
    for (var start = 0; start < announcementIds.length; start += 100) {
      final batch = announcementIds.skip(start).take(100).toList();
      try {
        await _dio.post<void>(
          'announcements/mailbox/read',
          data: {'playerId': playerId, 'announcementIds': batch},
          options: Options(headers: {
            'x-game-client-key': _gameClientKey,
          }),
        );
      } on DioException catch (error) {
        debugPrint(
          '[AdminMailbox] Read receipt sync failed: ${error.response?.statusCode ?? error.message}',
        );
        return;
      } catch (error) {
        debugPrint('[AdminMailbox] Read receipt sync failed: $error');
        return;
      }
    }
  }

  Future<void> _syncDeletedAnnouncements(
    String playerId,
    List<String> announcementIds,
  ) async {
    if (_disposed || _gameClientKey.isEmpty || announcementIds.isEmpty) {
      return;
    }
    for (var start = 0; start < announcementIds.length; start += 100) {
      final batch = announcementIds.skip(start).take(100).toList();
      try {
        await _dio.post<void>(
          'announcements/mailbox/delete',
          data: {'playerId': playerId, 'announcementIds': batch},
          options: Options(headers: {
            'x-game-client-key': _gameClientKey,
          }),
        );
      } on DioException catch (error) {
        debugPrint(
          '[AdminMailbox] Delete sync failed: ${error.response?.statusCode ?? error.message}',
        );
        return;
      } catch (error) {
        debugPrint('[AdminMailbox] Delete sync failed: $error');
        return;
      }
    }
  }

  Future<void> _ensureMailboxLoaded(String playerId) {
    if (_mailboxPlayerId == playerId) {
      return _mailboxLoad ?? Future<void>.value();
    }
    _mailboxPlayerId = playerId;
    _serverUnreadPlayerId = null;
    _serverUnreadCount = null;
    _announcementMailbox.clear();
    _mailboxLoad = _storage.getAdminAnnouncementMailbox(playerId).then((items) {
      if (_mailboxPlayerId != playerId) return;
      _announcementMailbox
        ..clear()
        ..addAll(items);
    });
    return _mailboxLoad!;
  }

  Future<void> _persistMailbox(String playerId) {
    final snapshot = _announcementMailbox
        .map((announcement) => Map<String, dynamic>.from(announcement))
        .toList(growable: false);
    _mailboxWriteQueue = _mailboxWriteQueue
        .catchError((_) {})
        .then((_) => _storage.saveAdminAnnouncementMailbox(playerId, snapshot));
    return _mailboxWriteQueue;
  }

  void _notifyMailboxChanged() {
    if (!_events.isClosed) {
      _events.add({
        'type': 'ADMIN_MAILBOX_UPDATED',
        'unreadCount': unreadAnnouncementCount,
      });
    }
  }

  Future<void> sendPlayerPresenceHeartbeat(String playerId) async {
    if (_disposed || _gameClientKey.isEmpty || playerId.isEmpty) {
      return;
    }
    try {
      await _dio.post<void>(
        'presence/heartbeat',
        data: {'playerId': playerId},
        options: Options(headers: {
          'x-game-client-key': _gameClientKey,
        }),
      );
    } on DioException catch (error) {
      debugPrint(
        '[AdminPresence] Heartbeat failed: ${error.response?.statusCode ?? error.message}',
      );
    } catch (error) {
      debugPrint('[AdminPresence] Heartbeat failed: $error');
    }
  }

  Future<List<Map<String, dynamic>>?> fetchFeedbackReplies(
      String playerId) async {
    if (_disposed || _gameClientKey.isEmpty || playerId.isEmpty) {
      return null;
    }
    try {
      final response = await _dio.get<List<dynamic>>(
        'feedback/replies',
        queryParameters: {'playerId': playerId},
        options: Options(headers: {
          'x-game-client-key': _gameClientKey,
        }),
      );
      return (response.data ?? const <dynamic>[])
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList(growable: false);
    } on DioException catch (error) {
      debugPrint(
        '[FeedbackReplies] Poll failed: ${error.response?.statusCode ?? error.message}',
      );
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
    if (_disposed ||
        _gameClientKey.isEmpty ||
        playerId.isEmpty ||
        feedbackIds.isEmpty) {
      return false;
    }
    try {
      await _dio.post<void>(
        'feedback/replies/read',
        data: {'playerId': playerId, 'feedbackIds': feedbackIds},
        options: Options(headers: {
          'x-game-client-key': _gameClientKey,
        }),
      );
      return true;
    } on DioException catch (error) {
      debugPrint(
        '[FeedbackReplies] Mark read failed: ${error.response?.statusCode ?? error.message}',
      );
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

  Future<void> _openSocket() async {
    final playerId = _playerId;
    if (_disposed || playerId == null) return;
    final channel = WebSocketChannel.connect(
      Uri.parse(AppConstants.defaultWebSocketUrl),
    );
    _channel = channel;
    debugPrint(
        '[AdminBroadcast] Connecting to ${AppConstants.defaultWebSocketUrl}');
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
        'gameClientKey': _gameClientKey,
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
      unawaited(syncAnnouncements(playerId));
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
      debugPrint('[AdminBroadcast] Received ${event['type']}');
      if (event['type'] == 'pong') {
        _lastPongAt = DateTime.now();
      } else if (event['type'] == 'ADMIN_ANNOUNCEMENT_AVAILABLE' ||
          event['type'] == 'ADMIN_BROADCAST') {
        final playerId = _playerId;
        if (playerId != null) unawaited(syncAnnouncements(playerId));
      } else if (event['type'] == 'FEEDBACK_REPLY') {
        if (!_events.isClosed) _events.add(event);
      } else if (event['type'] == 'error') {
        debugPrint('[AdminBroadcast] Server rejected message: '
            '${event['code']} ${event['message']}');
      }
    } catch (error) {
      debugPrint('[AdminBroadcast] Ignored invalid socket message: $error');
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
    if (_disposed || playerId == null || _reconnectTimer?.isActive == true) {
      return;
    }
    final seconds = (1 << _reconnectAttempts).clamp(1, 30).toInt();
    _reconnectAttempts = (_reconnectAttempts + 1).clamp(0, 5).toInt();
    debugPrint('[AdminBroadcast] Socket closed; retrying in ${seconds}s.');
    _reconnectTimer = Timer(Duration(seconds: seconds), () async {
      _reconnectTimer = null;
      if (_playerId != playerId || _disposed) return;
      await syncAnnouncements(playerId);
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
