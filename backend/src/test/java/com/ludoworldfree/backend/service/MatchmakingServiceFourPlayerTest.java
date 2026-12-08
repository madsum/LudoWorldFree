package com.ludoworldfree.backend.service;

import com.fasterxml.jackson.databind.ObjectMapper;
import com.ludoworldfree.backend.model.MatchmakingTicket;
import com.ludoworldfree.backend.model.OnlineMatchRoom;
import com.ludoworldfree.backend.repository.GoldTransactionRepository;
import com.ludoworldfree.backend.repository.MatchmakingTicketRepository;
import com.ludoworldfree.backend.repository.OnlineMatchRoomRepository;
import com.ludoworldfree.backend.repository.OnlineMatchStateEventRepository;
import com.ludoworldfree.backend.repository.PlayerWalletRepository;
import org.junit.jupiter.api.Test;
import org.springframework.jdbc.core.JdbcTemplate;

import java.util.List;
import java.util.Map;
import java.util.UUID;
import com.fasterxml.jackson.databind.JsonNode;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.when;

class MatchmakingServiceFourPlayerTest {
    @Test
    void fourPlayerRoomDoesNotBecomeReadyUntilTheFourthPlayerConnects() {
        List<UUID> ids = List.of(UUID.randomUUID(), UUID.randomUUID(),
                UUID.randomUUID(), UUID.randomUUID());
        List<String> colors = List.of("red", "green", "yellow", "blue");
        List<MatchmakingTicket> tickets = java.util.stream.IntStream.range(0, 4)
                .mapToObj(index -> new MatchmakingTicket(ids.get(index), "Player " + index,
                        null, "World", "🌐", 250, 4, colors.get(index),
                        "session-" + index))
                .toList();
        OnlineMatchRoom room = new OnlineMatchRoom("room", tickets, 250);

        ids.subList(0, 3).forEach(room::connect);
        assertEquals(OnlineMatchRoom.Status.MATCHED, room.getStatus());

        room.connect(ids.get(3));
        assertEquals(OnlineMatchRoom.Status.READY, room.getStatus());
    }

    @Test
    void fourPlayerRoomStartsWithFourUniquePlayersAndKeepsBoardWhenOneLeaves() {
        List<UUID> ids = List.of(UUID.randomUUID(), UUID.randomUUID(),
                UUID.randomUUID(), UUID.randomUUID());
        List<String> colors = List.of("red", "green", "yellow", "blue");
        List<MatchmakingTicket> tickets = java.util.stream.IntStream.range(0, 4)
                .mapToObj(index -> new MatchmakingTicket(ids.get(index), "Player " + index,
                        null, "World", "🌐", 250, 4, colors.get(index),
                        "session-" + index))
                .toList();
        OnlineMatchRoom room = new OnlineMatchRoom("room", tickets, 250);
        ids.forEach(room::connect);
        String initialState = "{\"players\":[]}";
        room.recordState(ids.getFirst(), ids.getFirst(), initialState);

        OnlineMatchRoomRepository rooms = mock(OnlineMatchRoomRepository.class);
        when(rooms.findForUpdate("room")).thenReturn(java.util.Optional.of(room));
        when(rooms.save(room)).thenReturn(room);
        MatchmakingService service = new MatchmakingService(
                mock(MatchmakingTicketRepository.class), rooms,
                mock(OnlineMatchStateEventRepository.class),
                mock(PlayerWalletRepository.class), mock(GoldTransactionRepository.class),
                new ObjectMapper(), mock(JdbcTemplate.class));

        MatchmakingService.RoomSnapshot snapshot = service.forfeitPlayerLeaving("room", ids.get(2));

        assertEquals(4, snapshot.playerIds().size());
        assertEquals(OnlineMatchRoom.Status.READY, snapshot.status());
        assertFalse(snapshot.isConnected(ids.get(2)));
        assertEquals(List.of(ids.get(2)), snapshot.leftPlayerIds());
        assertTrue(snapshot.connectedPlayerIds().containsAll(List.of(ids.get(0), ids.get(1), ids.get(3))));
        assertEquals(1, snapshot.stateRevision());
        assertEquals(initialState, snapshot.latestStateJson());
    }

    @Test
    void voluntaryExitPublishesEliminationAndSkipsTheLeavingTurn() throws Exception {
        List<UUID> ids = List.of(UUID.randomUUID(), UUID.randomUUID(),
                UUID.randomUUID(), UUID.randomUUID());
        List<String> colors = List.of("red", "green", "yellow", "blue");
        List<MatchmakingTicket> tickets = java.util.stream.IntStream.range(0, 4)
                .mapToObj(index -> new MatchmakingTicket(ids.get(index), "Player " + index,
                        null, "World", "🌐", 250, 4, colors.get(index),
                        "session-" + index))
                .toList();
        OnlineMatchRoom room = new OnlineMatchRoom("room", tickets, 250);
        ids.forEach(room::connect);
        ObjectMapper mapper = new ObjectMapper();
        List<Map<String, Object>> players = java.util.stream.IntStream.range(0, 4)
                .mapToObj(index -> Map.<String, Object>of(
                        "id", ids.get(index).toString(),
                        "name", "Player " + index,
                        "color", colors.get(index),
                        "isEliminated", false,
                        "pawns", java.util.stream.IntStream.range(0, 4)
                                .mapToObj(pawnId -> Map.of("id", pawnId,
                                        "color", colors.get(index), "stepCount", -1))
                                .toList()))
                .toList();
        String initialState = mapper.writeValueAsString(Map.of(
                "players", players,
                "currentTurnIndex", 2,
                "turnPhase", "rollDice",
                "isDiceRolling", false,
                "isGameOver", false,
                "rollOpportunityId", 1,
                "winnerIds", List.of()));
        room.recordState(ids.getFirst(), ids.get(2), initialState);

        OnlineMatchRoomRepository rooms = mock(OnlineMatchRoomRepository.class);
        when(rooms.findForUpdate("room")).thenReturn(java.util.Optional.of(room));
        when(rooms.save(room)).thenReturn(room);
        MatchmakingService service = new MatchmakingService(
                mock(MatchmakingTicketRepository.class), rooms,
                mock(OnlineMatchStateEventRepository.class),
                mock(PlayerWalletRepository.class), mock(GoldTransactionRepository.class),
                mapper, mock(JdbcTemplate.class));

        MatchmakingService.RoomSnapshot snapshot = service.forfeitPlayerLeaving("room", ids.get(2));
        JsonNode state = mapper.readTree(snapshot.latestStateJson());

        assertEquals(2, snapshot.stateRevision());
        assertTrue(state.path("players").get(2).path("isEliminated").asBoolean());
        assertEquals(3, state.path("currentTurnIndex").asInt());
        assertFalse(state.path("isGameOver").asBoolean());
        assertEquals(4, state.path("players").get(2).path("pawns").size());
        assertTrue(snapshot.leftPlayerIds().contains(ids.get(2)));
    }
}
