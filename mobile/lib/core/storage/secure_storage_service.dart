import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../constants/app_constants.dart';

final secureStorageServiceProvider = Provider<SecureStorageService>((ref) {
  return SecureStorageService();
});

class SecureStorageService {
  final FlutterSecureStorage _storage = const FlutterSecureStorage();

  Future<void> savePendingReferralCode(String code) async {
    await _storage.write(key: 'pending_referral_code', value: code);
  }

  Future<String?> getPendingReferralCode() async {
    return _storage.read(key: 'pending_referral_code');
  }

  Future<void> saveGameMusicTrack(String trackId) async {
    await _storage.write(key: 'game_music_track', value: trackId);
  }

  Future<String?> getGameMusicTrack() async {
    return _storage.read(key: 'game_music_track');
  }

  Future<void> saveMusicVolume(double volume) async {
    await _storage.write(key: 'music_volume', value: volume.toString());
  }

  Future<double?> getMusicVolume() async {
    final value = await _storage.read(key: 'music_volume');
    return value == null ? null : double.tryParse(value);
  }

  Future<bool> hasCompletedFeatureTutorial() async =>
      await _storage.read(key: 'feature_tutorial_completed') == 'true';

  Future<void> markFeatureTutorialCompleted() async {
    await _storage.write(key: 'feature_tutorial_completed', value: 'true');
  }

  Future<bool> hasCompletedGameControlTutorial() async =>
      await _storage.read(key: 'game_control_tutorial_completed') == 'true';

  Future<void> markGameControlTutorialCompleted() async {
    await _storage.write(key: 'game_control_tutorial_completed', value: 'true');
  }

  Future<bool> hasCompletedOnlineTwoPlayerControlTutorial() async =>
      await _storage.read(key: 'online_two_player_control_tutorial_completed') ==
      'true';

  Future<void> markOnlineTwoPlayerControlTutorialCompleted() async {
    await _storage.write(
      key: 'online_two_player_control_tutorial_completed',
      value: 'true',
    );
  }

  Future<void> saveDailyRewardReminderEnabled(bool enabled) async {
    await _storage.write(
      key: 'daily_reward_reminder_enabled',
      value: enabled.toString(),
    );
  }

  Future<bool?> getDailyRewardReminderEnabled() async {
    final value = await _storage.read(key: 'daily_reward_reminder_enabled');
    if (value == null) return null;
    return value == 'true';
  }

  Future<void> clearPendingReferralCode() async {
    await _storage.delete(key: 'pending_referral_code');
  }

  Future<List<String>> getSeenAdminAnnouncementIds() async {
    final value = await _storage.read(key: 'seen_admin_announcement_ids');
    if (value == null || value.isEmpty) return <String>[];
    try {
      return (jsonDecode(value) as List<dynamic>).whereType<String>().toList();
    } catch (_) {
      return <String>[];
    }
  }

  Future<void> saveSeenAdminAnnouncementIds(List<String> ids) async {
    await _storage.write(
      key: 'seen_admin_announcement_ids',
      value: jsonEncode(ids),
    );
  }

  String _playerMailboxKey(String playerId) =>
      'admin_announcement_mailbox_${base64Url.encode(utf8.encode(playerId)).replaceAll('=', '')}';

  Future<List<Map<String, dynamic>>> getAdminAnnouncementMailbox(
    String playerId,
  ) async {
    final key = _playerMailboxKey(playerId);
    final value = await _storage.read(key: key);
    if (value == null || value.isEmpty) return <Map<String, dynamic>>[];
    try {
      return (jsonDecode(value) as List<dynamic>)
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList(growable: true);
    } catch (_) {
      return <Map<String, dynamic>>[];
    }
  }

  Future<void> saveAdminAnnouncementMailbox(
    String playerId,
    List<Map<String, dynamic>> announcements,
  ) async {
    await _storage.write(
      key: _playerMailboxKey(playerId),
      value: jsonEncode(announcements),
    );
  }

  Future<int> getAdminAnnouncementCursor(String playerId) async {
    final value = await _storage.read(
      key:
          'admin_announcement_cursor_${base64Url.encode(utf8.encode(playerId)).replaceAll('=', '')}',
    );
    return int.tryParse(value ?? '') ?? 0;
  }

  Future<void> saveAdminAnnouncementCursor(String playerId, int cursor) async {
    await _storage.write(
      key:
          'admin_announcement_cursor_${base64Url.encode(utf8.encode(playerId)).replaceAll('=', '')}',
      value: cursor.toString(),
    );
  }

  Future<void> saveAccessToken(String token) async {
    await _storage.write(key: AppConstants.keyAccessToken, value: token);
  }

  Future<String?> getAccessToken() async {
    return await _storage.read(key: AppConstants.keyAccessToken);
  }

  Future<void> saveUserData({
    required String userId,
    required String userName,
    required bool isGuest,
    String? authProvider,
    String? userEmail,
    String? avatarUrl,
    String? country,
    String? countryFlag,
    int? coins,
    int? diamonds,
    String? preferredGameType,
    String? mostPlayedGameType,
  }) async {
    final writes = <Future<void>>[
      _storage.write(key: AppConstants.keyUserId, value: userId),
      _storage.write(key: AppConstants.keyUserName, value: userName),
      _storage.write(key: AppConstants.keyIsGuest, value: isGuest.toString()),
    ];
    if (userEmail != null) {
      writes.add(_storage.write(key: 'user_email', value: userEmail));
    }
    if (authProvider != null) {
      writes.add(_storage.write(key: 'auth_provider', value: authProvider));
    }
    if (avatarUrl != null) {
      writes.add(_storage.write(key: 'user_avatar', value: avatarUrl));
    }
    if (country != null) {
      writes.add(_storage.write(key: 'user_country', value: country));
    }
    if (countryFlag != null) {
      writes.add(_storage.write(key: 'user_country_flag', value: countryFlag));
    }
    if (coins != null) {
      writes.add(_storage.write(key: 'user_coins', value: coins.toString()));
    }
    if (diamonds != null) {
      writes.add(
        _storage.write(key: 'user_diamonds', value: diamonds.toString()),
      );
    }
    if (preferredGameType != null) {
      writes.add(
          _storage.write(key: 'preferred_game_type', value: preferredGameType));
    }
    if (mostPlayedGameType != null) {
      writes.add(_storage.write(
          key: 'most_played_game_type', value: mostPlayedGameType));
    }
    await Future.wait(writes);
  }

  Future<Map<String, String?>> getUserData() async {
    final values = await Future.wait([
      _storage.read(key: AppConstants.keyUserId),
      _storage.read(key: AppConstants.keyUserName),
      _storage.read(key: 'user_email'),
      _storage.read(key: AppConstants.keyIsGuest),
      _storage.read(key: 'auth_provider'),
      _storage.read(key: 'user_avatar'),
      _storage.read(key: 'user_country'),
      _storage.read(key: 'user_country_flag'),
      _storage.read(key: 'user_coins'),
      _storage.read(key: 'user_diamonds'),
      _storage.read(key: 'preferred_game_type'),
      _storage.read(key: 'most_played_game_type'),
    ]);

    return {
      'userId': values[0],
      'userName': values[1],
      'userEmail': values[2],
      'isGuest': values[3],
      'authProvider': values[4],
      'avatarUrl': values[5],
      'country': values[6],
      'countryFlag': values[7],
      'coins': values[8],
      'diamonds': values[9],
      'preferredGameType': values[10],
      'mostPlayedGameType': values[11],
    };
  }

  Future<void> clearAll() async {
    await _storage.deleteAll();
  }
}
