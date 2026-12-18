package com.ludoworldfree.backend.websocket;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.ludoworldfree.backend.service.MatchmakingService;
import com.ludoworldfree.backend.service.MatchmakingService.RoomSnapshot;
import com.ludoworldfree.backend.service.OnlineMatchChatService;
import com.ludoworldfree.backend.service.DiceTimerVoteService;
import com.ludoworldfree.backend.model.OnlineMatchStateEvent;
import com.ludoworldfree.backend.realtime.DatabaseRealtimeEventBus;
import com.ludoworldfree.backend.admin.AdminOnlinePresenceService;
import com.ludoworldfree.backend.util.PlayerIdResolver;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.scheduling.annotation.Scheduled;
import org.springframework.stereotype.Component;
import org.springframework.web.socket.CloseStatus;
import org.springframework.web.socket.TextMessage;
import org.springframework.web.socket.WebSocketSession;
import org.springframework.web.socket.handler.TextWebSocketHandler;
import org.springframework.web.socket.handler.ConcurrentWebSocketSessionDecorator;
import org.springframework.web.util.UriComponentsBuilder;

import java.io.IOException;
import java.net.URI;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.UUID;
import java.util.concurrent.ConcurrentHashMap;

@Component
public class GameRoomWebSocketHandler extends TextWebSocketHandler {
    private static final Logger log = LoggerFactory.getLogger(GameRoomWebSocketHandler.class);
    private static final int MAX_MESSAGE_CHARS = 64_000;
    private static final long BELL_ALERT_COOLDOWN_MILLIS = 40_000;
    private static final long ACTION_EMOJI_COOLDOWN_MILLIS = 30_000;
    private static final Set<String> ACTION_EMOJI_IDS = Set.of(
            "action:xm7-gun", "action:ak47-gun", "action:belgium-gun",
            "action:bite", "action:bomb", "action:china-gun",
            "action:dynamide-fire", "action:flying-kick", "action:grenade-fire",
            "action:hammer", "action:kick", "action:knife", "action:pinch",
            "action:punch", "action:revolver", "action:rocket", "action:rpg",
            "action:sauer-gun", "action:scrach", "action:slap", "action:sword",
            "action:missile");
    private static final long AUTO_PLAY_FAST_DELAY_MILLIS = 15_000;
    private static final int SEND_TIME_LIMIT_MILLIS = 10_000;
    private static final int SEND_BUFFER_SIZE_LIMIT_BYTES = 64 * 1024;
    private static final String ROOM_ATTRIBUTE = "gameRoomId";
    private static final String PLAYER_ATTRIBUTE = "gamePlayerId";
    private final ObjectMapper objectMapper;
    private final MatchmakingService matchmakingService;
    private final OnlineMatchChatService onlineMatchChatService;
    private final DiceTimerVoteService diceTimerVoteService;
    private final DatabaseRealtimeEventBus realtimeEvents;
    private final AdminOnlinePresenceService onlinePresence;
    private final Map<String, LocalRoom> localRooms = new ConcurrentHashMap<>();
    private final Map<String, WebSocketSession> sendSessions = new ConcurrentHashMap<>();

    public int connectedPlayerCount() {
        return connectedPlayerIds().size();
    }

    public Set<String> connectedPlayerIds() {
        Set<String> connected = ConcurrentHashMap.newKeySet();
        for (LocalRoom room : localRooms.values()) {
            room.sessions.keySet().forEach(playerId -> connected.add(playerId.toString()));
        }
        return Set.copyOf(connected);
    }

    public void broadcastAdminEvent(Map<String, Object> payload) {
        Object targetValue = payload.get("playerId");
        UUID targetId = targetValue == null ? null : parsePlayerId(String.valueOf(targetValue));
        int delivered = 0;
        for (LocalRoom room : localRooms.values()) {
            synchronized (room) {
                if (targetId == null) {
                    broadcastLocal(room, payload);
                    delivered += room.sessions.size();
                } else {
                    LocalConnection connection = room.sessions.get(targetId);
                    if (connection != null) {
                        send(connection.session, payload);
                        delivered++;
                    }
                }
            }
        }
        log.info("Admin event {} delivered to {} local match sockets{}",
                payload.get("type"), delivered,
                targetId == null ? "" : " for playerId=" + targetId);
    }

    public GameRoomWebSocketHandler(ObjectMapper objectMapper,
                                    MatchmakingService matchmakingService,
                                    OnlineMatchChatService onlineMatchChatService,
                                    DiceTimerVoteService diceTimerVoteService,
                                    DatabaseRealtimeEventBus realtimeEvents,
                                    AdminOnlinePresenceService onlinePresence) {
        this.objectMapper = objectMapper;
        this.matchmakingService = matchmakingService;
        this.onlineMatchChatService = onlineMatchChatService;
        this.diceTimerVoteService = diceTimerVoteService;
        this.realtimeEvents = realtimeEvents;
        this.onlinePresence = onlinePresence;
    }

