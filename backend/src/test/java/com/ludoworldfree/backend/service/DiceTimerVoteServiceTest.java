package com.ludoworldfree.backend.service;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNull;

import java.util.List;
import java.util.UUID;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.Test;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.jdbc.datasource.embedded.EmbeddedDatabase;
import org.springframework.jdbc.datasource.embedded.EmbeddedDatabaseBuilder;
import org.springframework.jdbc.datasource.embedded.EmbeddedDatabaseType;

class DiceTimerVoteServiceTest {
    private static final String ROOM = "timer-vote-room";
    private static final UUID REQUESTER = UUID.fromString("00000000-0000-0000-0000-000000000001");
    private static final UUID VOTER_A = UUID.fromString("00000000-0000-0000-0000-000000000002");
    private static final UUID VOTER_B = UUID.fromString("00000000-0000-0000-0000-000000000003");
    private static final UUID VOTER_C = UUID.fromString("00000000-0000-0000-0000-000000000004");

    private EmbeddedDatabase database;
    private JdbcTemplate jdbc;
    private DiceTimerVoteService service;

    @BeforeEach
    void setUp() {
        database = new EmbeddedDatabaseBuilder()
                .setName("timer-vote-test-" + UUID.randomUUID())
                .setType(EmbeddedDatabaseType.H2)
                .build();
        jdbc = new JdbcTemplate(database);
        jdbc.execute("CREATE TABLE online_match_rooms (room_id VARCHAR(64) PRIMARY KEY)");
        jdbc.update("INSERT INTO online_match_rooms (room_id) VALUES (?)", ROOM);
        jdbc.execute("CREATE TABLE online_match_timer_vote_sessions ("
                + "room_id VARCHAR(64) PRIMARY KEY, request_id UUID NOT NULL, "
                + "requester_id UUID NOT NULL, eligible_voter_ids TEXT NOT NULL, "
                + "expires_at BIGINT NOT NULL, status VARCHAR(16) NOT NULL, "
                + "approve_count INTEGER NOT NULL DEFAULT 0, deny_count INTEGER NOT NULL DEFAULT 0)");
        jdbc.execute("CREATE TABLE online_match_timer_votes ("
                + "room_id VARCHAR(64) NOT NULL, request_id UUID NOT NULL, "
                + "voter_id UUID NOT NULL, accepted BOOLEAN NOT NULL, "
                + "PRIMARY KEY (room_id, request_id, voter_id))");
        service = new DiceTimerVoteService(jdbc);
    }

    @AfterEach
    void tearDown() {
        database.shutdown();
    }

    @Test
    void threePlayerElectorateApprovesOnTwoApprovals() {
        UUID requestId = startFourPlayerVote();

        DiceTimerVoteService.VoteUpdate first = service.vote(ROOM, requestId, VOTER_A, true);
        assertEquals("PENDING", first.status());
        assertEquals(1, first.approveCount());
        assertEquals("APPROVED", service.vote(ROOM, requestId, VOTER_B, true).status());
        assertNull(service.vote(ROOM, requestId, VOTER_C, false));
    }

    @Test
    void unanimousApprovalFinalizesAsApproved() {
        UUID requestId = startFourPlayerVote();

        assertEquals("PENDING", service.vote(ROOM, requestId, VOTER_A, true).status());
        assertEquals("APPROVED", service.vote(ROOM, requestId, VOTER_B, true).status());
        assertNull(service.vote(ROOM, requestId, VOTER_C, true));
    }

    @Test
    void threePlayerElectorateRejectsWhenTwoPlayersDeny() {
        UUID requestId = startFourPlayerVote();

        assertEquals("PENDING", service.vote(ROOM, requestId, VOTER_A, true).status());
        assertEquals("PENDING", service.vote(ROOM, requestId, VOTER_B, false).status());
        DiceTimerVoteService.VoteUpdate result = service.vote(ROOM, requestId, VOTER_C, false);
        assertEquals("REJECTED", result.status());
        assertEquals(1, result.approveCount());
        assertEquals(2, result.denyCount());
    }

    @Test
    void unanimousDenialFinalizesAsRejected() {
        UUID requestId = startFourPlayerVote();

        assertEquals("PENDING", service.vote(ROOM, requestId, VOTER_A, false).status());
        assertEquals("REJECTED", service.vote(ROOM, requestId, VOTER_B, false).status());
        assertNull(service.vote(ROOM, requestId, VOTER_C, false));
    }

    @Test
    void requesterAndRepeatVotesAreNotCounted() {
        UUID requestId = startFourPlayerVote();

        assertNull(service.vote(ROOM, requestId, REQUESTER, true));
        assertEquals("PENDING", service.vote(ROOM, requestId, VOTER_A, true).status());
        assertNull(service.vote(ROOM, requestId, VOTER_A, false));
        assertEquals("PENDING", service.vote(ROOM, requestId, VOTER_B, false).status());
    }

    @Test
    void twoPlayerVoteDecidesImmediatelyAndRejectedSessionCanBeRetried() {
        UUID firstRequest = UUID.randomUUID();
        service.start(ROOM, REQUESTER, List.of(VOTER_A), firstRequest,
                System.currentTimeMillis() + 60_000);
        assertEquals("REJECTED", service.vote(ROOM, firstRequest, VOTER_A, false).status());

        UUID secondRequest = UUID.randomUUID();
        service.start(ROOM, REQUESTER, List.of(VOTER_A), secondRequest,
                System.currentTimeMillis() + 60_000);
        assertEquals("APPROVED", service.vote(ROOM, secondRequest, VOTER_A, true).status());
        assertNull(service.vote(ROOM, secondRequest, VOTER_A, true));
    }

    @Test
    void activeSessionRejectsConflictingRequestUntilItCompletes() {
        startFourPlayerVote();
        assertNull(service.start(ROOM, VOTER_A, List.of(REQUESTER, VOTER_B, VOTER_C),
                UUID.randomUUID(), System.currentTimeMillis() + 60_000));
    }

    private UUID startFourPlayerVote() {
        UUID requestId = UUID.randomUUID();
        service.start(ROOM, REQUESTER, List.of(VOTER_A, VOTER_B, VOTER_C), requestId,
                System.currentTimeMillis() + 60_000);
        return requestId;
    }
}
