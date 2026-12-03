package com.ludoworldfree.backend.admin;

import com.fasterxml.jackson.databind.ObjectMapper;
import com.ludoworldfree.backend.realtime.DatabaseRealtimeEventBus;
import com.ludoworldfree.backend.websocket.GameRoomWebSocketHandler;
import com.ludoworldfree.backend.websocket.GameWebSocketHandler;
import jakarta.servlet.http.HttpServletRequest;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.time.Duration;
import java.time.Instant;
import java.util.LinkedHashMap;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.UUID;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.dao.EmptyResultDataAccessException;
import org.springframework.dao.DuplicateKeyException;
import org.springframework.http.HttpStatus;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.jdbc.core.RowMapper;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.web.bind.annotation.DeleteMapping;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PatchMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestHeader;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;
import org.springframework.web.server.ResponseStatusException;

@RestController
@RequestMapping("/api/v1")
public class AdminPortalController {
    private static final Logger log = LoggerFactory.getLogger(AdminPortalController.class);
    private static final List<String> ANNOUNCEMENT_CATEGORIES =
            List.of("Maintenance Break", "New Feature", "Special Event", "Urgent Alert");
    private static final List<String> FEEDBACK_CATEGORIES =
            List.of("Bug Report", "Feature Request", "Payment/Coins", "General");
    private static final RowMapper<Map<String, Object>> ANNOUNCEMENT_ROW = (rs, row) -> Map.ofEntries(
            Map.entry("id", rs.getString("id")), Map.entry("category", rs.getString("category")),
            Map.entry("title", rs.getString("title")), Map.entry("message", rs.getString("message")),
            Map.entry("expiresAt", rs.getTimestamp("expires_at").toInstant().toString()),
            Map.entry("active", rs.getBoolean("active")),
            Map.entry("receivedCount", rs.getInt("received_count")),
            Map.entry("createdAt", rs.getTimestamp("created_at").toInstant().toString()),
            Map.entry("sentAt", rs.getTimestamp("sent_at").toInstant().toString()));
    private static final RowMapper<Map<String, Object>> ANNOUNCEMENT_MAILBOX_ROW = (rs, row) -> {
        Map<String, Object> announcement = new LinkedHashMap<>();
        announcement.put("id", rs.getString("id"));
        announcement.put("category", rs.getString("category"));
        announcement.put("title", rs.getString("title"));
        announcement.put("message", rs.getString("message"));
        announcement.put("expiresAt", rs.getTimestamp("expires_at").toInstant().toString());
        announcement.put("active", rs.getBoolean("active"));
        announcement.put("receivedCount", rs.getInt("received_count"));
        announcement.put("createdAt", rs.getTimestamp("created_at").toInstant().toString());
        announcement.put("sentAt", rs.getTimestamp("sent_at").toInstant().toString());
        announcement.put("read", rs.getBoolean("is_read"));
        announcement.put("deleted", rs.getBoolean("is_deleted"));
        announcement.put("sequence", rs.getLong("announcement_seq"));
        return announcement;
    };
    private static final RowMapper<Map<String, Object>> FEEDBACK_ROW = (rs, row) -> Map.ofEntries(
            Map.entry("id", rs.getString("id")), Map.entry("playerId", rs.getString("player_id")),
            Map.entry("playerName", rs.getString("player_name")), Map.entry("platform", rs.getString("platform")),
            Map.entry("appVersion", rs.getString("app_version")), Map.entry("category", rs.getString("category")),
            Map.entry("message", rs.getString("message")), Map.entry("status", rs.getString("status")),
            Map.entry("adminNote", rs.getString("admin_note")), Map.entry("reply", rs.getString("reply")),
            Map.entry("createdAt", rs.getTimestamp("created_at").toInstant().toString()),
            Map.entry("updatedAt", rs.getTimestamp("updated_at").toInstant().toString()));

    private final JdbcTemplate jdbc;
    private final AdminAuthService auth;
    private final AdminRateLimiter rateLimiter;
    private final AdminOnlinePresenceService onlinePresence;
    private final DatabaseRealtimeEventBus eventBus;
    private final GameWebSocketHandler gameWebSocket;
    private final GameRoomWebSocketHandler gameRoomWebSocket;
    private final String gameClientKey;
    private final ObjectMapper objectMapper;

    public AdminPortalController(JdbcTemplate jdbc, AdminAuthService auth, AdminRateLimiter rateLimiter,
            AdminOnlinePresenceService onlinePresence,
            DatabaseRealtimeEventBus eventBus, GameWebSocketHandler gameWebSocket,
            GameRoomWebSocketHandler gameRoomWebSocket,
            @Value("${game.client-key:}") String gameClientKey, ObjectMapper objectMapper) {
        this.jdbc = jdbc;
        this.auth = auth;
        this.rateLimiter = rateLimiter;
        this.onlinePresence = onlinePresence;
        this.eventBus = eventBus;
        this.gameWebSocket = gameWebSocket;
        this.gameRoomWebSocket = gameRoomWebSocket;
        this.gameClientKey = gameClientKey;
        this.objectMapper = objectMapper;
    }