    @Override
    public void afterConnectionEstablished(WebSocketSession session) throws IOException {
        URI uri = session.getUri();
        String roomId = queryParameter(uri, "roomId");
        UUID playerId = resolvePlayerId(queryParameter(uri, "playerId"));
        String matchmakingSessionId = queryParameter(uri, "sessionId");
        if (roomId == null || playerId == null
                || !matchmakingService.isPlayerInRoom(
                        playerId, roomId, matchmakingSessionId)) {
            sendError(session, "MATCH_NOT_FOUND", "This player is not part of that match.");
            session.close(CloseStatus.POLICY_VIOLATION);
            return;
        }

        RoomSnapshot snapshot;
        try {
            snapshot = matchmakingService.connectPlayer(roomId, playerId);
        } catch (RuntimeException exception) {
            sendError(session, "ROOM_JOIN_FAILED", "This player cannot join that room.");
            session.close(CloseStatus.POLICY_VIOLATION);
            return;
        }

        session.getAttributes().put(ROOM_ATTRIBUTE, roomId);
        session.getAttributes().put(PLAYER_ATTRIBUTE, playerId);
        onlinePresence.connected(session.getId(), playerId.toString());
        LocalRoom localRoom = localRooms.computeIfAbsent(roomId, LocalRoom::new);
        synchronized (localRoom) {
            long lastRematchRevision = snapshot.rematchRevision();
            if (snapshot.rematchStatus() ==
                    com.ludoworldfree.backend.model.OnlineMatchRoom.RematchStatus.REQUESTED
                    || (snapshot.rematchStatus() ==
                            com.ludoworldfree.backend.model.OnlineMatchRoom.RematchStatus.ACCEPTED
                            && snapshot.latestStateJson() == null)) {
                lastRematchRevision = Math.max(0, lastRematchRevision - 1);
            }
            LocalConnection connection = new LocalConnection(session, playerId,
                    snapshot.stateRevision(),
                    snapshot.allOtherPlayersConnected(playerId));
            connection.lastRematchRevision = lastRematchRevision;
            LocalConnection previousConnection = localRoom.sessions.put(playerId, connection);
            if (previousConnection != null && previousConnection.session != session
                    && previousConnection.session.isOpen()) {
                previousConnection.session.close(CloseStatus.NORMAL);
            }
            send(session, Map.of("type", "room_joined", "roomId", roomId));
        }

        // A room may become READY between connectPlayer() and this session being
        // added locally. Re-read after registration so a readiness broadcast
        // cannot be missed by the final player joining the room.
        RoomSnapshot currentSnapshot = matchmakingService.getRoomSnapshot(roomId);
        if (currentSnapshot == null) {
            sendError(session, "ROOM_CLOSED", "This game room is no longer available.");
            session.close(CloseStatus.NORMAL);
            return;
        }
        synchronized (localRoom) {
            for (LocalConnection connection : localRoom.sessions.values()) {
                connection.opponentConnected = currentSnapshot.allOtherPlayersConnected(connection.playerId);
            }
            if (currentSnapshot.allPlayersConnected()) {
                broadcastRoomReady(localRoom, roomId, currentSnapshot);
                if (currentSnapshot.stateRevision() > 0 && currentSnapshot.latestStateJson() != null) {
                    LocalConnection connection = localRoom.sessions.get(playerId);
                    if (connection != null && currentSnapshot.stateRevision() > connection.lastRevision) {
                        connection.lastRevision = currentSnapshot.stateRevision();
                        sendState(session, currentSnapshot.latestStateSenderId(),
                                currentSnapshot.stateRevision(), currentSnapshot.latestStateJson());
                    }
                }
            } else {
                send(session, Map.of("type", "room_waiting", "roomId", roomId,
                        "playerCount", currentSnapshot.playerIds().size(),
                        "connectedPlayerCount", currentSnapshot.connectedPlayerIds().size()));
            }
        }
    }

    @Override
    protected void handleTextMessage(WebSocketSession session, TextMessage message) throws IOException {
        if (message.getPayloadLength() > MAX_MESSAGE_CHARS) {
            sendError(session, "MESSAGE_TOO_LARGE", "The game update was too large.");
            session.close(CloseStatus.TOO_BIG_TO_PROCESS);
            return;
        }
        String roomId = (String) session.getAttributes().get(ROOM_ATTRIBUTE);
        UUID playerId = (UUID) session.getAttributes().get(PLAYER_ATTRIBUTE);
        if (roomId == null || playerId == null) {
            sendError(session, "NOT_JOINED", "Join a game room before sending updates.");
            return;
        }

        JsonNode payload;
        try {
            payload = objectMapper.readTree(message.getPayload());
        } catch (Exception exception) {
            sendError(session, "INVALID_JSON", "The game update was not valid JSON.");
            return;
        }
        String type = payload.path("type").asText();
        LocalRoom localRoom = localRooms.get(roomId);
        if (localRoom == null) return;

        switch (type) {
            case "game_state" -> recordGameState(session, localRoom, roomId, playerId, payload.get("state"));
            case "state_sync_request" -> sendCurrentGameState(session, roomId, playerId);
            case "roll_request" -> issueDiceRoll(session, roomId, playerId, payload);
            case "forfeit_disconnected" -> forfeitDisconnectedPlayer(
                    session, localRoom, roomId, playerId, payload);
            case "chat" -> relayChatMessage(session, localRoom, playerId, payload);
            case "chat_typing" -> relayChatTyping(session, localRoom, playerId, payload);
            case "emoji_reaction" -> relayEmojiReaction(session, localRoom, playerId, payload);
            case "dice_timer_stop_request" -> requestDiceTimerStop(
                    session, localRoom, playerId, payload);
            case "dice_timer_stop_response" -> respondToDiceTimerStop(
                    session, localRoom, playerId, payload);
            case "bell_alert" -> relayBellAlert(session, localRoom, playerId, payload);
            case "rematch_request" -> requestRematch(session, localRoom, roomId, playerId);
            case "rematch_response" -> respondToRematch(
                    session, localRoom, roomId, playerId, payload);
            case "ping" -> {
                matchmakingService.touchPlayer(roomId, playerId);
                send(session, Map.of("type", "pong"));
            }
            case "leave" -> finishRoomFromConnection(
                    session, localRoom, roomId, playerId);
            default -> sendError(session, "UNKNOWN_MESSAGE", "Unsupported game message type.");
        }
    }

    private void finishRoomFromConnection(WebSocketSession session, LocalRoom localRoom,
                                          String roomId, UUID playerId) {
        synchronized (localRoom) {
            LocalConnection connection = localRoom.sessions.get(playerId);
            if (connection == null || connection.session != session) return;
        }
        RoomSnapshot snapshot = matchmakingService.forfeitPlayerLeaving(roomId, playerId);
        if (snapshot != null && snapshot.latestStateJson() != null) {
            publishGameStateToLocal(localRoom, snapshot.latestStateSenderId(),
                    snapshot.stateRevision(), snapshot.latestStateJson());
        }
        if (snapshot != null && snapshot.playerIds().size() == 4
                && snapshot.status() == com.ludoworldfree.backend.model.OnlineMatchRoom.Status.READY) {
            Map<String, Object> event = Map.of(
                    "type", "player_left",
                    "roomId", roomId,
                    "playerId", playerId.toString(),
                    "reason", "voluntary",
                    "revision", snapshot.stateRevision(),
                    "leftPlayerIds", snapshot.leftPlayerIds().stream()
                            .map(UUID::toString).toList(),
                    "connectedPlayerIds", snapshot.connectedPlayerIds().stream()
                            .map(UUID::toString).toList());
            broadcast(localRoom, event);
            removeLocalConnection(localRoom, playerId, session);
        } else {
            closeLocalRoom(roomId, localRoom, Map.of(
                    "type", "match_finished",
                    "roomId", roomId,
                    "playerId", playerId.toString(),
                    "reason", "opponent_left"));
        }
    }

