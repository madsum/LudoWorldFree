# Mobile game client integration

Use the existing Spring Boot Cloud Run origin for REST and WSS. The Flutter game authenticates game-client requests with `x-game-client-key` and uses the signed-in player's ID to scope mailbox state.

## Kotlin / Android sketch

```kotlin
import okhttp3.Response

val clientKey = BuildConfig.GAME_CLIENT_KEY
val playerId = session.playerId
val baseUrl = "https://<backend-cloud-run-url>"
val request = Request.Builder()
    .url("${baseUrl.replace("https://", "wss://")}/ws")
    .build()
val socket = OkHttpClient().newWebSocket(request, object : WebSocketListener() {
    override fun onOpen(webSocket: WebSocket, response: Response) {
        webSocket.send(JSONObject().put("type", "identify")
            .put("playerId", playerId).put("gameClientKey", clientKey).toString())
    }
    override fun onMessage(webSocket: WebSocket, text: String) {
        val event = JSONObject(text)
        when (event.optString("type")) {
            "ADMIN_ANNOUNCEMENT_AVAILABLE" -> syncAnnouncementMailbox(playerId)
            "FEEDBACK_REPLY" -> showPrivateFeedbackReply(event.getString("message"))
        }
    }
})

// Run at login/startup, when the app resumes, after WSS reconnects, and when
// the mailbox opens. Persist announcements before saving nextCursor.
fun syncAnnouncementMailbox(playerId: String) {
    // GET /api/v1/announcements/mailbox/sync?playerId=<id>&cursor=<saved>&limit=100
    // Header: x-game-client-key: <clientKey>
    // Response: { announcements: [...], nextCursor: 42, hasMore: false,
    //             unreadCount: 3, serverTime: "..." }
    // Save each page locally, then persist nextCursor. Repeat while hasMore.
}

// When a player opens an announcement, update just that record locally and:
// POST /api/v1/announcements/mailbox/read
// { "playerId": "...", "announcementIds": ["announcement-id"] }
// When they delete one, persist a local tombstone and:
// POST /api/v1/announcements/mailbox/delete
// { "playerId": "...", "announcementIds": ["announcement-id"] }
// Both POSTs require x-game-client-key. Retry failed state syncs later.

// When the player taps Send Feedback:
val body = JSONObject().apply {
    put("playerId", playerId); put("playerName", player.displayName)
    put("platform", "Android"); put("appVersion", BuildConfig.VERSION_NAME)
    put("category", selectedCategory); put("message", message)
}
(URL("$baseUrl/api/v1/feedback").openConnection() as HttpURLConnection).apply {
    requestMethod = "POST"; doOutput = true
    setRequestProperty("Content-Type", "application/json")
    setRequestProperty("x-game-client-key", clientKey)
    outputStream.use { it.write(body.toString().toByteArray()) }
}

// On app start/reconnect, GET /api/v1/feedback/replies?playerId=<encoded id>
// with x-game-client-key to show replies sent while the player was offline.
```

For iOS, use `URLSessionWebSocketTask` with the same `/ws` URL, send the `identify` JSON message after connecting, and decode each text frame as JSON. On `ADMIN_ANNOUNCEMENT_AVAILABLE`, synchronize the mailbox and update the unread badge; do not render popup or marquee messages. Use HTTPS/WSS only in production, reconnect with bounded exponential backoff, and synchronize again after reconnecting.

Do not treat the sample as a substitute for the game's authenticated player session. If a player ID can be changed by a modified client, bind the identity to a signed game token or validate it in an authenticated gateway before exposing private feedback replies.

## Broadcast troubleshooting

1. In the mobile app's debug console, filter for [AdminBroadcast] and [AdminMailbox]. Expected messages include connecting to /ws, socket identify, then a mailbox sync at login/startup and on app resume.
2. Send a new announcement from the admin portal. Connected games receive `ADMIN_ANNOUNCEMENT_AVAILABLE`; the game then fetches the persistent announcement record. If the socket notification is missed, the next sync recovers it.
3. Check backend Cloud Run logs:

   ```
   gcloud run services logs read ludo-websocket-backend \
     --region=europe-west1 --limit=100
   ```

   Look for Admin broadcast created, Game client identified on /ws, and Admin event delivered. Rejected /ws player identification means the game key was missing or wrong.
4. Fetch `/api/v1/announcements/mailbox/sync?playerId=<id>&cursor=0&limit=100` with the `x-game-client-key` header. The response includes valid, not-deleted announcements and the next cursor. Expired messages are omitted and do not count as unread.

The admin portal history shows `receivedCount`, the online count recorded when the announcement was published. It is not a per-device delivery receipt. Announcement TTL is checked by the backend on every sync and by a scheduled expiration task; history remains available to administrators.

The game key must be compiled into the game client. For local Flutter runs, use:

```
flutter run \
  --dart-define=API_BASE_URL=https://<backend-cloud-run-url>/api/v1 \
  --dart-define=WEBSOCKET_URL=wss://<backend-cloud-run-url>/ws \
  --dart-define=GAME_CLIENT_KEY=<value-from-secret-manager>
```

After updating the Flutter source, rebuild and reinstall/release the Android or iOS app with these defines. Deploying Spring Boot alone does not update an already installed game binary.