    @PostMapping("/admin/login")
    public Map<String, String> login(@RequestBody Map<String, String> body, HttpServletRequest request) {
        if (!rateLimiter.allow("admin-login:" + clientIp(request), 10, Duration.ofMinutes(15))) {
            throw new ResponseStatusException(HttpStatus.TOO_MANY_REQUESTS, "Too many login attempts.");
        }
        String username = body.get("username");
        return Map.of("token", auth.login(username, body.get("password")), "username", username);
    }

    @GetMapping("/admin/stats")
    public Map<String, Object> stats() {
        long stored = jdbc.queryForObject("SELECT COUNT(*) FROM ludo_admin_feedback", Long.class);
        long unread = jdbc.queryForObject("SELECT COUNT(*) FROM ludo_admin_feedback WHERE status='unread'", Long.class);
        return Map.of("onlinePlayers", onlinePresence.onlinePlayerCount(),
                "totalFeedback", stored, "unreadFeedback", unread);
    }

    @GetMapping("/admin/online-players")
    public List<Map<String, Object>> onlinePlayers() {
        return jdbc.query("""
                SELECT presence.player_id AS player_id,
                       COALESCE(CASE
                                    WHEN LOWER(BTRIM(COALESCE(profile.display_name, '')))
                                         NOT IN ('', 'unknown player', 'guest player')
                                    THEN BTRIM(profile.display_name)
                                  END,
                                NULLIF(BTRIM(feedback.player_name), ''),
                                NULLIF(BTRIM(profile.display_name), ''),
                                'Unknown player') AS display_name,
                       profile.avatar_url AS avatar_url,
                       profile.country AS country,
                       profile.country_flag AS country_flag,
                       profile.auth_provider AS auth_provider,
                       profile.preferred_game_type AS preferred_game_type,
                       profile.most_played_game_type AS most_played_game_type,
                       profile.created_at AS account_created_at,
                       MIN(presence.connected_at) AS connected_at,
                       MAX(presence.last_seen_at) AS last_seen_at,
                       COUNT(*) AS connection_count
                FROM ludo_admin_online_presence presence
                LEFT JOIN LATERAL (
                    SELECT p.*
                    FROM player_profiles p
                    WHERE CAST(p.user_id AS VARCHAR) = presence.player_id
                       OR p.provider_id = presence.player_id
                    ORDER BY CASE WHEN CAST(p.user_id AS VARCHAR) = presence.player_id
                                  THEN 0 ELSE 1 END
                    LIMIT 1
                ) profile ON TRUE
                LEFT JOIN LATERAL (
                    SELECT feedback.player_name
                    FROM ludo_admin_feedback feedback
                    WHERE feedback.player_id = presence.player_id
                    ORDER BY feedback.created_at DESC
                    LIMIT 1
                ) feedback ON TRUE
                WHERE presence.expires_at > CURRENT_TIMESTAMP
                GROUP BY presence.player_id, profile.display_name, feedback.player_name,
                         profile.avatar_url,
                         profile.country, profile.country_flag, profile.auth_provider,
                         profile.preferred_game_type, profile.most_played_game_type,
                         profile.created_at
                ORDER BY MAX(presence.last_seen_at) DESC, display_name ASC
                """, (rs, row) -> {
            Map<String, Object> player = new LinkedHashMap<>();
            player.put("playerId", rs.getString("player_id"));
            player.put("displayName", rs.getString("display_name"));
            player.put("avatarUrl", rs.getString("avatar_url"));
            player.put("country", rs.getString("country"));
            player.put("countryFlag", rs.getString("country_flag"));
            player.put("authProvider", rs.getString("auth_provider"));
            player.put("preferredGameType", rs.getString("preferred_game_type"));
            player.put("mostPlayedGameType", rs.getString("most_played_game_type"));
            player.put("accountCreatedAt", timestampString(rs.getTimestamp("account_created_at")));
            player.put("connectedAt", timestampString(rs.getTimestamp("connected_at")));
            player.put("lastSeenAt", timestampString(rs.getTimestamp("last_seen_at")));
            player.put("connectionCount", rs.getLong("connection_count"));
            return player;
        });
    }

    @GetMapping("/admin/announcements")
    public List<Map<String, Object>> announcements() {
        return jdbc.query("SELECT * FROM ludo_admin_announcements ORDER BY created_at DESC", ANNOUNCEMENT_ROW);
    }

