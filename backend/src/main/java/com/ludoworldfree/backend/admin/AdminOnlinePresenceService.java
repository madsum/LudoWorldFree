package com.ludoworldfree.backend.admin;

import java.time.Duration;
import java.util.Map;
import java.util.concurrent.ConcurrentHashMap;
import org.springframework.dao.DuplicateKeyException;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.scheduling.annotation.Scheduled;
import org.springframework.stereotype.Service;

/** Shared, expiring connection leases used for online-player counts across instances. */
@Service
public class AdminOnlinePresenceService {
    private static final Duration LEASE = Duration.ofSeconds(60);
    private final JdbcTemplate jdbc;
    private final String instancePrefix = System.getenv().getOrDefault("K_REVISION", "local")
            + ":" + java.util.UUID.randomUUID() + ":";
    private final Map<String, String> localConnections = new ConcurrentHashMap<>();

    public AdminOnlinePresenceService(JdbcTemplate jdbc) {
        this.jdbc = jdbc;
    }

    public void connected(String sessionId, String playerId) {
        String key = instancePrefix + sessionId;
        localConnections.put(key, playerId);
        java.time.Instant now = java.time.Instant.now();
        java.sql.Timestamp timestamp = java.sql.Timestamp.from(now);
        jdbc.update("DELETE FROM ludo_admin_online_presence WHERE session_id=?", key);
        jdbc.update("INSERT INTO ludo_admin_online_presence "
                        + "(session_id,player_id,connected_at,last_seen_at,expires_at) VALUES (?,?,?,?,?)",
                key, playerId, timestamp, timestamp, java.sql.Timestamp.from(now.plus(LEASE)));
    }

    public void disconnected(String sessionId) {
        String key = instancePrefix + sessionId;
        localConnections.remove(key);
        jdbc.update("DELETE FROM ludo_admin_online_presence WHERE session_id=?", key);
    }

    /** Refreshes one app-level lease, independent of the admin WebSocket session. */
    public void heartbeat(String playerId) {
        String key = "client:" + playerId;
        java.time.Instant now = java.time.Instant.now();
        java.sql.Timestamp timestamp = java.sql.Timestamp.from(now);
        java.sql.Timestamp expiresAt = java.sql.Timestamp.from(now.plus(LEASE));
        jdbc.update("DELETE FROM ludo_admin_online_presence "
                + "WHERE session_id=? AND expires_at<=CURRENT_TIMESTAMP", key);
        int updated = jdbc.update("UPDATE ludo_admin_online_presence "
                        + "SET player_id=?,last_seen_at=?,expires_at=? WHERE session_id=?",
                playerId, timestamp, expiresAt, key);
        if (updated > 0) return;
        try {
            jdbc.update("INSERT INTO ludo_admin_online_presence "
                            + "(session_id,player_id,connected_at,last_seen_at,expires_at) VALUES (?,?,?,?,?)",
                    key, playerId, timestamp, timestamp, expiresAt);
        } catch (DuplicateKeyException concurrentHeartbeat) {
            jdbc.update("UPDATE ludo_admin_online_presence SET player_id=?,last_seen_at=?,expires_at=? "
                            + "WHERE session_id=?",
                    playerId, timestamp, expiresAt, key);
        }
    }

    public long onlinePlayerCount() {
        Long count = jdbc.queryForObject("SELECT COUNT(DISTINCT player_id) FROM ludo_admin_online_presence WHERE expires_at>CURRENT_TIMESTAMP", Long.class);
        return count == null ? 0 : count;
    }

    @Scheduled(fixedDelay = 20_000)
    public void refreshLeases() {
        java.time.Instant now = java.time.Instant.now();
        java.sql.Timestamp lastSeenAt = java.sql.Timestamp.from(now);
        java.sql.Timestamp expiresAt = java.sql.Timestamp.from(now.plus(LEASE));
        localConnections.forEach((sessionId, playerId) -> jdbc.update(
                "UPDATE ludo_admin_online_presence SET last_seen_at=?, expires_at=? "
                        + "WHERE session_id=? AND player_id=?",
                lastSeenAt, expiresAt, sessionId, playerId));
        jdbc.update("DELETE FROM ludo_admin_online_presence WHERE expires_at<=CURRENT_TIMESTAMP");
    }
}
