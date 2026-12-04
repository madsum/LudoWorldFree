import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/features/game/domain/models/game_mode.dart';
import 'package:mobile/features/game/domain/models/ludo_color.dart';
import 'package:mobile/features/game/domain/models/player_model.dart';
import 'package:mobile/features/game/presentation/controllers/game_controller.dart';

void main() {
  final scenarios = <({String type, int playerCount, int botCount})>[
    for (final type in ['Online', 'Friends', 'Friends Play'])
      for (final playerCount in [2, 4])
        (type: type, playerCount: playerCount, botCount: 0),
    for (final playerCount in [2, 4])
      (
        type: 'Vs Computer',
        playerCount: playerCount,
        botCount: playerCount - 1
      ),
  ];

  for (final scenario in scenarios) {
    for (final mode in GameMode.values) {
      test(
          'replays ${scenario.type} ${scenario.playerCount}-player ${mode.displayName} with the same configuration',
          () {
        final notifier = GameNotifier();
        addTearDown(notifier.dispose);
        final players = List.generate(
          scenario.playerCount,
          (index) => PlayerModel.initial(
            id: 'player-$index',
            name: 'Player $index',
            color: LudoColor.values[index],
            isBot: index > 0 && index <= scenario.botCount,
          ),
          growable: false,
        );
        final isOnline = scenario.botCount == 0;
        if (isOnline) {
          notifier.configureOnlineMatch(
            roomId: 'room-${scenario.type}',
            playerId: players.first.id,
            gameMode: mode,
            requestDiceRoll: (_) async => 6,
          );
        }

        notifier.startNewGame(players: players, gameMode: mode);
        final completedPlayers = notifier.currentState.players;
        notifier.replayCurrentGame();

        final replay = notifier.currentState;
        expect(replay.gameMode, mode);
        expect(replay.players, hasLength(scenario.playerCount));
        expect(replay.players.map((player) => player.id),
            completedPlayers.map((player) => player.id));
        expect(replay.players.map((player) => player.color),
            completedPlayers.map((player) => player.color));
        expect(replay.players.map((player) => player.isBot),
            completedPlayers.map((player) => player.isBot));
        expect(notifier.isOnlineMode, isOnline);
        if (isOnline) {
          expect(replay.localPlayerId, players.first.id);
        }
        if (mode == GameMode.firstKill) {
          for (final player in replay.players) {
            expect(player.pawns.take(2).every((pawn) => pawn.stepCount == 0),
                isTrue);
            expect(player.pawns.skip(2).every((pawn) => pawn.stepCount == -1),
                isTrue);
          }
        } else {
          expect(
            replay.players.every(
                (player) => player.pawns.every((pawn) => pawn.stepCount == -1)),
            isTrue,
          );
        }
      });
    }
  }
}
