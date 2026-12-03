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
import java.util.UUID;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.when;

class MatchmakingServiceFourPlayerTest {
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
}
