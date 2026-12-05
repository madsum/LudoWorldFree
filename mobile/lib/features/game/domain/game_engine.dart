import 'models/ludo_color.dart';
import 'models/pawn_model.dart';
import 'models/player_model.dart';

class GameEngine {
  GameEngine._();

  /// Colored entry stars are safe; their positions match the pawn entry tiles.
  static const Set<int> coloredEntrySafeTiles = {1, 14, 27, 40};

  /// Shared safe stars one track square forward from their previous locations:
  /// (6,2), (12,6), (8,12), and (2,8).
  static const Set<int> sharedSafeTiles = {9, 22, 35, 48};

  static const Set<int> safeGlobalTiles = {
    ...coloredEntrySafeTiles,
    ...sharedSafeTiles,
  };

  /// Calculates movable pawns for a player given current dice roll
  static List<PawnModel> getMovablePawns(PlayerModel player, int diceValue) {
    final movable = <PawnModel>[];

    for (final pawn in player.pawns) {
      if (isPawnMoveValid(pawn, diceValue) &&
          !wouldOverlapOwnPawn(player, pawn, diceValue)) {
        movable.add(pawn);
      }
    }

    return movable;
  }

  /// Lowers a roll by one when any legal move with that result would place a
  /// pawn on a square already occupied by one of the same player's pawns.
  static int adjustRollForOwnPawnOverlap(PlayerModel player, int diceValue) {
    if (diceValue <= 1) return diceValue;
    final wouldOverlap = player.pawns.any((pawn) =>
        isPawnMoveValid(pawn, diceValue) &&
        wouldOverlapOwnPawn(player, pawn, diceValue));
    return wouldOverlap ? diceValue - 1 : diceValue;
  }

  static bool wouldOverlapOwnPawn(
    PlayerModel player,
    PawnModel pawn,
    int diceValue,
  ) {
    if (!isPawnMoveValid(pawn, diceValue)) return false;
    final targetStep = pawn.isYard ? 0 : pawn.stepCount + diceValue;
    if (targetStep < 0 || targetStep > 55) return false;
    // Pawns may share a safe star, including their own entry star. This also
    // lets a pawn leave the yard on a six when another pawn occupies that star.
    if (targetStep <= 50) {
      final targetGlobalTile =
          (pawn.color.actualEntryTrackIndex + targetStep) % 52;
      if (safeGlobalTiles.contains(targetGlobalTile)) return false;
    }
    return player.pawns.any((other) =>
        other.id != pawn.id &&
        other.isOnBoard &&
        other.stepCount == targetStep);
  }

  /// Validates a move against the current pawn position and exact finish rule.
  static bool isPawnMoveValid(PawnModel pawn, int diceValue) {
    if (diceValue < 1 || diceValue > 6 || pawn.isFinished) return false;
    if (pawn.isYard) return diceValue == 6;
    if (pawn.stepCount < 0 || pawn.stepCount > 55) return false;

    // Steps 51..55 are the five inner squares; step 56 is the finish.
    return pawn.stepCount + diceValue <= 56;
  }

  /// Checks if landing on this tile results in capturing an opponent pawn
  static PawnModel? findCapturableOpponentPawn({
    required List<PlayerModel> players,
    required LudoColor currentPlayerColor,
    required int targetStep,
  }) {
    if (targetStep < 0 || targetStep > 50)
      return null; // Only main track allows capture

    final targetGlobalIndex =
        (currentPlayerColor.actualEntryTrackIndex + targetStep) % 52;

    // Safe / Star tiles do NOT allow captures
    if (safeGlobalTiles.contains(targetGlobalIndex)) return null;

    for (final player in players) {
      if (player.isEliminated || player.color == currentPlayerColor) continue;

      final opponentPawnsOnTile = player.pawns.where((p) {
        return !p.isYard &&
            !p.isFinished &&
            p.globalTileIndex == targetGlobalIndex;
      }).toList();

      // Can capture if there's exactly 1 opponent pawn on non-safe tile
      if (opponentPawnsOnTile.length == 1) {
        return opponentPawnsOnTile.first;
      }
    }

    return null;
  }

  /// Selects the best move for AI Bot using a heuristic scoring algorithm
  static PawnModel? selectBestBotMove({
    required List<PlayerModel> players,
    required PlayerModel botPlayer,
    required List<PawnModel> movablePawns,
    required int diceValue,
  }) {
    final legalPawns = movablePawns
        .where((pawn) => isPawnMoveValid(pawn, diceValue))
        .toList(growable: false);
    if (legalPawns.isEmpty) return null;
    if (legalPawns.length == 1) return legalPawns.first;

    PawnModel? bestPawn;
    int highestScore = -9999;

    for (final pawn in legalPawns) {
      int score = 0;
      final targetStep = pawn.isYard ? 0 : pawn.stepCount + diceValue;

      // 1. CAPTURE OPPONENT PAWN (Highest Priority +1000)
      final capturable = findCapturableOpponentPawn(
        players: players,
        currentPlayerColor: botPlayer.color,
        targetStep: targetStep,
      );
      if (capturable != null) score += 1000;

      // 2. ENTER HOME FINISH (+800)
      if (targetStep == 56) score += 800;

      // 3. RELEASE FROM YARD ON 6 (+500)
      if (pawn.isYard && diceValue == 6) score += 500;

      // 4. ENTER HOME STRETCH SAFETY (+300)
      if (targetStep >= 51 && targetStep <= 55) score += 300;

      // 5. LAND ON SAFE / STAR TILE (+200)
      if (targetStep <= 50) {
        final globalIdx =
            (botPlayer.color.actualEntryTrackIndex + targetStep) % 52;
        if (safeGlobalTiles.contains(globalIdx)) score += 200;
      }

      // 6. ADVANCE LEADING PAWN (+stepCount)
      score += targetStep;

      if (score > highestScore) {
        highestScore = score;
        bestPawn = pawn;
      }
    }

    return bestPawn ?? legalPawns.first;
  }
}
