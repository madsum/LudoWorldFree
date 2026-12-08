package com.ludoworldfree.backend.service;

import java.util.Arrays;
import java.util.List;
import java.util.UUID;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.jdbc.core.ResultSetExtractor;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

/** Durable, room-serialized voting state for turning off an online match timer. */
@Service
public class DiceTimerVoteService {
    private final JdbcTemplate jdbc;

    public DiceTimerVoteService(JdbcTemplate jdbc) {
        this.jdbc = jdbc;
    }

    @Transactional
    public VoteUpdate start(String roomId, UUID requesterId, List<UUID> eligibleVoterIds,
                            UUID requestId, long expiresAt) {
        if (eligibleVoterIds == null || eligibleVoterIds.isEmpty()) return null;
        lockRoom(roomId);
        Session current = readSession(roomId);
        long now = System.currentTimeMillis();
        if (current != null && "APPROVED".equals(current.status())) return null;
        if (current != null && "PENDING".equals(current.status())
                && current.expiresAt() > now) return null;

        jdbc.update("DELETE FROM online_match_timer_votes WHERE room_id = ?", roomId);
        String voterIds = String.join(",", eligibleVoterIds.stream()
                .filter(id -> !id.equals(requesterId)).distinct().map(UUID::toString).toList());
        if (voterIds.isEmpty()) return null;
        if (current == null) {
            jdbc.update("INSERT INTO online_match_timer_vote_sessions "
                            + "(room_id, request_id, requester_id, eligible_voter_ids, expires_at, "
                            + "status, approve_count, deny_count) VALUES (?, ?, ?, ?, ?, 'PENDING', 0, 0)",
                    roomId, requestId, requesterId, voterIds, expiresAt);
        } else {
            jdbc.update("UPDATE online_match_timer_vote_sessions SET request_id = ?, "
                            + "requester_id = ?, eligible_voter_ids = ?, expires_at = ?, "
                            + "status = 'PENDING', approve_count = 0, deny_count = 0 "
                            + "WHERE room_id = ?",
                    requestId, requesterId, voterIds, expiresAt, roomId);
        }
        return new VoteUpdate(requestId, requesterId, "PENDING", 0, 0,
                voterIds(voterIds).size(), null);
    }

    @Transactional
    public VoteUpdate vote(String roomId, UUID requestId, UUID voterId, boolean approve) {
        lockRoom(roomId);
        Session session = readSession(roomId);
        if (session == null || !session.requestId().equals(requestId)
                || !"PENDING".equals(session.status())
                || session.expiresAt() <= System.currentTimeMillis()
                || session.requesterId().equals(voterId)
                || !voterIds(session.eligibleVoterIds()).contains(voterId)) return null;
        Integer priorVote = jdbc.query(
                "SELECT 1 FROM online_match_timer_votes "
                        + "WHERE room_id = ? AND request_id = ? AND voter_id = ?",
                rs -> rs.next() ? 1 : null, roomId, requestId, voterId);
        if (priorVote != null) return null;

        jdbc.update("INSERT INTO online_match_timer_votes "
                        + "(room_id, request_id, voter_id, accepted) VALUES (?, ?, ?, ?)",
                roomId, requestId, voterId, approve);
        int approvals = jdbc.queryForObject("SELECT COUNT(*) FROM online_match_timer_votes "
                        + "WHERE room_id = ? AND request_id = ? AND accepted = TRUE",
                Integer.class, roomId, requestId);
        int denials = jdbc.queryForObject("SELECT COUNT(*) FROM online_match_timer_votes "
                        + "WHERE room_id = ? AND request_id = ? AND accepted = FALSE",
                Integer.class, roomId, requestId);
        int voters = voterIds(session.eligibleVoterIds()).size();
        int majority = voters / 2 + 1;
        String status = approvals >= majority ? "APPROVED"
                : denials >= voters - majority + 1 ? "REJECTED" : "PENDING";
        jdbc.update("UPDATE online_match_timer_vote_sessions SET status = ?, "
                        + "approve_count = ?, deny_count = ? WHERE room_id = ? AND request_id = ?",
                status, approvals, denials, roomId, requestId);
        return new VoteUpdate(requestId, session.requesterId(), status,
                approvals, denials, voters, voterId);
    }

    private void lockRoom(String roomId) {
        Boolean locked = jdbc.query(
                "SELECT room_id FROM online_match_rooms WHERE room_id = ? FOR UPDATE",
                (ResultSetExtractor<Boolean>) rs -> rs.next(), roomId);
        if (!Boolean.TRUE.equals(locked)) {
            throw new IllegalStateException("The timer vote room no longer exists.");
        }
    }

    private Session readSession(String roomId) {
        List<Session> sessions = jdbc.query("SELECT request_id, requester_id, "
                        + "eligible_voter_ids, expires_at, status "
                        + "FROM online_match_timer_vote_sessions WHERE room_id = ? FOR UPDATE",
                (rs, row) -> new Session(
                        rs.getObject("request_id", UUID.class),
                        rs.getObject("requester_id", UUID.class),
                        rs.getString("eligible_voter_ids"), rs.getLong("expires_at"),
                        rs.getString("status")), roomId);
        return sessions.isEmpty() ? null : sessions.getFirst();
    }

    private static List<UUID> voterIds(String value) {
        if (value == null || value.isBlank()) return List.of();
        return Arrays.stream(value.split(",")).map(UUID::fromString).toList();
    }

    private record Session(UUID requestId, UUID requesterId, String eligibleVoterIds,
                           long expiresAt, String status) {}

    public record VoteUpdate(UUID requestId, UUID requesterId, String status,
                             int approveCount, int denyCount, int voterCount,
                             UUID voterId) {}
}
