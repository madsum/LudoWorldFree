import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/features/game/domain/models/game_state.dart';
import 'package:mobile/features/game/domain/models/ludo_color.dart';
import 'package:mobile/features/game/domain/models/player_model.dart';
import 'package:mobile/features/game/presentation/widgets/player_info_card.dart';

void main() {
  testWidgets('shared die keeps animating while the roll is pending',
      (tester) async {
    final player = PlayerModel.initial(
      id: 'red',
      name: 'Red Player',
      color: LudoColor.red,
      isBot: false,
    );
    final gameState = GameState(
      players: [player],
      turnPhase: GameTurnPhase.animating,
      isDiceRolling: true,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SharedDiceButton(
            gameState: gameState,
            onRoll: () {},
          ),
        ),
      ),
    );

    await tester.pump(const Duration(milliseconds: 700));

    expect(tester.binding.transientCallbackCount, greaterThan(0));
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
