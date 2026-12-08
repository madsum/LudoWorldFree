import '../domain/models/player_model.dart';

List<PlayerModel> bellAlertTargets({
  required List<PlayerModel> players,
  required String? localPlayerId,
  Set<String> disconnectedPlayerIds = const <String>{},
}) =>
    players
        .where((player) =>
            !player.isBot &&
            !player.isEliminated &&
            player.id != localPlayerId &&
            !disconnectedPlayerIds.contains(player.id))
        .toList(growable: false);