    private void removeLocalConnection(LocalRoom room, UUID playerId,
                                       WebSocketSession session) {
        synchronized (room) {
            LocalConnection connection = room.sessions.get(playerId);
            if (connection != null && connection.session == session) {
                room.sessions.remove(playerId);
            }
        }
        try { session.close(CloseStatus.NORMAL); }
        catch (IOException ignored) {}
    }

    private void relayChatMessage(WebSocketSession session, LocalRoom localRoom,
                                  UUID playerId, JsonNode payload) {
        String text = payload.path("text").asText("").strip();
        if (text.isEmpty() || text.length() > 200) {
            sendError(session, "INVALID_CHAT", "Chat messages must be between 1 and 200 characters.");
            return;
        }

        synchronized (localRoom) {
            LocalConnection sender = localRoom.sessions.get(playerId);
            if (sender == null || sender.session != session) return;
            onlineMatchChatService.save(localRoom.id, playerId, text);
        }
    }

    private void relayChatTyping(WebSocketSession session, LocalRoom localRoom,
                                 UUID playerId, JsonNode payload) {
        boolean isTyping = payload.path("isTyping").asBoolean(false);
        synchronized (localRoom) {
            LocalConnection sender = localRoom.sessions.get(playerId);
            if (sender == null || sender.session != session) return;
            onlineMatchChatService.saveTypingStatus(localRoom.id, playerId, isTyping);
        }
    }

    private void relayEmojiReaction(WebSocketSession session, LocalRoom localRoom,
                                    UUID playerId, JsonNode payload) {
        String emoji = payload.path("emoji").asText("");
        UUID targetPlayerId = parsePlayerId(payload.path("targetPlayerId").asText(null));
        boolean actionEmoji = isActionEmoji(emoji);
        if (!isEmojiReaction(emoji) || targetPlayerId == null ||
                targetPlayerId.equals(playerId)) {
            sendError(session, "INVALID_EMOJI", "Choose an emoji and a valid opponent.");
            return;
        }
        synchronized (localRoom) {
            LocalConnection sender = localRoom.sessions.get(playerId);
            if (sender == null || sender.session != session) return;
            RoomSnapshot snapshot = matchmakingService.getRoomSnapshot(localRoom.id);
            if (snapshot == null || !snapshot.playerIds().contains(targetPlayerId)) {
                sendError(session, "INVALID_EMOJI",
                        "Choose an emoji and a valid opponent.");
                return;
            }
            if (actionEmoji) {
                long now = System.currentTimeMillis();
                Long lastActionAt = localRoom.lastActionEmojiAt.get(playerId);
                if (lastActionAt != null
                        && now - lastActionAt < ACTION_EMOJI_COOLDOWN_MILLIS) {
                    int retryAfterSeconds = (int) Math.ceil(
                            (ACTION_EMOJI_COOLDOWN_MILLIS - (now - lastActionAt)) / 1000.0);
                    send(session, Map.of(
                            "type", "error",
                            "code", "ACTION_EMOJI_COOLDOWN",
                            "message", "You can send another action emoji in "
                                    + retryAfterSeconds + " seconds.",
                            "retryAfterSeconds", retryAfterSeconds));
                    return;
                }
                localRoom.lastActionEmojiAt.put(playerId, now);
            }
            Map<String, Object> reaction = Map.of(
                    "type", "emoji_reaction",
                    "playerId", playerId.toString(),
                    "targetPlayerId", targetPlayerId.toString(),
                    "emoji", emoji);
            broadcast(localRoom, reaction);
        }
    }

    private static boolean isEmojiReaction(String emoji) {
        if (isActionEmoji(emoji)) return true;
        if ("mjolnir".equals(emoji)) return true;
        if (emoji == null || emoji.isBlank()
                || emoji.codePointCount(0, emoji.length()) > 16) {
            return false;
        }

        boolean hasEmojiSymbol = false;
        boolean hasKeycap = false;
        for (int offset = 0; offset < emoji.length();) {
            int codePoint = emoji.codePointAt(offset);
            offset += Character.charCount(codePoint);
            if (codePoint == 0x23 || codePoint == 0x2A
                    || (codePoint >= 0x30 && codePoint <= 0x39)) {
                continue;
            }
            if (codePoint == 0x200D || codePoint == 0xFE0F) continue;
            if (codePoint == 0x20E3) {
                hasKeycap = true;
                continue;
            }
            if (codePoint >= 0xE0020 && codePoint <= 0xE007F) continue;

            int type = Character.getType(codePoint);
            if (type == Character.OTHER_SYMBOL
                    || type == Character.MODIFIER_SYMBOL) {
                hasEmojiSymbol = true;
                continue;
            }
            return false;
        }
        return hasEmojiSymbol || hasKeycap;
    }

    private static boolean isActionEmoji(String value) {
        return ACTION_EMOJI_IDS.contains(value);
    }

