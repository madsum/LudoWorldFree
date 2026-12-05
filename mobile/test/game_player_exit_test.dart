import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/features/game/domain/game_engine.dart';
import 'package:mobile/features/game/domain/models/game_mode.dart';
import 'package:mobile/features/game/domain/models/ludo_color.dart';
import 'package:mobile/features/game/domain/models/player_model.dart';
import 'package:mobile/features/game/presentation/controllers/game_controller.dart';

List<PlayerModel> _players(int count) => List.generate(
      count,
      (index) => PlayerModel.initial(
        id: 'player-$index',
        name: 'Player $index',
        color: LudoColor.values[index],
        isBot: false,
      ),
      growable: false,
    );

void main() {
  test('two-player exit awards the remaining player and ends once', () {
    final notifier = GameNotifier();
    addTearDown(notifier.dispose);
    notifier.startNewGame(players: _players(2), gameMode: GameMode.firstKill);

    expect(notifier.forfeitHumanPlayer(), isTrue);

    final state = notifier.currentState;
    expect(state.isGameOver, isTrue);
    expect(state.isExitForfeit, isTrue);
    expect(state.winnerIds, ['player-1']);
    expect(state.currentPlayer.id, 'player-1');
    expect(state.players.first.isEliminated, isTrue);
    expect(state.players.first.pawns, hasLength(4));
    expect(notifier.forfeitPlayer('player-0'), isFalse);
  });

  test('two-player exit by the second seat awards the first player', () {
    final notifier = GameNotifier();
    addTearDown(notifier.dispose);
    notifier.startNewGame(players: _players(2));

    expect(notifier.forfeitPlayer('player-1'), isTrue);
    expect(notifier.currentState.isGameOver, isTrue);
    expect(notifier.currentState.winnerIds, ['player-0']);
    expect(notifier.currentState.players.last.isEliminated, isTrue);
  });

  test(
      'four-player exit removes the active player and continues in color order',
      () {
    final notifier = GameNotifier();
    addTearDown(notifier.dispose);
    notifier.startNewGame(players: _players(4));

    expect(notifier.forfeitPlayer('player-0'), isTrue);

    final state = notifier.currentState;
    expect(state.isGameOver, isFalse);
    expect(state.winnerIds, isEmpty);
    expect(state.players.first.isEliminated, isTrue);
    expect(state.currentPlayer.id, 'player-1');
    expect(state.players.map((player) => player.id), [
      'player-0',
      'player-1',
      'player-2',
      'player-3',
    ]);
    expect(state.players.map((player) => player.color), LudoColor.values);
  });

  test(
      'four-player non-active exits preserve the current turn; final exit wins',
      () {
    final notifier = GameNotifier();
    addTearDown(notifier.dispose);
    notifier.startNewGame(players: _players(4));

    expect(notifier.forfeitPlayer('player-2'), isTrue);
    expect(notifier.currentState.currentPlayer.id, 'player-0');
    expect(notifier.currentState.isGameOver, isFalse);

    expect(notifier.forfeitPlayer('player-1'), isTrue);
    expect(notifier.currentState.currentPlayer.id, 'player-0');
    expect(notifier.currentState.isGameOver, isFalse);

    expect(notifier.forfeitPlayer('player-3'), isTrue);
    expect(notifier.currentState.isGameOver, isTrue);
    expect(notifier.currentState.winnerIds, ['player-0']);
    expect(notifier.currentState.isExitForfeit, isTrue);
  });

  test('each four-player seat can exit without ending the match', () {
    for (var exitingIndex = 0; exitingIndex < 4; exitingIndex++) {
      final notifier = GameNotifier();
      notifier.startNewGame(players: _players(4));

      expect(notifier.forfeitPlayer('player-$exitingIndex'), isTrue);
      expect(notifier.currentState.isGameOver, isFalse);
      expect(notifier.currentState.players[exitingIndex].isEliminated, isTrue);
      expect(notifier.currentState.players[exitingIndex].pawns, hasLength(4));
      notifier.dispose();
    }
  });

  test('exit status and player slots survive online state serialization', () {
    final notifier = GameNotifier();
    addTearDown(notifier.dispose);
    final players = _players(4);
    notifier.configureOnlineMatch(
      roomId: 'room',
      playerId: players.first.id,
      requestDiceRoll: (_) async => 4,
    );
    notifier.startNewGame(players: players);
    notifier.forfeitPlayer('player-0');

    final restored = GameNotifier();
    addTearDown(restored.dispose);
    restored.configureOnlineMatch(
      roomId: 'room',
      playerId: players[1].id,
      requestDiceRoll: (_) async => 4,
    );
    restored.applyRemoteGameState(notifier.toOnlineWireJson(notifier.state),
        force: true);

    expect(restored.currentState.players.first.isEliminated, isTrue);
    expect(restored.currentState.players.first.pawns, hasLength(4));
    expect(restored.currentState.currentPlayer.id, 'player-1');
  });

  test('exiting during pawn selection cancels the pending move and advances',
      () {
    final notifier = GameNotifier();
    addTearDown(notifier.dispose);
    final players = _players(4);
    notifier.configureOnlineMatch(
      roomId: 'room',
      playerId: players.first.id,
      requestDiceRoll: (_) async => 6,
    );
    notifier.startNewGame(players: players);
    final selectingState = notifier.toOnlineWireJson(notifier.currentState)
      ..['turnPhase'] = 'selectPawn'
      ..['diceValue'] = 6
      ..['movablePawns'] = [
        {'id': 0, 'color': 'red'},
      ];
    notifier.applyRemoteGameState(selectingState, force: true);
    expect(notifier.currentState.legalMovablePawns, isNotEmpty);

    expect(notifier.forfeitPlayer('player-0'), isTrue);
    expect(notifier.currentState.currentPlayer.id, 'player-1');
    expect(notifier.currentState.turnPhase.name, 'rollDice');
    expect(notifier.currentState.players.first.isEliminated, isTrue);
  });

  test('exiting while the die is rolling invalidates the pending roll',
      () async {
    final notifier = GameNotifier();
    addTearDown(notifier.dispose);
    notifier.startNewGame(players: _players(4));

    final roll = notifier.rollDice();
    expect(notifier.currentState.isDiceRolling, isTrue);
    expect(notifier.forfeitPlayer('player-0'), isTrue);
    await roll;

    expect(notifier.currentState.currentPlayer.id, 'player-1');
    expect(notifier.currentState.isDiceRolling, isFalse);
    expect(notifier.currentState.playerDiceValues, isEmpty);
  });

  test('eliminated pawns are ignored as capture targets', () {
    final players = _players(2);
    final exitedOpponent = players[1].copyWith(
      isEliminated: true,
      pawns: players[1]
          .pawns
          .map((pawn) => pawn.copyWith(stepCount: 4))
          .toList(growable: false),
    );

    expect(
      GameEngine.findCapturableOpponentPawn(
        players: [players.first, exitedOpponent],
        currentPlayerColor: players.first.color,
        targetStep: 4,
      ),
      isNull,
    );
  });
}
