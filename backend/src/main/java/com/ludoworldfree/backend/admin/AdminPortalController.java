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
import java.util.List;
import java.util.Map;
import java.util.UUID;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.dao.EmptyResultDataAccessException;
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
            Map.entry("displayType", rs.getString("display_type")),
            Map.entry("expiresAt", rs.getTimestamp("expires_at").toInstant().toString()),
            Map.entry("active", rs.getBoolean("active")),
            Map.entry("receivedCount", rs.getInt("received_count")),
            Map.entry("createdAt", rs.getTimestamp("created_at").toInstant().toString()),
            Map.entry("sentAt", rs.getTimestamp("sent_at").toInstant().toString()));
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
                       COALESCE(profile.display_name, 'Unknown player') AS display_name,
                       profile.avatar_url AS avatar_url,
                       profile.country AS country,
                       profile.country_flag AS country_flag,
                       profile.auth_provider AS auth_provider,
                       profile.preferred_game_type AS preferred_game_type,
                       profile.most_played_game_type AS most_played_game_type,
                       COALESCE(profile.classic_play_count, 0) +
                       COALESCE(profile.quick_play_count, 0) +
                       COALESCE(profile.team_up_play_count, 0) +
                       COALESCE(profile.computer_play_count, 0) +
                       COALESCE(profile.pass_n_play_play_count, 0) AS games_played,
                       profile.created_at AS account_created_at,
                       MIN(presence.connected_at) AS connected_at,
                       MAX(presence.last_seen_at) AS last_seen_at,
                       COUNT(*) AS connection_count
                FROM ludo_admin_online_presence presence
                LEFT JOIN player_profiles profile
                  ON CAST(profile.user_id AS VARCHAR) = presence.player_id
                WHERE presence.expires_at > CURRENT_TIMESTAMP
                GROUP BY presence.player_id, profile.display_name, profile.avatar_url,
                         profile.country, profile.country_flag, profile.auth_provider,
                         profile.preferred_game_type, profile.most_played_game_type,
                         profile.classic_play_count, profile.quick_play_count,
                         profile.team_up_play_count, profile.computer_play_count,
                         profile.pass_n_play_play_count, profile.created_at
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
            player.put("gamesPlayed", rs.getLong("games_played"));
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

    @PostMapping("/admin/announcements")
    public Map<String, Object> createAnnouncement(@RequestBody Map<String, Object> body) {
        String category = clean(body.get("category"));
        String title = clean(body.get("title"));
        String message = clean(body.get("message"));
        String displayType = clean(body.get("displayType"));
        int ttl = integer(body.get("ttlSeconds"));
        if (!ANNOUNCEMENT_CATEGORIES.contains(category) || !List.of("popup", "marquee").contains(displayType)
                || !List.of(3600, 86400, 604800).contains(ttl) || title.isEmpty() || title.length() > 50
                || message.isEmpty() || message.length() > 200) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "Invalid announcement fields.");
        }
        Instant now = Instant.now();
        int online = Math.toIntExact(onlinePresence.onlinePlayerCount());
        Map<String, Object> row = announcement(UUID.randomUUID().toString(), category, title, message,
                displayType, now.plusSeconds(ttl), now, true);
        row.put("receivedCount", online);
        jdbc.update("INSERT INTO ludo_admin_announcements (id,category,title,message,display_type,expires_at,active,received_count,created_at,sent_at) VALUES (?,?,?,?,?,?,TRUE,?, ?,?)",
                row.get("id"), category, title, message, displayType, java.sql.Timestamp.from((Instant) row.get("expiresAtValue")),
                online,
                java.sql.Timestamp.from(now), java.sql.Timestamp.from(now));
        row.remove("expiresAtValue");
        log.info("Admin broadcast {} created; online player count={}", row.get("id"), online);
        broadcast(Map.of("type", "ADMIN_BROADCAST", "announcement", row));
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
                (String) old.get("title"), (String) old.get("message"), (String) old.get("displayType"),
                now.plus(Duration.ofHours(24)), now, true);
        int online = Math.toIntExact(onlinePresence.onlinePlayerCount());
        row.put("receivedCount", online);
        jdbc.update("INSERT INTO ludo_admin_announcements (id,category,title,message,display_type,expires_at,active,received_count,created_at,sent_at) VALUES (?,?,?,?,?,?,TRUE,?,?,?)",
                row.get("id"), row.get("category"), row.get("title"), row.get("message"), row.get("displayType"),
                java.sql.Timestamp.from((Instant) row.get("expiresAtValue")),
                online,
                java.sql.Timestamp.from(now), java.sql.Timestamp.from(now));
        row.remove("expiresAtValue");
        log.info("Admin broadcast {} resent; online player count={}", row.get("id"), online);
        broadcast(Map.of("type", "ADMIN_BROADCAST", "announcement", row));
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
        jdbc.update("UPDATE ludo_admin_feedback SET status=?, admin_note=?, reply=?, updated_at=? WHERE id=?",
                nextStatus, note == null ? current.get("adminNote") : note,
                reply == null ? current.get("reply") : reply, java.sql.Timestamp.from(Instant.now()), id);
        Map<String, Object> updated = oneFeedback(id);
        if (reply != null) {
            log.info("Admin feedback reply sent for playerId={} feedbackId={}",
                    current.get("playerId"), id);
            broadcast(Map.of("type", "FEEDBACK_REPLY", "playerId", current.get("playerId"),
                    "feedbackId", id, "message", reply, "sentAt", updated.get("updatedAt")));
        }
        return updated;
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
        log.info("Feedback received id={} playerId={} platform={}", id, playerId, platform);
        return Map.of("id", id, "status", "unread", "createdAt", now.toString());
    }

    @GetMapping("/feedback/replies")
    public List<Map<String, Object>> replies(@RequestHeader(value = "x-game-client-key", required = false) String key,
            @RequestParam String playerId, HttpServletRequest request) {
        requireGameClient(key, request, "feedback-replies");
        if (playerId.isBlank() || playerId.length() > 128) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "playerId is required.");
        }
        return jdbc.query("SELECT id,reply,updated_at FROM ludo_admin_feedback WHERE player_id=? AND reply<>'' ORDER BY updated_at DESC",
                (rs, row) -> Map.of("feedbackId", rs.getString("id"), "message", rs.getString("reply"),
                        "updatedAt", rs.getTimestamp("updated_at").toInstant().toString()), playerId);
    }

    private Map<String, Object> oneAnnouncement(String id) {
        try { return jdbc.queryForObject("SELECT * FROM ludo_admin_announcements WHERE id=?", ANNOUNCEMENT_ROW, id); }
        catch (EmptyResultDataAccessException missing) { throw new ResponseStatusException(HttpStatus.NOT_FOUND, "Announcement not found."); }
    }

    private Map<String, Object> oneFeedback(String id) {
        try { return jdbc.queryForObject("SELECT * FROM ludo_admin_feedback WHERE id=?", FEEDBACK_ROW, id); }
        catch (EmptyResultDataAccessException missing) { throw new ResponseStatusException(HttpStatus.NOT_FOUND, "Feedback not found."); }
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
        if (gameClientKey.isBlank() || supplied == null || !MessageDigest.isEqual(
                gameClientKey.getBytes(StandardCharsets.UTF_8), supplied.getBytes(StandardCharsets.UTF_8))) {
            throw new ResponseStatusException(HttpStatus.UNAUTHORIZED, "Invalid game client key.");
        }
    }

    private Map<String, Object> announcement(String id, String category, String title, String message,
            String displayType, Instant expiresAt, Instant now, boolean active) {
        return new java.util.HashMap<>(Map.ofEntries(Map.entry("id", id), Map.entry("category", category),
                Map.entry("title", title), Map.entry("message", message), Map.entry("displayType", displayType),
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