    private void requestDiceTimerStop(WebSocketSession session, LocalRoom localRoom,
                                      UUID playerId, JsonNode payload) {
        String requesterName = payload.path("requesterName").asText("Player").strip();
        if (requesterName.isEmpty()) requesterName = "Player";
        if (requesterName.length() > 40) requesterName = requesterName.substring(0, 40);
        synchronized (localRoom) {
            LocalConnection sender = localRoom.sessions.get(playerId);
            if (sender == null || sender.session != session) return;
            RoomSnapshot snapshot = matchmakingService.getRoomSnapshot(localRoom.id);
            if (snapshot == null || snapshot.latestStateJson() == null
                    || snapshot.status() != com.ludoworldfree.backend.model.OnlineMatchRoom.Status.READY) {
                sendError(session, "DICE_TIMER_REQUEST_UNAVAILABLE",
                        "No other player is connected to receive this request.");
                return;
            }
            try {
                JsonNode state = objectMapper.readTree(snapshot.latestStateJson());
                if (state.path("isGameOver").asBoolean()
                        || state.path("turnTimerDisabled").asBoolean()) {
                    sendError(session, "DICE_TIMER_REQUEST_UNAVAILABLE",
                            "The dice timer is already stopped or the game has ended.");
                    return;
                }
            } catch (Exception exception) {
                sendError(session, "DICE_TIMER_REQUEST_UNAVAILABLE",
                        "The current game state is not available.");
                return;
            }
            List<UUID> eligibleVoters = snapshot.playerIds().stream()
                    .filter(otherId -> !otherId.equals(playerId))
                    .filter(snapshot::isConnected)
                    .toList();
            if (eligibleVoters.isEmpty()) {
                sendError(session, "DICE_TIMER_REQUEST_UNAVAILABLE",
                        "No other player is connected to receive this request.");
                return;
            }
            UUID requestId = UUID.randomUUID();
            long expiresAt = System.currentTimeMillis() + 60_000;
            DiceTimerVoteService.VoteUpdate request = diceTimerVoteService.start(
                    localRoom.id, playerId, eligibleVoters, requestId, expiresAt);
            if (request == null) {
                sendError(session, "DICE_TIMER_REQUEST_PENDING",
                        "A timer vote is already in progress or no voters are available.");
                return;
            }
            broadcast(localRoom, Map.of(
                    "type", "dice_timer_stop_requested",
                    "requestId", requestId.toString(),
                    "requesterPlayerId", playerId.toString(),
                    "requesterName", requesterName,
                    "eligibleVoterIds", eligibleVoters.stream().map(UUID::toString).toList(),
                    "approveCount", 0,
                    "denyCount", 0,
                    "voterCount", eligibleVoters.size(),
                    "expiresAt", expiresAt));
            send(sender.session, Map.of("type", "dice_timer_stop_request_sent"));
        }
    }

    private void respondToDiceTimerStop(WebSocketSession session, LocalRoom localRoom,
                                        UUID playerId, JsonNode payload) {
        String requestId = payload.path("requestId").asText("");
        if (requestId.isBlank() || !payload.path("accept").isBoolean()) return;
        synchronized (localRoom) {
            LocalConnection responder = localRoom.sessions.get(playerId);
            if (responder == null || responder.session != session) return;
            UUID parsedRequestId = parsePlayerId(requestId);
            if (parsedRequestId == null) return;
            DiceTimerVoteService.VoteUpdate result = diceTimerVoteService.vote(
                    localRoom.id, parsedRequestId, playerId,
                    payload.path("accept").asBoolean());
            if (result == null) {
                sendError(session, "DICE_TIMER_VOTE_REJECTED",
                        "This vote is stale, duplicated, or you are not eligible to vote.");
                return;
            }
            broadcast(localRoom, Map.of(
                    "type", "dice_timer_vote_update",
                    "requestId", result.requestId().toString(),
                    "requesterPlayerId", result.requesterId().toString(),
                    "voterPlayerId", result.voterId().toString(),
                    "status", result.status(),
                    "approveCount", result.approveCount(),
                    "denyCount", result.denyCount(),
                    "voterCount", result.voterCount()));
            if ("APPROVED".equals(result.status())) {
                broadcast(localRoom, Map.of(
                        "type", "dice_timer_stop_accepted",
                        "requestId", result.requestId().toString(),
                        "requesterPlayerId", result.requesterId().toString()));
            } else if ("REJECTED".equals(result.status())) {
                sendPlayer(localRoom, result.requesterId(), Map.of(
                        "type", "dice_timer_stop_declined",
                        "requestId", result.requestId().toString(),
                        "requesterPlayerId", result.requesterId().toString(),
                        "approveCount", result.approveCount(),
                        "denyCount", result.denyCount()));
            }
        }
    }

    private void relayBellAlert(WebSocketSession session, LocalRoom localRoom,
                                UUID playerId, JsonNode payload) {
        UUID targetPlayerId = parsePlayerId(payload.path("targetPlayerId").asText(null));
        if (targetPlayerId == null || targetPlayerId.equals(playerId)) return;

        RoomSnapshot snapshot = matchmakingService.getRoomSnapshot(localRoom.id);
        if (snapshot == null || snapshot.status() !=
                com.ludoworldfree.backend.model.OnlineMatchRoom.Status.READY
                || !isActiveBellTarget(snapshot.latestStateJson(), targetPlayerId)) {
            return;
        }

        synchronized (localRoom) {
            LocalConnection sender = localRoom.sessions.get(playerId);
            if (sender == null || sender.session != session) return;
            long now = System.currentTimeMillis();
            Long lastAlertAt = localRoom.lastBellAlertAt.get(playerId);
            if (lastAlertAt != null
                    && now - lastAlertAt < BELL_ALERT_COOLDOWN_MILLIS) {
                long retryAfterSeconds = (BELL_ALERT_COOLDOWN_MILLIS - (now - lastAlertAt)
                        + 999) / 1_000;
                send(session, Map.of(
                        "type", "error",
                        "code", "BELL_ALERT_COOLDOWN",
                        "message", "Please wait before sending another play-fast alert.",
                        "retryAfterSeconds", retryAfterSeconds));
                return;
            }
            localRoom.lastBellAlertAt.put(playerId, now);
            sendPlayer(localRoom, targetPlayerId, Map.of(
                    "type", "bell_alert",
                    "senderPlayerId", playerId.toString(),
                    "targetPlayerId", targetPlayerId.toString(),
                    "sentAt", now));
            send(session, Map.of(
                    "type", "bell_alert_sent",
                    "targetPlayerId", targetPlayerId.toString(),
                    "sentAt", now));
        }
    }

    private boolean isActiveBellTarget(String stateJson, UUID targetPlayerId) {
        if (stateJson == null) return false;
        try {
            JsonNode state = objectMapper.readTree(stateJson);
            if (state.path("isGameOver").asBoolean()) return false;
            for (JsonNode player : state.path("players")) {
                if (targetPlayerId.toString().equals(player.path("id").asText())) {
                    return !player.path("isEliminated").asBoolean();
                }
            }
        } catch (Exception exception) {
            return false;
        }
        return false;
    }

