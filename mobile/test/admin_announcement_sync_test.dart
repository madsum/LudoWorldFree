import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/core/network/admin_broadcast_service.dart';
import 'package:mobile/core/storage/secure_storage_service.dart';

void main() {
  group('admin announcement mailbox sync', () {
    test('persists all pages, deduplicates, and emits one batch event',
        () async {
      final storage = MemoryAnnouncementStorage();
      final adapter = MailboxAdapter([
        {
          'announcements': [_announcement('a1', 1), _announcement('a2', 2)],
          'nextCursor': 2,
          'hasMore': true,
          'serverTime': DateTime.now().toUtc().toIso8601String(),
        },
        {
          'announcements': [_announcement('a3', 3)],
          'nextCursor': 3,
          'hasMore': false,
          'serverTime': DateTime.now().toUtc().toIso8601String(),
        },
        {
          'announcements': [],
          'nextCursor': 3,
          'hasMore': false,
          'serverTime': DateTime.now().toUtc().toIso8601String(),
        },
      ]);
      final service = _service(storage, adapter);
      final events = <Map<String, dynamic>>[];
      final subscription = service.events.listen(events.add);

      expect(await service.syncAnnouncements('player-1'), 3);
      expect(
        adapter.requests.first.uri.path,
        '/api/v1/announcements/mailbox/sync',
      );
      await service.sendPlayerPresenceHeartbeat('player-1');
      expect(
        adapter.requests.last.uri.path,
        '/api/v1/presence/heartbeat',
      );
      expect(await service.loadAnnouncementMailbox('player-1'), hasLength(3));
      expect(await storage.getAdminAnnouncementCursor('player-1'), 3);
      expect(await service.syncAnnouncements('player-1'), 0);
      expect(
          events
              .where((event) => event['type'] == 'ADMIN_ANNOUNCEMENTS_SYNCED'),
          hasLength(1));

      await subscription.cancel();
      service.dispose();
    });

    test('failed local persistence leaves cursor unchanged and retry recovers',
        () async {
      final storage = MemoryAnnouncementStorage()..failNextMailboxWrite = true;
      final adapter = MailboxAdapter([
        {
          'announcements': [_announcement('retry-me', 1)],
          'nextCursor': 1,
          'hasMore': false,
          'serverTime': DateTime.now().toUtc().toIso8601String(),
        },
        {
          'announcements': [_announcement('retry-me', 1)],
          'nextCursor': 1,
          'hasMore': false,
          'serverTime': DateTime.now().toUtc().toIso8601String(),
        },
      ]);
      final service = _service(storage, adapter);

      expect(await service.syncAnnouncements('player-1'), 0);
      expect(await storage.getAdminAnnouncementCursor('player-1'), 0);
      expect(await service.syncAnnouncements('player-1'), 1);
      expect(await storage.getAdminAnnouncementCursor('player-1'), 1);
      expect(await service.loadAnnouncementMailbox('player-1'), hasLength(1));

      service.dispose();
    });

    test('read and player deletion persist locally and sync to server',
        () async {
      final storage = MemoryAnnouncementStorage();
      final adapter = MailboxAdapter([
        {
          'announcements': [_announcement('read-me', 1)],
          'nextCursor': 1,
          'hasMore': false,
          'unreadCount': 1,
          'serverTime': DateTime.now().toUtc().toIso8601String(),
        },
        {
          'announcements': [],
          'nextCursor': 1,
          'hasMore': false,
          'serverTime': DateTime.now().toUtc().toIso8601String(),
        },
      ]);
      final service = _service(storage, adapter);

      await service.syncAnnouncements('player-1');
      expect(service.unreadAnnouncementCount, 1);
      await service.markAnnouncementRead('player-1', 'read-me');
      expect(service.unreadAnnouncementCount, 0);
      await service.deleteAnnouncement('player-1', 'read-me');
      expect(await service.loadAnnouncementMailbox('player-1'), isEmpty);
      await service.syncAnnouncements('player-1');

      final postPaths = adapter.requests
          .where((request) => request.method == 'POST')
          .map((request) => request.path)
          .toList();
      expect(
          postPaths.any((path) => path.contains('announcements/mailbox/read')),
          isTrue);
      expect(
          postPaths
              .any((path) => path.contains('announcements/mailbox/delete')),
          isTrue);
      expect(await service.loadAnnouncementMailbox('player-1'), isEmpty);
      service.dispose();
    });

    test(
        'expired cached announcements are hidden from mailbox and unread count',
        () async {
      final storage = MemoryAnnouncementStorage()
        ..mailboxes['player-1'] = [
          {
            ..._announcement('expired-local', 1),
            'expiresAt': DateTime.now()
                .toUtc()
                .subtract(const Duration(minutes: 1))
                .toIso8601String(),
          },
        ];
      final service = _service(
        storage,
        MailboxAdapter([
          {
            'announcements': [],
            'nextCursor': 0,
            'hasMore': false,
            'unreadCount': 1,
            'serverTime': DateTime.now().toUtc().toIso8601String(),
          }
        ]),
      );

      expect(await service.loadAnnouncementMailbox('player-1'), isEmpty);
      expect(service.unreadAnnouncementCount, 0);
      service.dispose();
    });
  });
}

