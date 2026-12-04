import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/features/game/domain/models/ludo_color.dart';
import 'package:mobile/features/game/domain/models/player_model.dart';
import 'package:mobile/features/game/presentation/controllers/game_controller.dart';
import 'package:mobile/features/game/presentation/player_board_positioning.dart';

List<PlayerModel> _players(LudoColor firstColor, LudoColor secondColor) => [
      PlayerModel.initial(
        id: 'player-a',
        name: 'Player A',
        color: firstColor,
        isBot: false,
      ),
      PlayerModel.initial(
        id: 'player-b',
        name: 'Player B',
        color: secondColor,
        isBot: false,
      ),
    ];

GameNotifier _startClient({
  required String localPlayerId,
  required List<PlayerModel> roomPlayers,
}) {
  final notifier = GameNotifier();
  notifier.configureOnlineMatch(
    roomId: 'room',
    playerId: localPlayerId,
    requestDiceRoll: (_) async => 6,
  );
  notifier.startNewGame(players: roomPlayers);
  return notifier;
}

void main() {
  group('online local-player positioning', () {
    test('both clients preserve the canonical player colors', () {
      final canonicalPlayers = _players(LudoColor.blue, LudoColor.green);
      final playerA = _startClient(
        localPlayerId: 'player-a',
        roomPlayers: canonicalPlayers,
      );
      final playerB = _startClient(
        localPlayerId: 'player-b',
        roomPlayers: canonicalPlayers,
      );
      addTearDown(playerA.dispose);
      addTearDown(playerB.dispose);

      for (final client in [playerA, playerB]) {
        expect(client.currentState.players.map((player) => player.color),
            [LudoColor.blue, LudoColor.green]);
        final layout = PlayerBoardPositioning.forGame(
          client.currentState,
          localPlayerId: client.onlineLocalPlayerId,
        );
        expect(layout.playerAtCorner(3)?.id, client.onlineLocalPlayerId);
      }

      final wire = playerB.toOnlineWireJson(playerB.currentState);
      final localWirePlayer = (wire['players'] as List)
          .cast<Map<String, dynamic>>()
          .singleWhere((player) => player['id'] == 'player-b');
      expect(localWirePlayer['color'], 'green');
    });

    test('each client rotates seats while retaining canonical colors', () {
      final canonicalPlayers = _players(LudoColor.red, LudoColor.yellow);
      final playerA = _startClient(
        localPlayerId: 'player-a',
        roomPlayers: canonicalPlayers,
      );
      final playerB = _startClient(
        localPlayerId: 'player-b',
        roomPlayers: canonicalPlayers,
      );
      addTearDown(playerA.dispose);
      addTearDown(playerB.dispose);

      expect(playerA.currentState.players[0].color, LudoColor.red);
      expect(playerA.currentState.players[1].color, LudoColor.yellow);
      expect(playerB.currentState.players[0].color, LudoColor.red);
      expect(playerB.currentState.players[1].color, LudoColor.yellow);

      for (final client in [playerA, playerB]) {
        final layout = PlayerBoardPositioning.forGame(
          client.currentState,
          localPlayerId: client.onlineLocalPlayerId,
        );
        expect(layout.playerAtCorner(3)?.id, client.onlineLocalPlayerId);
        expect(
          client.currentState.players.map((player) => player.color),
          [LudoColor.red, LudoColor.yellow],
        );
      }
    });
  });
}