    private void issueDiceRoll(WebSocketSession session, String roomId, UUID playerId,
                               JsonNode payload) {
        int opportunityId = payload.path("rollOpportunityId").asInt(-1);
        try {
            int diceValue = matchmakingService.issueDiceRoll(roomId, playerId, opportunityId);
            send(session, Map.of("type", "dice_roll",
                    "rollOpportunityId", opportunityId, "value", diceValue));
        } catch (RuntimeException exception) {
            sendError(session, "ROLL_REJECTED", "The server rejected this dice roll request.");
            // A rejected roll can mean this client is behind the latest turn
            // transition. Send the authoritative snapshot so it can recover
            // its turn owner and roll opportunity instead of retrying stale data.
            sendCurrentGameState(session, roomId, playerId, true);
        }
    }

    private void sendCurrentGameState(WebSocketSession session, String roomId, UUID playerId) {
        sendCurrentGameState(session, roomId, playerId, false);
    }

    private void sendCurrentGameState(WebSocketSession session, String roomId,
                                      UUID playerId, boolean includeLatestSender) {
        RoomSnapshot snapshot = matchmakingService.getRoomSnapshot(roomId);
        if (snapshot == null
                || snapshot.status() != com.ludoworldfree.backend.model.OnlineMatchRoom.Status.READY
                || !snapshot.playerIds().contains(playerId)
                || (!includeLatestSender && playerId.equals(snapshot.latestStateSenderId()))
                || snapshot.latestStateJson() == null) {
            return;
        }
        try {
            Object state = objectMapper.readValue(snapshot.latestStateJson(), Object.class);
            send(session, Map.of(
                    "type", "game_state_sync",
                    "revision", snapshot.stateRevision(),
                    "state", state));
        } catch (Exception exception) {
            sendError(session, "STATE_SYNC_FAILED", "The current game state could not be read.");
        }
    }

    private void forfeitDisconnectedPlayer(WebSocketSession session, LocalRoom localRoom,
                                           String roomId, UUID playerId, JsonNode payload) {
        UUID disconnectedPlayerId = parsePlayerId(
                payload.path("disconnectedPlayerId").asText(null));
        if (disconnectedPlayerId == null || disconnectedPlayerId.equals(playerId)) return;
        synchronized (localRoom) {
            LocalConnection requester = localRoom.sessions.get(playerId);
            if (requester == null || requester.session != session) return;
        }
        try {
            RoomSnapshot snapshot = matchmakingService.forfeitDisconnectedPlayer(
                    roomId, playerId, disconnectedPlayerId);
            publishGameStateToLocal(localRoom, disconnectedPlayerId,
                    snapshot.stateRevision(), snapshot.latestStateJson());
        } catch (RuntimeException exception) {
            log.warn("Could not forfeit disconnected player {} in room {}: {}",
                    disconnectedPlayerId, roomId, exception.getMessage());
            sendError(session, "FORFEIT_REJECTED",
                    "The disconnected opponent could not be forfeited.");
        }
    }

    private void requestRematch(WebSocketSession session, LocalRoom localRoom,
                                String roomId, UUID playerId) {
        synchronized (localRoom) {
            LocalConnection connection = localRoom.sessions.get(playerId);
            if (connection == null || connection.session != session) return;
        }
        try {
            publishRematchUpdate(localRoom,
                    matchmakingService.requestRematch(roomId, playerId));
        } catch (RuntimeException exception) {
            String reason = exception.getMessage();
            log.warn("Replay request rejected for room {} player {}: {}",
                    roomId, playerId, reason, exception);
            sendError(session, "REMATCH_REJECTED", reason == null || reason.isBlank()
                    ? "The replay request could not be started." : reason);
        }
    }

    private void respondToRematch(WebSocketSession session, LocalRoom localRoom, String roomId,
                                  UUID playerId, JsonNode payload) {
        synchronized (localRoom) {
            LocalConnection connection = localRoom.sessions.get(playerId);
            if (connection == null || connection.session != session) return;
        }
        UUID roundId = parsePlayerId(payload.path("roundId").asText(null));
        if (roundId == null || !payload.path("accept").isBoolean()) {
            sendError(session, "INVALID_REMATCH_RESPONSE", "A replay response is required.");
            return;
        }
        try {
            publishRematchUpdate(localRoom, matchmakingService.respondToRematch(
                    roomId, playerId, roundId, payload.path("accept").asBoolean()));
        } catch (RuntimeException exception) {
            String reason = exception.getMessage();
            log.warn("Replay response rejected for room {} player {}: {}",
                    roomId, playerId, reason, exception);
            sendError(session, "REMATCH_REJECTED", reason == null || reason.isBlank()
                    ? "This replay request is no longer active." : reason);
        }
    }

    private void recordGameState(WebSocketSession session, LocalRoom localRoom,
                                 String roomId, UUID playerId, JsonNode state) throws IOException {
        if (state == null || !state.isObject()) {
            sendError(session, "INVALID_STATE", "A game state object is required.");
            return;
        }
        UUID activePlayerId = activePlayerId(state);
        Set<UUID> statePlayerIds = statePlayerIds(state);
        int rollOpportunityId = state.path("rollOpportunityId").asInt(-1);
        Integer diceValue = state.path("diceValue").isInt()
                ? state.path("diceValue").asInt() : null;
        boolean isDiceRolling = state.path("isDiceRolling").asBoolean(false);
        if (activePlayerId == null || (statePlayerIds.size() != 2 && statePlayerIds.size() != 4)) {
            sendError(session, "INVALID_STATE", "The game state must contain every matched player.");
            return;
        }

        RoomSnapshot snapshot;
        try {
            snapshot = matchmakingService.recordGameState(
                    roomId, playerId, statePlayerIds, activePlayerId,
                    rollOpportunityId, diceValue, isDiceRolling,
                    objectMapper.writeValueAsString(state));
        } catch (RuntimeException exception) {
            log.warn("Rejected game state for room {} player {}: {}",
                    roomId, playerId, exception.getMessage());
            sendError(session, "OUT_OF_TURN", "This player cannot submit the current game state.");
            return;
        }

        publishGameStateToLocal(localRoom, playerId, snapshot.stateRevision(),
                snapshot.latestStateJson());
    }

    private void publishGameStateToLocal(LocalRoom localRoom, UUID senderId,
                                         long revision, String stateJson) {
        if (stateJson == null) return;
        synchronized (localRoom) {
            for (LocalConnection connection : localRoom.sessions.values()) {
                if (revision <= connection.lastRevision) continue;
                connection.lastRevision = revision;
                if (connection.playerId.equals(senderId)) continue;
                sendState(connection.session, senderId, revision, stateJson);
            }
        }
        realtimeEvents.publish(Map.of(
                "route", "game_room",
                "kind", "state",
                "roomId", localRoom.id,
                "playerId", senderId == null ? "" : senderId.toString(),
                "revision", revision,
                "stateJson", stateJson));
    }