    @GetMapping("/admin/announcements/{id}")
    public Map<String, Object> announcementDetails(@PathVariable String id) {
        return oneAnnouncement(id);
    }

    @PostMapping("/admin/announcements")
    public Map<String, Object> createAnnouncement(@RequestBody Map<String, Object> body) {
        String category = clean(body.get("category"));
        String title = clean(body.get("title"));
        String message = clean(body.get("message"));
        int ttl = integer(body.get("ttlSeconds"));
        if (!ANNOUNCEMENT_CATEGORIES.contains(category)
                || !List.of(3600, 86400, 604800).contains(ttl) || title.isEmpty() || title.length() > 50
                || message.isEmpty() || message.length() > 200) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "Invalid announcement fields.");
        }
        Instant now = Instant.now();
        int online = Math.toIntExact(onlinePresence.onlinePlayerCount());
        Map<String, Object> row = announcement(UUID.randomUUID().toString(), category, title, message,
                now.plusSeconds(ttl), now, true);
        row.put("receivedCount", online);
        jdbc.update("INSERT INTO ludo_admin_announcements (id,category,title,message,display_type,expires_at,active,received_count,created_at,sent_at) VALUES (?,?,?,?,?,?,TRUE,?, ?,?)",
                row.get("id"), category, title, message, "mailbox", java.sql.Timestamp.from((Instant) row.get("expiresAtValue")),
                online,
                java.sql.Timestamp.from(now), java.sql.Timestamp.from(now));
        row.remove("expiresAtValue");
        log.info("Admin broadcast {} created; online player count={}", row.get("id"), online);
        broadcast(Map.of("type", "ADMIN_ANNOUNCEMENT_AVAILABLE", "announcementId", row.get("id")));
        return row;
    }

    @PatchMapping("/admin/announcements/{id}")
    public Map<String, Object> deactivate(@PathVariable String id, @RequestBody Map<String, Object> body) {
        if (!Boolean.FALSE.equals(body.get("active"))) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "Only deactivation is supported.");
        }
        int changed = jdbc.update("UPDATE ludo_admin_announcements SET active=FALSE WHERE id=?", id);
        if (changed == 0) throw new ResponseStatusException(HttpStatus.NOT_FOUND, "Announcement not found.");
        return oneAnnouncement(id);
    }

    @PostMapping("/admin/announcements/{id}/resend")
    public Map<String, Object> resend(@PathVariable String id) {
        Map<String, Object> old = oneAnnouncement(id);
        Instant now = Instant.now();
        Map<String, Object> row = announcement(UUID.randomUUID().toString(), (String) old.get("category"),
                (String) old.get("title"), (String) old.get("message"),
                now.plus(Duration.ofHours(24)), now, true);
        int online = Math.toIntExact(onlinePresence.onlinePlayerCount());
        row.put("receivedCount", online);
        jdbc.update("INSERT INTO ludo_admin_announcements (id,category,title,message,display_type,expires_at,active,received_count,created_at,sent_at) VALUES (?,?,?,?,?,?,TRUE,?,?,?)",
                row.get("id"), row.get("category"), row.get("title"), row.get("message"), "mailbox",
                java.sql.Timestamp.from((Instant) row.get("expiresAtValue")),
                online,
                java.sql.Timestamp.from(now), java.sql.Timestamp.from(now));
        row.remove("expiresAtValue");
        log.info("Admin broadcast {} resent; online player count={}", row.get("id"), online);
        broadcast(Map.of("type", "ADMIN_ANNOUNCEMENT_AVAILABLE", "announcementId", row.get("id")));
        return row;
    }

    @GetMapping("/admin/feedback")
    public List<Map<String, Object>> feedback() {
        return jdbc.query("SELECT * FROM ludo_admin_feedback ORDER BY created_at DESC", FEEDBACK_ROW);
    }

    @PatchMapping("/admin/feedback/{id}")
    public Map<String, Object> updateFeedback(@PathVariable String id, @RequestBody Map<String, Object> body) {
        Map<String, Object> current = oneFeedback(id);
        String status = body.get("status") instanceof String value ? value : null;
        String note = body.get("adminNote") instanceof String value ? value : null;
        String reply = body.get("reply") instanceof String value ? value.trim() : null;
        if (status != null && !List.of("unread", "read", "resolved").contains(status)) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "Invalid feedback status.");
        }
        if (note != null && note.length() > 2000 || reply != null && (reply.isBlank() || reply.length() > 500)) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "Feedback note or reply is too long.");
        }
        String nextStatus = reply != null ? "read" : status != null ? status : (String) current.get("status");
        if (reply != null) {
            jdbc.update("UPDATE ludo_admin_feedback SET status=?, admin_note=?, reply=?, updated_at=?, "
                            + "reply_read_at=NULL WHERE id=?",
                    nextStatus, note == null ? current.get("adminNote") : note, reply,
                    java.sql.Timestamp.from(Instant.now()), id);
        } else {
            jdbc.update("UPDATE ludo_admin_feedback SET status=?, admin_note=?, reply=?, updated_at=? WHERE id=?",
                    nextStatus, note == null ? current.get("adminNote") : note,
                    current.get("reply"), java.sql.Timestamp.from(Instant.now()), id);
        }
        Map<String, Object> updated = oneFeedback(id);
        if (reply != null) {
            String messageId = appendFeedbackMessage(id, "ADMIN", reply, Instant.now());
            log.info("Admin feedback reply sent for playerId={} feedbackId={}",
                    current.get("playerId"), id);
            broadcast(Map.of("type", "FEEDBACK_REPLY", "playerId", current.get("playerId"),
                    "feedbackId", id, "messageId", messageId, "message", reply,
                    "sentAt", updated.get("updatedAt")));
        }
        return updated;
    }

    @GetMapping("/admin/feedback/{id}/messages")
    public List<Map<String, Object>> adminFeedbackMessages(@PathVariable String id) {
        oneFeedback(id); // Ensure the ticket exists before returning its history.
        return feedbackMessages(id);
    }

    @DeleteMapping("/admin/feedback/{id}")
    public void deleteFeedback(@PathVariable String id) {
        if (jdbc.update("DELETE FROM ludo_admin_feedback WHERE id=?", id) == 0) {
            throw new ResponseStatusException(HttpStatus.NOT_FOUND, "Feedback not found.");
        }
    }

    @GetMapping("/announcements/latest")
    public List<Map<String, Object>> latestAnnouncements(@RequestHeader(value = "x-game-client-key", required = false) String key,
            HttpServletRequest request) {
        requireGameClient(key, request, "latest-announcements");
        return jdbc.query("SELECT * FROM ludo_admin_announcements WHERE active=TRUE AND expires_at>CURRENT_TIMESTAMP ORDER BY created_at DESC", ANNOUNCEMENT_ROW);
    }

    @GetMapping("/announcements/mailbox")
    public List<Map<String, Object>> playerAnnouncementMailbox(
            @RequestHeader(value = "x-game-client-key", required = false) String key,
            @RequestParam String playerId, HttpServletRequest request) {
        requireGameClient(key, request, "announcement-mailbox");
        validatePlayerId(playerId);
        return jdbc.query("SELECT a.*, (s.read_at IS NOT NULL) AS is_read, "
                        + "(s.deleted_at IS NOT NULL) AS is_deleted "
                        + "FROM ludo_admin_announcements a "
                        + "LEFT JOIN ludo_admin_player_announcement_state s "
                        + "ON s.announcement_id=a.id AND s.player_id=? "
                        + "WHERE a.active=TRUE AND a.expires_at>CURRENT_TIMESTAMP "
                        + "AND (s.deleted_at IS NULL) "
                        + "ORDER BY a.announcement_seq DESC LIMIT 100",
                ANNOUNCEMENT_MAILBOX_ROW, playerId);
    }

    @GetMapping("/announcements/mailbox/sync")
    public Map<String, Object> syncPlayerAnnouncementMailbox(
            @RequestHeader(value = "x-game-client-key", required = false) String key,
            @RequestParam String playerId,
            @RequestParam(defaultValue = "0") long cursor,
            @RequestParam(defaultValue = "100") int limit,
            HttpServletRequest request) {
        requireGameClient(key, request, "announcement-mailbox-sync");
        validatePlayerId(playerId);
        if (cursor < 0 || limit < 1 || limit > 100) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST,
                    "Cursor must be non-negative and limit must be between 1 and 100.");
        }
        List<Map<String, Object>> results = jdbc.query(
                "SELECT a.*, (s.read_at IS NOT NULL) AS is_read, "
                        + "(s.deleted_at IS NOT NULL) AS is_deleted "
                        + "FROM ludo_admin_announcements a "
                        + "LEFT JOIN ludo_admin_player_announcement_state s "
                        + "ON s.announcement_id=a.id AND s.player_id=? "
                        + "WHERE a.announcement_seq>? "
                        + "ORDER BY a.announcement_seq ASC LIMIT ?",
                ANNOUNCEMENT_MAILBOX_ROW, playerId, cursor, limit + 1);
        boolean hasMore = results.size() > limit;
        List<Map<String, Object>> scannedPage = hasMore
                ? new ArrayList<>(results.subList(0, limit))
                : results;
        long nextCursor = scannedPage.isEmpty() ? cursor
                : ((Number) scannedPage.get(scannedPage.size() - 1).get("sequence")).longValue();
        Instant now = Instant.now();
        List<Map<String, Object>> page = scannedPage.stream()
                .filter(row -> Boolean.TRUE.equals(row.get("active")))
                .filter(row -> !Boolean.TRUE.equals(row.get("deleted")))
                .filter(row -> {
                    Object rawExpiry = row.get("expiresAt");
                    return rawExpiry instanceof String expiry
                            && Instant.parse(expiry).isAfter(now);
                })
                .toList();
        Long unreadCount = jdbc.queryForObject(
                "SELECT COUNT(*) FROM ludo_admin_announcements a "
                        + "LEFT JOIN ludo_admin_player_announcement_state s "
                        + "ON s.announcement_id=a.id AND s.player_id=? "
                        + "WHERE a.active=TRUE AND a.expires_at>CURRENT_TIMESTAMP "
                        + "AND s.read_at IS NULL AND s.deleted_at IS NULL",
                Long.class, playerId);
        return Map.of(
                "announcements", page,
                "nextCursor", nextCursor,
                "hasMore", hasMore,
                "unreadCount", unreadCount == null ? 0L : unreadCount,
                "serverTime", Instant.now().toString());
    }

    @PostMapping("/announcements/mailbox/read")
    public Map<String, Object> markAnnouncementMailboxRead(
            @RequestHeader(value = "x-game-client-key", required = false) String key,
            @RequestBody Map<String, Object> body, HttpServletRequest request) {
        requireGameClient(key, request, "announcement-mailbox-read");
        String playerId = clean(body.get("playerId"));
        validatePlayerId(playerId);
        Object rawIds = body.get("announcementIds");
        if (!(rawIds instanceof List<?> ids) || ids.isEmpty() || ids.size() > 100) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST,
                    "Valid announcementIds are required.");
        }
        List<String> announcementIds = ids.stream()
                .map(value -> value instanceof String id ? id : "")
                .filter(id -> !id.isBlank() && id.length() <= 64)
                .distinct()
                .toList();
        if (announcementIds.isEmpty()) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST,
                    "No valid announcementIds were supplied.");
        }
        int markedRead = 0;
        for (String id : announcementIds) {
            int changed = jdbc.update("UPDATE ludo_admin_player_announcement_state "
                            + "SET read_at=COALESCE(read_at,CURRENT_TIMESTAMP) "
                            + "WHERE player_id=? AND announcement_id=? AND deleted_at IS NULL",
                    playerId, id);
            if (changed == 0) {
                try {
                    changed = jdbc.update("INSERT INTO ludo_admin_player_announcement_state "
                                    + "(announcement_id,player_id,read_at) "
                                    + "SELECT id,?,CURRENT_TIMESTAMP FROM ludo_admin_announcements "
                                    + "WHERE id=? AND active=TRUE AND expires_at>CURRENT_TIMESTAMP "
                                    + "AND NOT EXISTS (SELECT 1 FROM ludo_admin_player_announcement_state "
                                    + "WHERE announcement_id=? AND player_id=?)",
                            playerId, id, id, playerId);
                } catch (DuplicateKeyException concurrentRead) {
                    changed = jdbc.update("UPDATE ludo_admin_player_announcement_state "
                                    + "SET read_at=COALESCE(read_at,CURRENT_TIMESTAMP) "
                                    + "WHERE player_id=? AND announcement_id=? AND deleted_at IS NULL",
                            playerId, id);
                }
            }
            markedRead += changed;
        }
        return Map.of("markedRead", markedRead);
    }

    @PostMapping("/announcements/mailbox/delete")
    public Map<String, Object> deletePlayerAnnouncements(
            @RequestHeader(value = "x-game-client-key", required = false) String key,
            @RequestBody Map<String, Object> body, HttpServletRequest request) {
        requireGameClient(key, request, "announcement-mailbox-delete");
        String playerId = clean(body.get("playerId"));
        validatePlayerId(playerId);
        Object rawIds = body.get("announcementIds");
        if (!(rawIds instanceof List<?> ids) || ids.isEmpty() || ids.size() > 100) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST,
                    "Valid announcementIds are required.");
        }
        List<String> announcementIds = ids.stream()
                .map(value -> value instanceof String id ? id : "")
                .filter(id -> !id.isBlank() && id.length() <= 64)
                .distinct()
                .toList();
        if (announcementIds.isEmpty()) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST,
                    "No valid announcementIds were supplied.");
        }
        int deleted = 0;
        for (String id : announcementIds) {
            int changed = jdbc.update("UPDATE ludo_admin_player_announcement_state "
                            + "SET deleted_at=COALESCE(deleted_at,CURRENT_TIMESTAMP) "
                            + "WHERE player_id=? AND announcement_id=?",
                    playerId, id);
            if (changed == 0) {
                try {
                    changed = jdbc.update("INSERT INTO ludo_admin_player_announcement_state "
                                    + "(announcement_id,player_id,deleted_at) "
                                    + "SELECT id,?,CURRENT_TIMESTAMP FROM ludo_admin_announcements "
                                    + "WHERE id=? AND active=TRUE AND expires_at>CURRENT_TIMESTAMP "
                                    + "AND NOT EXISTS (SELECT 1 FROM ludo_admin_player_announcement_state "
                                    + "WHERE announcement_id=? AND player_id=?)",
                            playerId, id, id, playerId);
                } catch (DuplicateKeyException concurrentDelete) {
                    changed = jdbc.update("UPDATE ludo_admin_player_announcement_state "
                                    + "SET deleted_at=COALESCE(deleted_at,CURRENT_TIMESTAMP) "
                                    + "WHERE player_id=? AND announcement_id=?",
                            playerId, id);
                }
            }
            deleted += changed;
        }
        return Map.of("deleted", deleted);
    }

    @PostMapping("/presence/heartbeat")
    public Map<String, Object> playerPresenceHeartbeat(
            @RequestHeader(value = "x-game-client-key", required = false) String key,
            @RequestBody Map<String, Object> body, HttpServletRequest request) {
        requireGameClientKey(key);
        String playerId = clean(body.get("playerId"));
        if (playerId.isEmpty() || playerId.length() > 128) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "A valid playerId is required.");
        }
        if (!rateLimiter.allow("presence-player:" + playerId, 10, Duration.ofMinutes(1))
                || !rateLimiter.allow("presence-ip:" + clientIp(request), 6000, Duration.ofMinutes(1))) {
            throw new ResponseStatusException(HttpStatus.TOO_MANY_REQUESTS, "Presence update limit reached.");
        }
        onlinePresence.heartbeat(playerId);
        return Map.of("online", true, "leaseSeconds", 60);
    }

    @PostMapping("/feedback")
    public Map<String, Object> submitFeedback(@RequestHeader(value = "x-game-client-key", required = false) String key,
            @RequestBody Map<String, Object> body, HttpServletRequest request) {
        requireGameClient(key, request, "feedback-client");
        if (!rateLimiter.allow("feedback:" + clientIp(request), 5, Duration.ofHours(1))) {
            throw new ResponseStatusException(HttpStatus.TOO_MANY_REQUESTS, "Feedback limit reached. Try again later.");
        }
        String playerId = clean(body.get("playerId"));
        String playerName = clean(body.get("playerName"));
        String platform = clean(body.get("platform"));
        String version = clean(body.get("appVersion"));
        String category = clean(body.get("category"));
        String message = clean(body.get("message"));
        if (playerId.isEmpty() || playerId.length() > 128 || playerName.isEmpty() || playerName.length() > 80
                || !List.of("iOS", "Android").contains(platform) || version.isEmpty() || version.length() > 40
                || !FEEDBACK_CATEGORIES.contains(category) || message.length() < 3 || message.length() > 2000) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "Invalid feedback payload.");
        }
        Instant now = Instant.now();
        String id = UUID.randomUUID().toString();
        jdbc.update("INSERT INTO ludo_admin_feedback (id,player_id,player_name,platform,app_version,category,message,status,admin_note,reply,created_at,updated_at) VALUES (?,?,?,?,?,?,?,'unread','','',?,?)",
                id, playerId, playerName, platform, version, category, message,
                java.sql.Timestamp.from(now), java.sql.Timestamp.from(now));
        appendFeedbackMessage(id, "PLAYER", message, now);
        log.info("Feedback received id={} playerId={} platform={}", id, playerId, platform);
        return Map.of("id", id, "status", "unread", "createdAt", now.toString());
    }

    @GetMapping("/feedback/mine")
    public List<Map<String, Object>> playerFeedbackTickets(
            @RequestHeader(value = "x-game-client-key", required = false) String key,
            @RequestParam String playerId, HttpServletRequest request) {
        requireGameClient(key, request, "feedback-mine");
        validatePlayerId(playerId);
        return jdbc.query("SELECT id,category,message,status,created_at,updated_at,reply,reply_read_at "
                        + "FROM ludo_admin_feedback WHERE player_id=? ORDER BY updated_at DESC LIMIT 100",
                (rs, row) -> {
                    Map<String, Object> ticket = new LinkedHashMap<>();
                    ticket.put("feedbackId", rs.getString("id"));
                    ticket.put("category", rs.getString("category"));
                    ticket.put("message", rs.getString("message"));
                    ticket.put("status", rs.getString("status"));
                    ticket.put("createdAt", rs.getTimestamp("created_at").toInstant().toString());
                    ticket.put("updatedAt", rs.getTimestamp("updated_at").toInstant().toString());
                    ticket.put("hasUnreadReply", !clean(rs.getString("reply")).isEmpty()
                            && rs.getTimestamp("reply_read_at") == null);
                    return ticket;
                }, playerId);
    }

    @GetMapping("/feedback/{feedbackId}/messages")
    public List<Map<String, Object>> playerFeedbackMessages(
            @RequestHeader(value = "x-game-client-key", required = false) String key,
            @PathVariable String feedbackId, @RequestParam String playerId) {
        requireGameClientKey(key);
        validatePlayerId(playerId);
        requirePlayerFeedback(feedbackId, playerId);
        if (!rateLimiter.allow("feedback-thread-read:" + playerId, 120, Duration.ofMinutes(1))) {
            throw new ResponseStatusException(HttpStatus.TOO_MANY_REQUESTS, "Conversation polling limit reached.");
        }
        return feedbackMessages(feedbackId);
    }

    @PostMapping("/feedback/{feedbackId}/messages")
    public Map<String, Object> playerFeedbackMessage(
            @RequestHeader(value = "x-game-client-key", required = false) String key,
            @PathVariable String feedbackId, @RequestBody Map<String, Object> body,
            HttpServletRequest request) {
        requireGameClientKey(key);
        String playerId = clean(body.get("playerId"));
        String message = clean(body.get("message"));
        validatePlayerId(playerId);
        requirePlayerFeedback(feedbackId, playerId);
        if (message.isEmpty() || message.length() > 2000) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "Message must contain 1 to 2000 characters.");
        }
        if (!rateLimiter.allow("feedback-thread-send:" + playerId, 10, Duration.ofMinutes(10))
                || !rateLimiter.allow("feedback-thread-ip:" + clientIp(request), 120, Duration.ofMinutes(1))) {
            throw new ResponseStatusException(HttpStatus.TOO_MANY_REQUESTS, "Message limit reached.");
        }
        Instant now = Instant.now();
        String messageId = appendFeedbackMessage(feedbackId, "PLAYER", message, now);
        jdbc.update("UPDATE ludo_admin_feedback SET status='unread', updated_at=? WHERE id=?",
                java.sql.Timestamp.from(now), feedbackId);
        return Map.of("id", messageId, "sender", "PLAYER", "message", message,
                "createdAt", now.toString());
    }

    @GetMapping("/feedback/replies")
    public List<Map<String, Object>> replies(@RequestHeader(value = "x-game-client-key", required = false) String key,
            @RequestParam String playerId, HttpServletRequest request) {
        requireGameClientKey(key);
        if (playerId.isBlank() || playerId.length() > 128) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "playerId is required.");
        }
        if (!rateLimiter.allow("feedback-replies:" + playerId, 30, Duration.ofMinutes(1))) {
            throw new ResponseStatusException(HttpStatus.TOO_MANY_REQUESTS, "Reply polling limit reached.");
        }
        return jdbc.query("SELECT id,reply,updated_at,reply_read_at FROM ludo_admin_feedback "
                        + "WHERE player_id=? AND reply<>'' ORDER BY updated_at DESC",
                (rs, row) -> {
                    Map<String, Object> reply = new LinkedHashMap<>();
                    reply.put("feedbackId", rs.getString("id"));
                    reply.put("message", rs.getString("reply"));
                    reply.put("updatedAt", rs.getTimestamp("updated_at").toInstant().toString());
                    reply.put("isUnread", rs.getTimestamp("reply_read_at") == null);
                    return reply;
                }, playerId);
    }

    @PostMapping("/feedback/replies/read")
    public Map<String, Object> markRepliesRead(
            @RequestHeader(value = "x-game-client-key", required = false) String key,
            @RequestBody Map<String, Object> body) {
        requireGameClientKey(key);
        String playerId = clean(body.get("playerId"));
        Object rawIds = body.get("feedbackIds");
        if (playerId.isEmpty() || playerId.length() > 128 || !(rawIds instanceof List<?> ids)
                || ids.isEmpty() || ids.size() > 100) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "Valid playerId and feedbackIds are required.");
        }
        List<String> feedbackIds = ids.stream().map(value -> value instanceof String id ? id : "")
                .filter(id -> !id.isBlank() && id.length() <= 64).distinct().toList();
        if (feedbackIds.isEmpty()) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "No valid feedbackIds were supplied.");
        }
        if (!rateLimiter.allow("feedback-replies-read:" + playerId, 20, Duration.ofMinutes(1))) {
            throw new ResponseStatusException(HttpStatus.TOO_MANY_REQUESTS, "Reply update limit reached.");
        }
        String placeholders = String.join(",", java.util.Collections.nCopies(feedbackIds.size(), "?"));
        List<Object> parameters = new ArrayList<>();
        parameters.add(playerId);
        parameters.addAll(feedbackIds);
        int markedRead = jdbc.update("UPDATE ludo_admin_feedback SET reply_read_at=CURRENT_TIMESTAMP "
                + "WHERE player_id=? AND id IN (" + placeholders + ") AND reply<>'' AND reply_read_at IS NULL",
                parameters.toArray());
        return Map.of("markedRead", markedRead);
    }

    private Map<String, Object> oneAnnouncement(String id) {
        try { return jdbc.queryForObject("SELECT * FROM ludo_admin_announcements WHERE id=?", ANNOUNCEMENT_ROW, id); }
        catch (EmptyResultDataAccessException missing) { throw new ResponseStatusException(HttpStatus.NOT_FOUND, "Announcement not found."); }
    }

    private Map<String, Object> oneFeedback(String id) {
        try { return jdbc.queryForObject("SELECT * FROM ludo_admin_feedback WHERE id=?", FEEDBACK_ROW, id); }
        catch (EmptyResultDataAccessException missing) { throw new ResponseStatusException(HttpStatus.NOT_FOUND, "Feedback not found."); }
    }

    private List<Map<String, Object>> feedbackMessages(String feedbackId) {
        return jdbc.query("SELECT id,sender,message,created_at FROM ludo_admin_feedback_messages "
                        + "WHERE feedback_id=? ORDER BY created_at ASC,id ASC",
                (rs, row) -> Map.of(
                        "id", rs.getString("id"),
                        "sender", rs.getString("sender"),
                        "message", rs.getString("message"),
                        "createdAt", rs.getTimestamp("created_at").toInstant().toString()),
                feedbackId);
    }

    private String appendFeedbackMessage(String feedbackId, String sender, String message, Instant createdAt) {
        String id = UUID.randomUUID().toString();
        jdbc.update("INSERT INTO ludo_admin_feedback_messages (id,feedback_id,sender,message,created_at) "
                        + "VALUES (?,?,?,?,?)",
                id, feedbackId, sender, message, java.sql.Timestamp.from(createdAt));
        return id;
    }

    private void requirePlayerFeedback(String feedbackId, String playerId) {
        Integer owned = jdbc.queryForObject("SELECT COUNT(*) FROM ludo_admin_feedback WHERE id=? AND player_id=?",
                Integer.class, feedbackId, playerId);
        if (owned == null || owned == 0) {
            throw new ResponseStatusException(HttpStatus.NOT_FOUND, "Feedback conversation not found.");
        }
    }

    private void validatePlayerId(String playerId) {
        if (playerId == null || playerId.isBlank() || playerId.length() > 128) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "A valid playerId is required.");
        }
    }

    private void broadcast(Map<String, Object> payload) {
        gameWebSocket.broadcastAdminEvent(objectMapper.valueToTree(payload));
        gameRoomWebSocket.broadcastAdminEvent(payload);
        try {
            eventBus.publish(Map.of("route", "admin_portal", "payload", payload));
        } catch (RuntimeException exception) {
            log.warn("Could not fan out admin event across instances: {}", exception.getMessage());
        }
    }

    private void requireGameClient(String supplied, HttpServletRequest request, String bucket) {
        if (!rateLimiter.allow(bucket + ":" + clientIp(request), 30, Duration.ofMinutes(1))) {
            throw new ResponseStatusException(HttpStatus.TOO_MANY_REQUESTS, "Request limit reached.");
        }
        requireGameClientKey(supplied);
    }

    private void requireGameClientKey(String supplied) {
        if (gameClientKey.isBlank() || supplied == null || !MessageDigest.isEqual(
                gameClientKey.getBytes(StandardCharsets.UTF_8), supplied.getBytes(StandardCharsets.UTF_8))) {
            throw new ResponseStatusException(HttpStatus.UNAUTHORIZED, "Invalid game client key.");
        }
    }

    private Map<String, Object> announcement(String id, String category, String title, String message,
            Instant expiresAt, Instant now, boolean active) {
        return new java.util.HashMap<>(Map.ofEntries(Map.entry("id", id), Map.entry("category", category),
                Map.entry("title", title), Map.entry("message", message),
                Map.entry("expiresAt", expiresAt.toString()), Map.entry("expiresAtValue", expiresAt),
                Map.entry("active", active), Map.entry("receivedCount", 0), Map.entry("createdAt", now.toString()),
                Map.entry("sentAt", now.toString())));
    }

    private int integer(Object value) {
        try { return Integer.parseInt(String.valueOf(value)); } catch (RuntimeException ignored) { return -1; }
    }
    private String timestampString(java.sql.Timestamp value) {
        return value == null ? null : value.toInstant().toString();
    }
    private String clean(Object value) { return value == null ? "" : String.valueOf(value).trim(); }
    private String clientIp(HttpServletRequest request) {
        String forwarded = request.getHeader("X-Forwarded-For");
        return forwarded == null || forwarded.isBlank() ? request.getRemoteAddr() : forwarded.split(",")[0].trim();
    }
}
