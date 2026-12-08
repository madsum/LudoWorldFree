import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/features/game/domain/models/ludo_color.dart';
import 'package:mobile/features/game/domain/models/player_model.dart';
import 'package:mobile/features/game/presentation/bell_alert_targets.dart';

PlayerModel _player(String id, String name, LudoColor color,
        {bool isBot = false, bool eliminated = false}) =>
    PlayerModel.initial(
      id: id,
      name: name,
      color: color,
      isBot: isBot,
    ).copyWith(isEliminated: eliminated);

void main() {
  group('Play Fast recipients', () {
    test('online 2-player games show the other player only', () {
      final players = [
        _player('local', 'Local', LudoColor.red),
        _player('remote', 'Remote', LudoColor.blue),
      ];

      expect(
        bellAlertTargets(players: players, localPlayerId: 'local')
            .map((player) => player.id),
        ['remote'],
      );
    });

    test('online 4-player and friend games show each other player', () {
      final players = [
        _player('local', 'Local', LudoColor.red),
        _player('remote-1', 'Remote 1', LudoColor.blue),
        _player('remote-2', 'Remote 2', LudoColor.green),
        _player('remote-3', 'Remote 3', LudoColor.yellow),
      ];

      expect(
        bellAlertTargets(players: players, localPlayerId: 'local')
            .map((player) => player.id),
        ['remote-1', 'remote-2', 'remote-3'],
      );
    });

    test(
        'bots, eliminated players, disconnected players, and self are excluded',
        () {
      final players = [
        _player('local', 'Local', LudoColor.red),
        _player('bot', 'Computer', LudoColor.blue, isBot: true),
        _player('eliminated', 'Eliminated', LudoColor.green, eliminated: true),
        _player('disconnected', 'Disconnected', LudoColor.yellow),
        _player('available', 'Available', LudoColor.red),
      ];

      expect(
        bellAlertTargets(
          players: players,
          localPlayerId: 'local',
          disconnectedPlayerIds: {'disconnected'},
        ).map((player) => player.id),
        ['available'],
      );
    });
  });
}