    @Scheduled(fixedDelayString = "${game.rooms.poll-interval-ms:5000}")
    public void relaySharedRoomState() {
        log.debug("relaySharedRoomState running, active rooms: {}", localRooms.size());
        Map<String, RoomSnapshot> snapshots = matchmakingService.getRoomSnapshots(localRooms.keySet());
        for (Map.Entry<String, LocalRoom> entry : new ArrayList<>(localRooms.entrySet())) {
            String roomId = entry.getKey();
            LocalRoom localRoom = entry.getValue();
            RoomSnapshot snapshot = snapshots.get(roomId);
            if (snapshot == null || snapshot.status() ==
                    com.ludoworldfree.backend.model.OnlineMatchRoom.Status.CANCELLED) {
                closeLocalRoom(roomId, localRoom, Map.of(
                        "type", "match_finished", "roomId", roomId,
                        "reason", "room_closed"));
                continue;
            }

            if (snapshot.status() == com.ludoworldfree.backend.model.OnlineMatchRoom.Status.FINISHED) {
                relayStateEvents(localRoom, snapshot);
                closeLocalRoom(roomId, localRoom, Map.of(
                        "type", "match_finished", "roomId", roomId,
                        "reason", "room_closed"));
                continue;
            }

            publishRematchUpdate(localRoom, snapshot);

            synchronized (localRoom) {
                if (snapshot.allPlayersConnected()) {
                    broadcastRoomReady(localRoom, roomId, snapshot);
                }
                for (LocalConnection connection : localRoom.sessions.values()) {
                    boolean opponentsConnected = snapshot.allOtherPlayersConnected(connection.playerId);
                    if (opponentsConnected != connection.opponentConnected) {
                        connection.opponentConnected = opponentsConnected;
                        if (opponentsConnected) {
                            send(connection.session, Map.of(
                                    "type", "connection_restored",
                                    "playerId", String.valueOf(connection.disconnectedPlayerId)));
                            connection.disconnectedPlayerId = null;
                        } else {
                            connection.disconnectedPlayerId = snapshot.playerIds().stream()
                                    .filter(id -> !id.equals(connection.playerId))
                                    .filter(id -> !snapshot.isConnected(id))
                                    .findFirst().orElse(null);
                            send(connection.session, Map.of(
                                    "type", "player_disconnected",
                                    "playerId", String.valueOf(connection.disconnectedPlayerId)));
                        }
                    }

                    if (snapshot.stateRevision() <= connection.lastRevision) continue;
                    List<OnlineMatchStateEvent> events = matchmakingService.getRoomEventsSince(
                            roomId, connection.lastRevision);
                    for (OnlineMatchStateEvent event : events) {
                        connection.lastRevision = event.getRevision();
                        if (connection.playerId.equals(event.getSenderId())) continue;
                        sendState(connection.session, event.getSenderId(),
                                event.getRevision(), event.getStateJson());
                    }
                }
                sendAutomaticPlayFastReminder(localRoom, snapshot);
            }
        }
    }

    private void sendAutomaticPlayFastReminder(LocalRoom room, RoomSnapshot snapshot) {
        String stateJson = snapshot.latestStateJson();
        if (stateJson == null) return;
        try {
            JsonNode state = objectMapper.readTree(stateJson);
            if (state.path("isGameOver").asBoolean()
                    || !state.path("turnTimerDisabled").asBoolean()) {
                room.resetAutomaticPlayFastReminder();
                return;
            }
            UUID activePlayerId = activePlayerId(state);
            if (activePlayerId == null || !snapshot.isConnected(activePlayerId)
                    || !room.sessions.containsKey(activePlayerId)) {
                room.resetAutomaticPlayFastReminder();
                return;
            }

            String turnKey = state.path("currentTurnIndex").asInt(-1) + ":"
                    + state.path("rollOpportunityId").asInt(-1);
            long now = System.currentTimeMillis();
            if (!turnKey.equals(room.automaticPlayFastTurnKey)) {
                room.automaticPlayFastTurnKey = turnKey;
                room.automaticPlayFastStartedAt = now;
                room.automaticPlayFastLastSentAt = 0;
                return;
            }
            if (now - room.automaticPlayFastStartedAt < AUTO_PLAY_FAST_DELAY_MILLIS
                    || now - room.automaticPlayFastLastSentAt < BELL_ALERT_COOLDOWN_MILLIS) {
                return;
            }

            room.automaticPlayFastLastSentAt = now;
            sendPlayer(room, activePlayerId, Map.of(
                    "type", "bell_alert",
                    "senderPlayerId", "system",
                    "targetPlayerId", activePlayerId.toString(),
                    "automatic", true,
                    "sentAt", now));
        } catch (Exception exception) {
            log.debug("Could not inspect current turn for room {} reminder", room.id, exception);
        }
    }

    @Scheduled(fixedDelayString = "${game.chat.poll-interval-ms:5000}")
    public void relaySharedChatEvents() {
        List<LocalRoom> rooms = new ArrayList<>(localRooms.values());
        if (rooms.isEmpty()) return;
        long minimumEventId = rooms.stream().mapToLong(room -> room.lastChatEventId).min().orElse(0);
        List<OnlineMatchChatService.ChatEvent> events = onlineMatchChatService.after(
                rooms.stream().map(room -> room.id).toList(), minimumEventId);
        for (OnlineMatchChatService.ChatEvent event : events) {
            LocalRoom room = localRooms.get(event.roomId());
            if (room == null) continue;
            synchronized (room) {
                if (event.id() <= room.lastChatEventId) continue;
                room.lastChatEventId = event.id();
                relayChatEvent(room, event);
            }
        }
    }

    private void relayChatEvent(LocalRoom localRoom, OnlineMatchChatService.ChatEvent event) {
        if (event.eventType().startsWith("TYPING_")) {
            broadcastLocal(localRoom, Map.of(
                    "type", "chat_typing",
                    "playerId", event.playerId().toString(),
                    "isTyping", "TYPING_START".equals(event.eventType())));
            return;
        }
        if ("GAME_CONTROL".equals(event.eventType())) return;
        broadcastLocal(localRoom, Map.of(
                "type", "chat",
                "playerId", event.playerId().toString(),
                "text", event.text(),
                "sentAt", event.createdAt().toEpochMilli()));
    }

