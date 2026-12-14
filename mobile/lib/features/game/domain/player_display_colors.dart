import 'models/ludo_color.dart';
import 'models/player_model.dart';

/// Device-local visual mapping anchored to the local player's selected color.
///
/// [PlayerModel.color] is the stable logical lane used by game rules and wire
/// events. [PlayerModel.selectedColor] is the player's lobby choice. A player's
/// displayed color is derived from their logical lane's clockwise offset from
/// the local player's lane, so each device can rotate the board independently
/// while preserving the same player identities and turn state.
class PlayerDisplayColorMapping {
  const PlayerDisplayColorMapping._();

  static int quarterTurnsForLocalPlayer(PlayerModel? localPlayer) {
    if (localPlayer == null) return 0;
    return (3 - localPlayer.color.index) % LudoColor.values.length;
  }

  static LudoColor displayColorFor({
    required PlayerModel localPlayer,
    required PlayerModel player,
  }) =>
      displayColorForLane(
        localPlayer: localPlayer,
        laneColor: player.color,
      );

  /// Maps any logical lane, including lanes with no player in a short match,
  /// through the complete device-local color rotation.
  static LudoColor displayColorForLane({
    required PlayerModel localPlayer,
    required LudoColor laneColor,
  }) {
    final laneOffset =
        (laneColor.index - localPlayer.color.index) % LudoColor.values.length;
    return LudoColor.values[(localPlayer.selectedColor.index + laneOffset) %
        LudoColor.values.length];
  }
}

/// Assigns colors for this device's visuals without changing synchronized
/// selections, logical lanes, pawn ownership, or game rules.
List<PlayerModel> assignLocalDisplayColors(
  List<PlayerModel> players, {
  required String? localPlayerId,
}) {
  final localIndex = localPlayerId == null
      ? -1
      : players.indexWhere((player) => player.id == localPlayerId);
  if (localIndex < 0) return players;

  final localPlayer = players[localIndex];
  return players
      .map(
        (player) => player.copyWith(
          displayColor: PlayerDisplayColorMapping.displayColorFor(
            localPlayer: localPlayer,
            player: player,
          ),
        ),
      )
      .toList(growable: false);
}
