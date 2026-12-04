import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/features/game/domain/models/game_state.dart';
import 'package:mobile/features/game/domain/models/ludo_color.dart';
import 'package:mobile/features/game/domain/models/player_model.dart';
import 'package:mobile/features/game/presentation/player_board_positioning.dart';

void main() {
  PlayerModel player(String id, LudoColor color, {bool isBot = false}) =>
      PlayerModel.initial(
        id: id,
        name: id,
        color: color,
        isBot: isBot,
      );

  GameState state(List<PlayerModel> players, {String? localPlayerId}) =>
      GameState(players: players, localPlayerId: localPlayerId);

  group('PlayerBoardPositioning', () {
    test('places the identified player in bottom-left for every color', () {
      final players = [
        player('red-id', LudoColor.red),
        player('green-id', LudoColor.green),
        player('yellow-id', LudoColor.yellow),
        player('blue-id', LudoColor.blue),
      ];

      for (final local in players) {
        final layout = PlayerBoardPositioning.forGame(
          state(players, localPlayerId: local.id),
        );
        expect(layout.localPlayer?.id, local.id);
        expect(layout.playerAtCorner(3)?.id, local.id);
        expect(layout.localPlayer?.color, local.color);
      }
    });

    test('rotates all four colored seats together around the local player', () {
      final players = [
        player('p1', LudoColor.blue),
        player('p2', LudoColor.green),
        player('p3', LudoColor.red),
        player('p4', LudoColor.yellow),
      ];

      for (final local in players) {
        final layout = PlayerBoardPositioning.forGame(
          state(players, localPlayerId: local.id),
        );
        for (final player in players) {
          final expectedCorner = (player.color.index + layout.quarterTurns) % 4;
          expect(layout.playerAtCorner(expectedCorner)?.id, player.id);
          expect(layout.playerAtCorner(expectedCorner)?.color, player.color);
        }
        expect(layout.playerAtCorner(3)?.id, local.id);
      }
    });

    test('puts the local two-player game player first without changing colors',
        () {
      final players = [
        player('first', LudoColor.blue),
        player('second', LudoColor.green),
      ];
      final layout = PlayerBoardPositioning.forGame(
        state(players, localPlayerId: 'second'),
      );

      expect(layout.twoPlayerOrder.map((player) => player.id),
          ['second', 'first']);
      expect(layout.twoPlayerOrder.map((player) => player.color),
          [LudoColor.green, LudoColor.blue]);
    });

    test('uses the human player as local perspective in computer games', () {
      final layout = PlayerBoardPositioning.forGame(state([
        player('bot', LudoColor.red, isBot: true),
        player('human', LudoColor.yellow),
      ]));

      expect(layout.localPlayer?.id, 'human');
      expect(layout.playerAtCorner(3)?.id, 'human');
    });
  });
}