    private void relayStateEvents(LocalRoom localRoom, RoomSnapshot snapshot) {
        synchronized (localRoom) {
            for (LocalConnection connection : localRoom.sessions.values()) {
                if (snapshot.stateRevision() <= connection.lastRevision) continue;
                List<OnlineMatchStateEvent> events = matchmakingService.getRoomEventsSince(
                        snapshot.roomId(), connection.lastRevision);
                for (OnlineMatchStateEvent event : events) {
                    connection.lastRevision = event.getRevision();
                    if (connection.playerId.equals(event.getSenderId())) continue;
                    sendState(connection.session, event.getSenderId(),
                            event.getRevision(), event.getStateJson());
                }
            }
        }
    }

    private void publishRematchUpdate(LocalRoom localRoom, RoomSnapshot snapshot) {
        synchronized (localRoom) {
            for (LocalConnection connection : localRoom.sessions.values()) {
                if (snapshot.rematchRevision() <= connection.lastRematchRevision) continue;
                connection.lastRematchRevision = snapshot.rematchRevision();
                if (snapshot.rematchStatus() ==
                        com.ludoworldfree.backend.model.OnlineMatchRoom.RematchStatus.ACCEPTED) {
                    // Drop any undelivered events from the completed game. The
                    // first state after this baseline is the clean replay state.
                    connection.lastRevision = Math.max(
                            connection.lastRevision, snapshot.stateRevision());
                }
                send(connection.session, Map.of(
                        "type", "rematch_update",
                        "revision", snapshot.rematchRevision(),
                        "roundId", snapshot.rematchRoundId() == null
                                ? "" : snapshot.rematchRoundId().toString(),
                        "requesterId", snapshot.rematchRequesterId() == null
                                ? "" : snapshot.rematchRequesterId().toString(),
                        "status", snapshot.rematchStatus().name(),
                        "acceptedPlayerIds", snapshot.rematchAcceptedPlayerIds().stream()
                                .map(UUID::toString).toList()));
            }
        }
    }

    @Override
    public void afterConnectionClosed(WebSocketSession session, CloseStatus status) {
        sendSessions.remove(session.getId());
        onlinePresence.disconnected(session.getId());
        String roomId = (String) session.getAttributes().get(ROOM_ATTRIBUTE);
        UUID playerId = (UUID) session.getAttributes().get(PLAYER_ATTRIBUTE);
        if (roomId == null || playerId == null) return;
        LocalRoom localRoom = localRooms.get(roomId);
        boolean currentConnection = false;
        if (localRoom != null) {
            synchronized (localRoom) {
                LocalConnection connection = localRoom.sessions.get(playerId);
                if (connection != null && connection.session == session) {
                    localRoom.sessions.remove(playerId);
                    currentConnection = true;
                }
                if (localRoom.sessions.isEmpty()) localRooms.remove(roomId, localRoom);
            }
        }
        if (currentConnection) {
            RoomSnapshot snapshot = matchmakingService.disconnectPlayer(roomId, playerId);
            if (snapshot != null && snapshot.status() ==
                    com.ludoworldfree.backend.model.OnlineMatchRoom.Status.READY) {
                Map<String, Object> event = Map.of(
                        "type", "player_disconnected",
                        "roomId", roomId,
                        "playerId", playerId.toString(),
                        "reason", "connection_lost",
                        "connectedPlayerIds", snapshot.connectedPlayerIds().stream()
                                .map(UUID::toString).toList());
                LocalRoom room = localRooms.get(roomId);
                if (room != null) broadcast(room, event);
                else realtimeEvents.publish(Map.of(
                        "route", "game_room", "kind", "broadcast",
                        "roomId", roomId, "payload", event));
            }
        }
    }

    private void broadcastRoomReady(LocalRoom room, String roomId, RoomSnapshot snapshot) {
        if (!snapshot.allPlayersConnected()) return;
        Map<String, Object> started = Map.of("type", "game_started", "roomId", roomId,
                "playerCount", snapshot.playerIds().size(),
                "connectedPlayerCount", snapshot.connectedPlayerIds().size());
        Map<String, Object> ready = Map.of("type", "room_ready", "roomId", roomId,
                "playerCount", snapshot.playerIds().size(),
                "connectedPlayerCount", snapshot.connectedPlayerIds().size());
        if (!room.readyNotified) {
            room.readyNotified = true;
            for (LocalConnection connection : room.sessions.values()) connection.readyNotified = true;
            broadcast(room, started);
            broadcast(room, ready);
            return;
        }

        // A connection can arrive just after the room's first ready event was
        // broadcast. Deliver readiness to only those sessions that missed it.
        for (LocalConnection connection : room.sessions.values()) {
            if (connection.readyNotified) continue;
            connection.readyNotified = true;
            send(connection.session, started);
            send(connection.session, ready);
        }
    }

    private void closeLocalRoom(String roomId, LocalRoom room, Map<String, Object> payload) {
        synchronized (room) {
            broadcast(room, payload);
            for (LocalConnection connection : room.sessions.values()) {
                try { connection.session.close(CloseStatus.NORMAL); }
                catch (IOException ignored) {}
            }
            room.sessions.clear();
            localRooms.remove(roomId, room);
        }
    }

    private void broadcast(LocalRoom room, Map<String, Object> payload) {
        broadcastLocal(room, payload);
        realtimeEvents.publish(Map.of(
                "route", "game_room",
                "kind", "broadcast",
                "roomId", room.id,
                "payload", payload));
    }

    private void broadcastLocal(LocalRoom room, Map<String, Object> payload) {
        for (LocalConnection connection : room.sessions.values()) send(connection.session, payload);
    }

    private void sendPlayer(LocalRoom room, UUID playerId, Map<String, Object> payload) {
        LocalConnection local = room.sessions.get(playerId);
        if (local != null) send(local.session, payload);
        realtimeEvents.publish(Map.of(
                "route", "game_room",
                "kind", "target",
                "roomId", room.id,
                "targetPlayerId", playerId.toString(),
                "payload", payload));
    }

