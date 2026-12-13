import 'models/ludo_color.dart';
import 'models/player_model.dart';

/// Assigns colors for this device's visuals without changing synchronized
/// selections or the unique board-lane colors used by game rules.
List<PlayerModel> assignLocalDisplayColors(
  List<PlayerModel> players, {
  required String? localPlayerId,
}) {
  final localIndex = localPlayerId == null
      ? -1
      : players.indexWhere((player) => player.id == localPlayerId);
  if (localIndex < 0) return players;

  final localPlayer = players[localIndex];
  final usedColors = <LudoColor>{localPlayer.selectedColor};
  final result = List<PlayerModel>.of(players);
  result[localIndex] = localPlayer.copyWith(
    displayColor: localPlayer.selectedColor,
  );

  final quarterTurns = (3 - localPlayer.color.index) % LudoColor.values.length;
  final remotePlayers = players
      .where((player) => player.id != localPlayerId)
      .toList(growable: false)
    ..sort((first, second) {
      final firstCorner =
          (first.color.index + quarterTurns) % LudoColor.values.length;
      final secondCorner =
          (second.color.index + quarterTurns) % LudoColor.values.length;
      final seatOrder = firstCorner.compareTo(secondCorner);
      return seatOrder != 0 ? seatOrder : first.id.compareTo(second.id);
    });

  LudoColor nextUnusedColor() {
    for (var offset = 1; offset <= LudoColor.values.length; offset++) {
      final candidate = LudoColor.values[
          (localPlayer.selectedColor.index + offset) % LudoColor.values.length];
      if (!usedColors.contains(candidate)) return candidate;
    }
    return localPlayer.selectedColor;
  }

  for (final player in remotePlayers) {
    var displayColor = player.selectedColor;
    if (usedColors.contains(displayColor)) {
      if (players.length == 2) {
        final oppositeColor = LudoColor.values[
            (localPlayer.selectedColor.index + 2) % LudoColor.values.length];
        displayColor = usedColors.contains(oppositeColor)
            ? nextUnusedColor()
            : oppositeColor;
      } else {
        displayColor = nextUnusedColor();
      }
    }
    usedColors.add(displayColor);
    final playerIndex =
        result.indexWhere((candidate) => candidate.id == player.id);
    result[playerIndex] = player.copyWith(displayColor: displayColor);
  }
  return result;
}
