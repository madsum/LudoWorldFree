import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/features/game/domain/player_display_colors.dart';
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

List<PlayerModel> _playersWithSelections(List<LudoColor> selections) {
  final lanes = selections.length == 2
      ? const [LudoColor.red, LudoColor.yellow]
      : LudoColor.values;
  return List<PlayerModel>.generate(
    selections.length,
    (index) => PlayerModel.initial(
      id: 'player-${String.fromCharCode(97 + index)}',
      name: 'Player ${index + 1}',
      color: lanes[index],
      selectedColor: selections[index],
      isBot: false,
    ),
  );
}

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
        expect(
            layout.playerAtCorner(1)?.id,
            client.currentState.players
                .firstWhere(
                  (player) => player.id != client.onlineLocalPlayerId,
                )
                .id);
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

    test('two players selecting red keep local red and show remote orange', () {
      final selected = _playersWithSelections(
        [LudoColor.red, LudoColor.red],
      );

      for (final localId in ['player-a', 'player-b']) {
        final client = _startClient(
          localPlayerId: localId,
          roomPlayers: selected,
        );
        addTearDown(client.dispose);
        final displayed = client.currentState.players;
        final local = displayed.firstWhere((player) => player.id == localId);
        final remote = displayed.firstWhere((player) => player.id != localId);
        expect(local.displayColor, LudoColor.red);
        expect(local.selectedColor, LudoColor.red);
        expect(remote.displayColor, LudoColor.yellow);
        expect(remote.selectedColor, LudoColor.red);
        expect(remote.displayColor, isNot(local.displayColor));

        final layout = PlayerBoardPositioning.forGame(
          client.currentState,
          localPlayerId: client.onlineLocalPlayerId,
        );
        expect(layout.playerAtCorner(3)?.id, localId);
        expect(layout.playerAtCorner(1)?.id, remote.id);
      }
    });

    test('two different selections remain distinct', () {
      final selected = _playersWithSelections(
        [LudoColor.red, LudoColor.blue],
      );
      final displayed = assignLocalDisplayColors(
        selected,
        localPlayerId: 'player-a',
      );

      expect(displayed.map((player) => player.displayColor),
          [LudoColor.red, LudoColor.blue]);
    });

    test('four players selecting red get unique clockwise remote colors', () {
      _expectFourPlayerDisplayColors(
        [LudoColor.red, LudoColor.red, LudoColor.red, LudoColor.red],
        [LudoColor.red, LudoColor.green, LudoColor.yellow, LudoColor.blue],
      );
    });

    test('each client gets stable unique colors for an all-red match', () {
      final selected = _playersWithSelections(
        [LudoColor.red, LudoColor.red, LudoColor.red, LudoColor.red],
      );

      for (final local in selected) {
        final mapped = assignLocalDisplayColors(
          selected,
          localPlayerId: local.id,
        );
        final reordered = assignLocalDisplayColors(
          selected.reversed.toList(growable: false),
          localPlayerId: local.id,
        );
        expect(
          mapped.map((player) => player.displayColor).toSet().length,
          4,
        );
        expect(
          mapped.firstWhere((player) => player.id == local.id).displayColor,
          LudoColor.red,
        );
        expect(
          {for (final player in mapped) player.id: player.displayColor},
          {for (final player in reordered) player.id: player.displayColor},
        );
      }
    });

    test('two pairs of duplicate selections get unique display colors', () {
      _expectFourPlayerDisplayColors(
        [LudoColor.red, LudoColor.red, LudoColor.green, LudoColor.green],
        [LudoColor.red, LudoColor.green, LudoColor.yellow, LudoColor.blue],
      );
    });

    test('three duplicate selections get unique display colors', () {
      _expectFourPlayerDisplayColors(
        [LudoColor.green, LudoColor.red, LudoColor.red, LudoColor.red],
        [LudoColor.green, LudoColor.red, LudoColor.yellow, LudoColor.blue],
      );
    });

    test('four different selections remain unchanged and unique', () {
      _expectFourPlayerDisplayColors(
        [LudoColor.yellow, LudoColor.blue, LudoColor.green, LudoColor.red],
        [LudoColor.yellow, LudoColor.blue, LudoColor.green, LudoColor.red],
      );
    });
  });
}

void _expectFourPlayerDisplayColors(
  List<LudoColor> selections,
  List<LudoColor> expected,
) {
  final players = _playersWithSelections(selections);
  final mapped = assignLocalDisplayColors(
    players,
    localPlayerId: 'player-a',
  );

  expect(mapped.map((player) => player.displayColor), expected);
  expect(mapped.map((player) => player.displayColor).toSet().length, 4);
  expect(mapped.map((player) => player.color),
      players.map((player) => player.color));
  expect(mapped.map((player) => player.selectedColor), selections);
  for (var index = 0; index < players.length; index++) {
    expect(
      mapped[index].pawns.map((pawn) => pawn.color),
      players[index].pawns.map((pawn) => pawn.color),
    );
  }
}