Map<String, dynamic> _announcement(String id, int sequence) => {
      'id': id,
      'title': 'Notice $id',
      'message': 'Message body',
      'category': 'Special Event',
      'active': true,
      'read': false,
      'deleted': false,
      'sequence': sequence,
      'createdAt': DateTime.now().toUtc().toIso8601String(),
      'expiresAt':
          DateTime.now().toUtc().add(const Duration(days: 1)).toIso8601String(),
    };

AdminBroadcastService _service(
  MemoryAnnouncementStorage storage,
  MailboxAdapter adapter,
) {
  final dio = Dio(BaseOptions(baseUrl: 'https://example.test/api/v1'))
    ..httpClientAdapter = adapter;
  return AdminBroadcastService(storage, dio: dio, gameClientKey: 'test-key');
}

class MemoryAnnouncementStorage extends SecureStorageService {
  final Map<String, List<Map<String, dynamic>>> mailboxes = {};
  final Map<String, int> cursors = {};
  bool failNextMailboxWrite = false;

  @override
  Future<List<Map<String, dynamic>>> getAdminAnnouncementMailbox(
    String playerId,
  ) async =>
      (mailboxes[playerId] ?? const [])
          .map((item) => Map<String, dynamic>.from(item))
          .toList();

  @override
  Future<void> saveAdminAnnouncementMailbox(
    String playerId,
    List<Map<String, dynamic>> announcements,
  ) async {
    if (failNextMailboxWrite) {
      failNextMailboxWrite = false;
      throw StateError('simulated secure-storage write failure');
    }
    mailboxes[playerId] =
        announcements.map((item) => Map<String, dynamic>.from(item)).toList();
  }

  @override
  Future<int> getAdminAnnouncementCursor(String playerId) async =>
      cursors[playerId] ?? 0;

  @override
  Future<void> saveAdminAnnouncementCursor(String playerId, int cursor) async {
    cursors[playerId] = cursor;
  }
}

class MailboxAdapter implements HttpClientAdapter {
  MailboxAdapter(this.pages);

  final List<Map<String, dynamic>> pages;
  final List<RequestOptions> requests = [];
  int pageIndex = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    final Map<String, dynamic> response;
    if (options.method == 'GET') {
      response =
          pages[pageIndex < pages.length ? pageIndex++ : pages.length - 1];
    } else {
      response = {'ok': true};
    }
    return ResponseBody.fromString(
      jsonEncode(response),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType]
      },
    );
  }

  @override
  void close({bool force = false}) {}
}
