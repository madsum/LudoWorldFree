import '../domain/models/game_state.dart';
import '../domain/models/player_model.dart';

/// Maps logical players to device-local visual seats without changing game state.
class PlayerBoardPositioning {
  PlayerBoardPositioning._({
    required this.localPlayer,
    required this.quarterTurns,
    required this.playersByCorner,
  });

  /// Players ordered as top-left, top-right, bottom-right, bottom-left.
  final List<PlayerModel> playersByCorner;
  final PlayerModel? localPlayer;
  final int quarterTurns;

  factory PlayerBoardPositioning.forGame(
    GameState gameState, {
    String? localPlayerId,
  }) {
    final resolvedLocalId = localPlayerId ?? gameState.localPlayerId;
    final identifiedLocal = resolvedLocalId == null
        ? null
        : gameState.players
            .where((player) => player.id == resolvedLocalId)
            .firstOrNull;
    // Offline games have no account-backed local ID. The non-bot is the local
    // device player; in pass-and-play, player zero owns the device perspective.
    final local = identifiedLocal ??
        gameState.players.where((player) => !player.isBot).firstOrNull ??
        gameState.players.firstOrNull;
    final turns = local == null ? 0 : (3 - local.color.index) % 4;
    final corners = List<PlayerModel?>.filled(4, null);
    for (final player in gameState.players) {
      final corner = (player.color.index + turns) % 4;
      corners[corner] = player;
    }
    return PlayerBoardPositioning._(
      localPlayer: local,
      quarterTurns: turns,
      playersByCorner: corners.whereType<PlayerModel>().toList(growable: false),
    );
  }

  /// Looks up the player whose rotated home quadrant occupies [corner].
  PlayerModel? playerAtCorner(int corner) {
    final wanted = corner % 4;
    for (final player in playersByCorner) {
      if ((player.color.index + quarterTurns) % 4 == wanted) return player;
    }
    return null;
  }

  List<PlayerModel> get twoPlayerOrder {
    final local = localPlayer;
    if (local == null) return playersByCorner;
    return [
      local,
      ...playersByCorner.where((player) => player.id != local.id),
    ];
  }
}
