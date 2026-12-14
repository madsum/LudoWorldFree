import '../domain/models/game_state.dart';
import '../domain/models/player_model.dart';
import '../domain/player_display_colors.dart';

/// Maps logical players to device-local visual seats without changing game state.
class PlayerBoardPositioning {
  PlayerBoardPositioning._({
    required this.localPlayer,
    required this.quarterTurns,
    required this.playersByCorner,
    required List<PlayerModel?> playersBySeat,
  }) : _playersBySeat = playersBySeat;

  /// Players in visual corner order, with empty corners omitted.
  final List<PlayerModel> playersByCorner;
  final PlayerModel? localPlayer;
  final int quarterTurns;
  final List<PlayerModel?> _playersBySeat;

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
    final turns = PlayerDisplayColorMapping.quarterTurnsForLocalPlayer(local);
    final corners = List<PlayerModel?>.filled(4, null);
    if (gameState.players.length == 2 &&
        local != null &&
        resolvedLocalId != null) {
      // Keep the remote player opposite the local seat in online two-player
      // games.
      final remote = gameState.players
          .where((player) => player.id != local.id)
          .firstOrNull;
      corners[3] = local;
      if (remote != null) corners[1] = remote;
    } else {
      for (final player in gameState.players) {
        final corner = (player.color.index + turns) % 4;
        corners[corner] = player;
      }
    }
    return PlayerBoardPositioning._(
      localPlayer: local,
      quarterTurns: turns,
      playersByCorner: corners.whereType<PlayerModel>().toList(growable: false),
      playersBySeat: List<PlayerModel?>.unmodifiable(corners),
    );
  }

  /// Looks up the player whose rotated home quadrant occupies [corner].
  PlayerModel? playerAtCorner(int corner) {
    final wanted = corner % 4;
    return _playersBySeat[wanted];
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
