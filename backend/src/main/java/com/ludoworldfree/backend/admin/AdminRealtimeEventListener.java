package com.ludoworldfree.backend.admin;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.core.type.TypeReference;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.ludoworldfree.backend.realtime.DatabaseRealtimeEventBus;
import com.ludoworldfree.backend.websocket.GameRoomWebSocketHandler;
import com.ludoworldfree.backend.websocket.GameWebSocketHandler;
import jakarta.annotation.PostConstruct;
import org.springframework.stereotype.Component;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;

/** Relays admin events received from PostgreSQL to sockets on this Cloud Run instance. */
@Component
public class AdminRealtimeEventListener {
    private static final Logger log = LoggerFactory.getLogger(AdminRealtimeEventListener.class);
    private final DatabaseRealtimeEventBus eventBus;
    private final GameWebSocketHandler gameWebSocket;
    private final GameRoomWebSocketHandler gameRoomWebSocket;
    private final ObjectMapper objectMapper;

    public AdminRealtimeEventListener(DatabaseRealtimeEventBus eventBus,
            GameWebSocketHandler gameWebSocket, GameRoomWebSocketHandler gameRoomWebSocket,
            ObjectMapper objectMapper) {
        this.eventBus = eventBus;
        this.gameWebSocket = gameWebSocket;
        this.gameRoomWebSocket = gameRoomWebSocket;
        this.objectMapper = objectMapper;
    }

    @PostConstruct
    void subscribe() {
        eventBus.addListener(this::receive);
    }

    private void receive(JsonNode event) {
        if (!"admin_portal".equals(event.path("route").asText())
                || eventBus.instanceId().equals(event.path("sourceInstanceId").asText())) return;
        JsonNode payload = event.path("payload");
        if (!payload.isObject()) return;
        log.info("Relaying cross-instance admin event {} on this backend instance.",
                payload.path("type").asText("unknown"));
        gameWebSocket.broadcastAdminEvent(payload);
        gameRoomWebSocket.broadcastAdminEvent(objectMapper.convertValue(payload,
                new TypeReference<java.util.Map<String, Object>>() {}));
    }
}
