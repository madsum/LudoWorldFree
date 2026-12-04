import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/features/game/domain/models/ludo_color.dart';
import 'package:mobile/features/game/domain/models/player_model.dart';
import 'package:mobile/features/game/presentation/controllers/game_controller.dart';

List<PlayerModel> _players() => [
      PlayerModel.initial(
        id: 'red',
        name: 'Red Player',
        color: LudoColor.red,
        isBot: false,
      ),
      PlayerModel.initial(
        id: 'yellow',
        name: 'Yellow Player',
        color: LudoColor.yellow,
        isBot: false,
      ),
    ];

void main() {
  test('rapid manual dice taps roll once without a missed-turn strike',
      () async {
    final notifier = GameNotifier();
    addTearDown(notifier.dispose);
    notifier.startNewGame(players: _players());

    await Future.wait([
      notifier.rollDice(),
      notifier.rollDice(),
    ]);

    expect(notifier.state.players.first.missedTurns, 0);
    expect(notifier.state.playerDiceValues['red'], isNotNull);
  });

  test('five-second timeout records one strike and automatically rolls',
      () async {
    final notifier = GameNotifier();
    addTearDown(notifier.dispose);
    notifier.startNewGame(players: _players());

    await Future<void>.delayed(
      GameNotifier.turnDuration + const Duration(milliseconds: 800),
    );

    expect(notifier.state.players.first.missedTurns, 1);
    expect(notifier.state.players.last.missedTurns, 0);
    expect(notifier.state.playerDiceValues['red'], isNotNull);
  });

  test('stopping the timer prevents auto-roll and leaves manual rolls enabled',
      () async {
    final notifier = GameNotifier();
    addTearDown(notifier.dispose);
    notifier.startNewGame(players: _players());

    notifier.stopAutomaticRollTimer();
    expect(notifier.state.turnTimerDisabled, isTrue);
    expect(notifier.toOnlineWireJson(notifier.state)['turnTimerDisabled'], true);

    await Future<void>.delayed(
      GameNotifier.turnDuration + const Duration(milliseconds: 250),
    );

    expect(notifier.state.players.every((player) => player.missedTurns == 0),
        isTrue);
    expect(notifier.state.playerDiceValues, isEmpty);

    await notifier.rollDice();
    expect(notifier.state.playerDiceValues['red'], isNotNull);
    expect(notifier.state.turnTimerDisabled, isTrue);
  });

  test('stopping the timer does not interrupt a dice animation in progress',
      () async {
    final notifier = GameNotifier();
    addTearDown(notifier.dispose);
    notifier.startNewGame(players: _players());

    final roll = notifier.rollDice();
    expect(notifier.state.isDiceRolling, isTrue);
    notifier.stopAutomaticRollTimer();

    expect(notifier.state.isDiceRolling, isTrue);
    await roll;
    expect(notifier.state.playerDiceValues['red'], isNotNull);
    expect(notifier.state.turnTimerDisabled, isTrue);
  });

  test('pausing and resuming preserves the remaining turn time', () async {
    final notifier = GameNotifier();
    addTearDown(notifier.dispose);
    notifier.startNewGame(players: _players());

    await Future<void>.delayed(const Duration(milliseconds: 500));
    notifier.pauseTurnTimer();
    final remaining = notifier.state.turnTimerRemainingMilliseconds;
    expect(remaining, greaterThan(0));
    expect(remaining, lessThan(GameNotifier.turnDuration.inMilliseconds));

    await Future<void>.delayed(
      GameNotifier.turnDuration + const Duration(milliseconds: 100),
    );
    expect(notifier.state.players.first.missedTurns, 0);

    notifier.resumeTurnTimer();
    await Future<void>.delayed(Duration(milliseconds: remaining + 800));
    expect(notifier.state.players.first.missedTurns, 1);
  });
}
