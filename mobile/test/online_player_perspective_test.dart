import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/features/game/domain/player_display_colors.dart';
import 'package:mobile/features/game/domain/models/game_state.dart';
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
    test('the board color mapping covers empty lanes without duplicates', () {
      for (final selectedColor in LudoColor.values) {
        final local = PlayerModel.initial(
          id: 'local',
          name: 'Local',
          color: LudoColor.red,
          selectedColor: selectedColor,
          isBot: false,
        );
        final fullPalette = LudoColor.values
            .map(
              (lane) => PlayerDisplayColorMapping.displayColorForLane(
                localPlayer: local,
                laneColor: lane,
              ),
            )
            .toList(growable: false);

        expect(fullPalette.toSet(), LudoColor.values.toSet());
        expect(fullPalette.first, selectedColor);
      }
    });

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

    test('same-color two-player matches keep each local color and seat colors',
        () {
      for (final selectedColor in LudoColor.values) {
        final selected = _playersWithSelections(
          [selectedColor, selectedColor],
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
          final expectedRemoteColor = LudoColor
              .values[(selectedColor.index + 2) % LudoColor.values.length];
          expect(local.displayColor, selectedColor);
          expect(local.selectedColor, selectedColor);
          expect(remote.displayColor, expectedRemoteColor);
          expect(remote.selectedColor, selectedColor);
          expect(remote.displayColor, isNot(local.displayColor));

          final layout = PlayerBoardPositioning.forGame(
            client.currentState,
            localPlayerId: client.onlineLocalPlayerId,
          );
          expect(layout.playerAtCorner(3)?.id, localId);
          expect(layout.playerAtCorner(1)?.id, remote.id);
        }
      }
    });

    test('remote state restores this client’s local seat color mapping', () {
      final selected = _playersWithSelections(
        [LudoColor.red, LudoColor.red, LudoColor.red, LudoColor.red],
      );
      final sender = _startClient(
        localPlayerId: 'player-a',
        roomPlayers: selected,
      );
      final receiver = _startClient(
        localPlayerId: 'player-b',
        roomPlayers: selected,
      );
      addTearDown(sender.dispose);
      addTearDown(receiver.dispose);

      receiver.applyRemoteGameState(
        sender.toOnlineWireJson(sender.currentState),
        force: true,
      );

      final local = receiver.currentState.players
          .firstWhere((player) => player.id == 'player-b');
      expect(local.selectedColor, LudoColor.red);
      expect(local.displayColor, LudoColor.red);
      expect(
        receiver.currentState.players.map((player) => player.displayColor),
        [LudoColor.blue, LudoColor.red, LudoColor.green, LudoColor.yellow],
      );
      final layout = PlayerBoardPositioning.forGame(
        receiver.currentState,
        localPlayerId: receiver.onlineLocalPlayerId,
      );
      expect(layout.playerAtCorner(3)?.id, 'player-b');
      expect(layout.playerAtCorner(0)?.displayColor, LudoColor.green);
      expect(layout.playerAtCorner(1)?.displayColor, LudoColor.yellow);
      expect(layout.playerAtCorner(2)?.displayColor, LudoColor.blue);
    });

    test('two-player seat colors are independent of remote selection', () {
      for (final localColor in LudoColor.values) {
        for (final remoteColor in LudoColor.values) {
          final players = _playersWithSelections([localColor, remoteColor]);
          for (final localIndex in [0, 1]) {
            final local = players[localIndex];
            final remote = players[1 - localIndex];
            final displayed = assignLocalDisplayColors(
              players,
              localPlayerId: local.id,
            );
            final localDisplay =
                displayed.firstWhere((player) => player.id == local.id);
            final remoteDisplay =
                displayed.firstWhere((player) => player.id == remote.id);
            final expectedRemoteColor = LudoColor.values[
                (local.selectedColor.index + 2) % LudoColor.values.length];

            expect(localDisplay.displayColor, local.selectedColor);
            expect(remoteDisplay.displayColor, expectedRemoteColor);
            expect(remoteDisplay.selectedColor, remote.selectedColor);
          }
        }
      }
    });

    test('four-player seat colors rotate from every local selection', () {
      final selectionCases = [
        [LudoColor.red, LudoColor.red, LudoColor.red, LudoColor.red],
        [LudoColor.red, LudoColor.red, LudoColor.green, LudoColor.green],
        [LudoColor.green, LudoColor.red, LudoColor.red, LudoColor.red],
        [LudoColor.yellow, LudoColor.blue, LudoColor.green, LudoColor.red],
      ];

      for (final selections in selectionCases) {
        final players = _playersWithSelections(selections);
        for (var localIndex = 0; localIndex < players.length; localIndex++) {
          final local = players[localIndex];
          final displayed = assignLocalDisplayColors(
            players,
            localPlayerId: local.id,
          );

          for (var seatIndex = 0; seatIndex < players.length; seatIndex++) {
            final player = players[seatIndex];
            final clockwiseSeatOffset =
                (player.color.index - local.color.index) %
                    LudoColor.values.length;
            final expectedColor = LudoColor.values[
                (local.selectedColor.index + clockwiseSeatOffset) %
                    LudoColor.values.length];
            expect(
              displayed
                  .firstWhere((candidate) => candidate.id == player.id)
                  .displayColor,
              expectedColor,
            );
          }

          final layout = PlayerBoardPositioning.forGame(
            GameState(players: players, localPlayerId: local.id),
          );
          expect(layout.playerAtCorner(3)?.id, local.id);
        }
      }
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
        [LudoColor.green, LudoColor.yellow, LudoColor.blue, LudoColor.red],
      );
    });

    test('four different selections remain unique in their assigned seats', () {
      _expectFourPlayerDisplayColors(
        [LudoColor.yellow, LudoColor.blue, LudoColor.green, LudoColor.red],
        [LudoColor.yellow, LudoColor.blue, LudoColor.red, LudoColor.green],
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
