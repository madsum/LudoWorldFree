# Mobile game client integration

Use the existing Spring Boot Cloud Run origin for REST and WSS. Keep the game client key in the mobile app configuration and require the normal player login/session before opening the player-specific socket. The key authenticates a game build, while the player session must authenticate `playerId` in the game's account system.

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
            "ADMIN_BROADCAST" -> showAnnouncement(
                event.getJSONObject("announcement") // popup or marquee, based on displayType
            )
            "FEEDBACK_REPLY" -> showPrivateFeedbackReply(event.getString("message"))
        }
    }
})

// Fetch active notices when the app opens (also call after socket reconnection).
val latest = URL("$baseUrl/api/v1/announcements/latest").openConnection().apply {
    setRequestProperty("x-game-client-key", clientKey)
}.getInputStream().bufferedReader().readText()
showActiveAnnouncements(JSONArray(latest))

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

For iOS, use `URLSessionWebSocketTask` with the same `/ws` URL, send the `identify` JSON message after connecting, and decode each text frame as JSON. Handle `ADMIN_BROADCAST` and `FEEDBACK_REPLY` by `type`, then render `announcement.displayType` as the matching in-game component. Use HTTPS/WSS only in production, reconnect with bounded exponential backoff, and fetch `/announcements/latest` and saved feedback replies after reconnecting.

Do not treat the sample as a substitute for the game's authenticated player session. If a player ID can be changed by a modified client, bind the identity to a signed game token or validate it in an authenticated gateway before exposing private feedback replies.

## Broadcast troubleshooting

1. In the mobile app's debug console, filter for [AdminBroadcast]. Expected messages include startup announcement fetch, connecting to /ws, socket identify, then received identified.
2. Send a new broadcast from the admin portal. The game log should show received ADMIN_BROADCAST. If it shows identity_rejected, rebuild the game with the current GAME_CLIENT_KEY.
3. Check backend Cloud Run logs:

   ```
   gcloud run services logs read ludo-websocket-backend \
     --region=europe-west1 --limit=100
   ```

   Look for Admin broadcast created, Game client identified on /ws, and Admin event delivered. Rejected /ws player identification means the game key was missing or wrong.
4. Fetch /api/v1/announcements/latest with the x-game-client-key header. A 200 response with the active announcement confirms persistence and client-key configuration; 401 points to a missing or wrong key.

The admin portal history shows receivedCount, the online count recorded when the broadcast was created. It is not a per-device delivery receipt.

The game key must be compiled into the game client. For local Flutter runs, use:

```
flutter run \
  --dart-define=API_BASE_URL=https://<backend-cloud-run-url>/api/v1 \
  --dart-define=WEBSOCKET_URL=wss://<backend-cloud-run-url>/ws \
  --dart-define=GAME_CLIENT_KEY=<value-from-secret-manager>
```

After updating the Flutter source, rebuild and reinstall/release the Android or iOS app with these defines. Deploying Spring Boot alone does not update an already installed game binary.
