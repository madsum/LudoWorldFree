import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/features/game/domain/models/game_state.dart';
import 'package:mobile/features/game/domain/models/ludo_color.dart';
import 'package:mobile/features/game/domain/models/player_model.dart';
import 'package:mobile/features/game/presentation/controllers/game_controller.dart';

void main() {
  test('four-player seat can roll again after a six brings a pawn out',
      () async {
    final players = List.generate(
      4,
      (index) => PlayerModel.initial(
        id: 'player-$index',
        name: 'Player $index',
        color: LudoColor.values[index],
        isBot: false,
      ),
    );
    final notifier = GameNotifier();
    addTearDown(notifier.dispose);
    var rollCount = 0;
    notifier.configureOnlineMatch(
      roomId: 'four-player-room',
      playerId: 'player-0',
      requestDiceRoll: (_) async => ++rollCount == 1 ? 6 : 4,
    );
    notifier.startNewGame(players: players);

    await notifier.rollDice();
    expect(notifier.state.turnPhase, GameTurnPhase.selectPawn);
    expect(notifier.state.legalMovablePawns, isNotEmpty);

    await notifier.movePawn(notifier.state.legalMovablePawns.first);
    expect(notifier.state.currentPlayer.id, 'player-0');
    expect(notifier.state.turnPhase, GameTurnPhase.rollDice);
    expect(notifier.state.rollOpportunityId, 2);

    await notifier.rollDice();
    expect(rollCount, 2);
    expect(notifier.state.currentPlayer.id, 'player-1');
  });
}