    public void routeRealtimeEvent(JsonNode event) {
        String roomId = event.path("roomId").asText("");
        LocalRoom room = localRooms.get(roomId);
        if (room == null) return;
        String kind = event.path("kind").asText("broadcast");
        if ("room_chat".equals(kind)) {
            long eventId = event.path("eventId").asLong(0);
            synchronized (room) {
                if (eventId <= room.lastChatEventId) return;
                room.lastChatEventId = eventId;
                UUID playerId = parsePlayerId(event.path("playerId").asText(null));
                if (playerId == null) return;
                relayChatEvent(room, new OnlineMatchChatService.ChatEvent(
                        eventId, roomId, playerId, event.path("text").asText(""),
                        event.path("eventType").asText("MESSAGE"),
                        java.time.Instant.ofEpochMilli(event.path("createdAt").asLong())));
            }
            return;
        }
        if (realtimeEvents.instanceId().equals(event.path("sourceInstanceId").asText())) return;
        switch (kind) {
            case "state" -> {
                UUID senderId = parsePlayerId(event.path("playerId").asText(null));
                long revision = event.path("revision").asLong(-1);
                String stateJson = event.path("stateJson").asText(null);
                if (stateJson == null) return;
                synchronized (room) {
                    for (LocalConnection connection : room.sessions.values()) {
                        if (revision <= connection.lastRevision) continue;
                        connection.lastRevision = revision;
                        if (!connection.playerId.equals(senderId)) {
                            sendState(connection.session, senderId, revision, stateJson);
                        }
                    }
                }
            }
            case "target" -> {
                UUID targetId = parsePlayerId(event.path("targetPlayerId").asText(null));
                if (targetId == null || !event.path("payload").isObject()) return;
                LocalConnection recipient = room.sessions.get(targetId);
                if (recipient != null) {
                    send(recipient.session, objectMapper.convertValue(event.path("payload"), Map.class));
                }
            }
            default -> {
                if (!event.path("payload").isObject()) return;
                Map<String, Object> payload = objectMapper.convertValue(event.path("payload"), Map.class);
                if ("room_ready".equals(payload.get("type"))) {
                    room.readyNotified = true;
                    for (LocalConnection connection : room.sessions.values()) {
                        connection.readyNotified = true;
                    }
                }
                if ("match_finished".equals(payload.get("type"))) {
                    closeLocalRoom(roomId, room, payload);
                } else {
                    broadcastLocal(room, payload);
                }
            }
        }
    }

    private void send(WebSocketSession session, Map<String, Object> payload) {
        if (session == null || !session.isOpen()) return;
        WebSocketSession safeSession = sendSessions.computeIfAbsent(session.getId(), ignored ->
                new ConcurrentWebSocketSessionDecorator(
                        session, SEND_TIME_LIMIT_MILLIS, SEND_BUFFER_SIZE_LIMIT_BYTES));
        try {
            safeSession.sendMessage(new TextMessage(objectMapper.writeValueAsString(payload)));
        } catch (IOException | IllegalStateException sendFailure) {
            sendSessions.remove(session.getId(), safeSession);
            try { safeSession.close(CloseStatus.SERVER_ERROR); }
            catch (IOException ignoredClose) {}
        }
    }

    private void sendError(WebSocketSession session, String code, String detail) {
        send(session, Map.of("type", "error", "code", code, "message", detail));
    }

    private void sendState(WebSocketSession session, UUID playerId,
                           long revision, String stateJson) {
        if (playerId == null) return;
        try {
            Object state = objectMapper.readValue(stateJson, Object.class);
            send(session, Map.of(
                    "type", "game_state",
                    "playerId", playerId.toString(),
                    "revision", revision,
                    "state", state));
        } catch (Exception exception) {
            sendError(session, "INVALID_STATE", "A saved game update could not be read.");
        }
    }

    private static String queryParameter(URI uri, String name) {
        if (uri == null) return null;
        return UriComponentsBuilder.fromUri(uri).build().getQueryParams().getFirst(name);
    }

    private static UUID resolvePlayerId(String value) {
        if (value == null || value.isBlank()) return null;
        return PlayerIdResolver.resolve(value);
    }

    private static UUID parsePlayerId(String value) {
        try { return UUID.fromString(value); }
        catch (RuntimeException ignored) { return null; }
    }

    private static UUID activePlayerId(JsonNode state) {
        JsonNode players = state.path("players");
        int currentIndex = state.path("currentTurnIndex").asInt(-1);
        if (!players.isArray() || currentIndex < 0 || currentIndex >= players.size()) return null;
        return parsePlayerId(players.get(currentIndex).path("id").asText(null));
    }

    private static Set<UUID> statePlayerIds(JsonNode state) {
        JsonNode players = state.path("players");
        if (!players.isArray() || (players.size() != 2 && players.size() != 4)) return Set.of();
        Set<UUID> ids = ConcurrentHashMap.newKeySet();
        for (JsonNode player : players) {
            UUID id = parsePlayerId(player.path("id").asText(null));
            if (id == null) return Set.of();
            ids.add(id);
        }
        return ids.size() == players.size() ? ids : Set.of();
    }

    private static final class LocalRoom {
        private final String id;
        private final Map<UUID, LocalConnection> sessions = new ConcurrentHashMap<>();
        private boolean readyNotified;
        private long lastChatEventId;
        private final Map<UUID, Long> lastBellAlertAt = new ConcurrentHashMap<>();
        private final Map<UUID, Long> lastActionEmojiAt = new ConcurrentHashMap<>();
        private String automaticPlayFastTurnKey;
        private long automaticPlayFastStartedAt;
        private long automaticPlayFastLastSentAt;

        private LocalRoom(String id) { this.id = id; }

        private void resetAutomaticPlayFastReminder() {
            automaticPlayFastTurnKey = null;
            automaticPlayFastStartedAt = 0;
            automaticPlayFastLastSentAt = 0;
        }
    }

    private static final class LocalConnection {
        private final WebSocketSession session;
        private final UUID playerId;
        private long lastRevision;
        private long lastRematchRevision;
        private boolean opponentConnected;
        private boolean readyNotified;
        private UUID disconnectedPlayerId;

        private LocalConnection(WebSocketSession session, UUID playerId,
                                long lastRevision, boolean opponentConnected) {
            this.session = session;
            this.playerId = playerId;
            this.lastRevision = lastRevision;
            this.opponentConnected = opponentConnected;
        }
    }
}
