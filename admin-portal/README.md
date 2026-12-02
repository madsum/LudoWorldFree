# Ludo World Free Admin Portal

The React/Vite dashboard is served by the existing Spring Boot game backend at `/admin/`. Its admin and game-client APIs use the existing Cloud SQL database, with portal tables prefixed `ludo_admin_`.

## Local development

Start the backend from `backend/`:

```bash
ADMIN_USERNAME=admin ADMIN_PASSWORD='change-this-password' \
  mvn spring-boot:run
```

In another terminal:

```bash
cd admin-portal
npm install
npm run dev
```

Open `http://localhost:5173/admin/`. Vite proxies `/api` to Spring Boot on port 8080. The dev profile uses H2 and creates the admin tables at startup. Set `ADMIN_JWT_SECRET` and `GAME_CLIENT_KEY` to custom values when exercising authenticated game-client calls; development defaults are provided by Spring.

## Admin API

All `/api/v1/admin/**` routes except login require `Authorization: Bearer <JWT>`. Configure `ADMIN_USERNAME` and either `ADMIN_PASSWORD` or `ADMIN_PASSWORD_HASH`. Tokens expire after 12 hours. Production signing key `ADMIN_JWT_SECRET` must contain at least 32 bytes.

| Method | Path | Purpose |
| --- | --- | --- |
| `POST` | `/api/v1/admin/login` | Exchange username/password for an admin JWT |
| `GET` | `/api/v1/admin/stats` | Current connected online player and feedback counts |
| `GET` | `/api/v1/admin/online-players` | Distinct connected players with saved profile and connection details |
| `GET` / `POST` | `/api/v1/admin/announcements` | List history or create and broadcast an announcement |
| `PATCH` | `/api/v1/admin/announcements/{id}` | Deactivate an announcement |
| `POST` | `/api/v1/admin/announcements/{id}/resend` | Resend a fresh 24-hour copy |
| `GET` | `/api/v1/admin/feedback` | List inbox messages |
| `PATCH` / `DELETE` | `/api/v1/admin/feedback/{id}` | Update status/note/reply or remove feedback |

Announcement categories are `Maintenance Break`, `New Feature`, `Special Event`, and `Urgent Alert`. Display types are `popup` and `marquee`; `ttlSeconds` accepts `3600`, `86400`, or `604800`. Titles are limited to 50 characters and messages to 200.

## Game client API

All game-client HTTP calls require `x-game-client-key: <GAME_CLIENT_KEY>`.

| Method | Path | Purpose |
| --- | --- | --- |
| `GET` | `/api/v1/announcements/latest` | Fetch active, unexpired notices at app launch/reconnect |
| `POST` | `/api/v1/feedback` | Submit a player feedback item |
| `GET` | `/api/v1/feedback/replies?playerId=...` | Fetch saved replies after reconnecting |

Feedback is limited to five submissions per IP per hour, with validation for player identity, platform, category, version, and message length. The rate limiter is process-local; use an edge or shared limiter if a stricter cross-instance quota is required.

### WebSocket events

Game clients connect to `wss://<backend-host>/ws`. After opening, identify the player with:

```json
{"type":"identify","playerId":"player-123","gameClientKey":"<GAME_CLIENT_KEY>"}
```

The server confirms with `{"type":"identified","playerId":"player-123"}`. An announcement is delivered as:

```json
{
  "type": "ADMIN_BROADCAST",
  "announcement": {
    "id": "uuid",
    "category": "New Feature",
    "title": "✨ New Ludo Board Unlocked!",
    "message": "Check out the new Royal Palace board now available in the lobby!",
    "displayType": "popup",
    "expiresAt": "2026-12-09T12:00:00Z",
    "active": true,
    "receivedCount": 3,
    "createdAt": "2026-12-02T12:00:00Z",
    "sentAt": "2026-12-02T12:00:00Z"
  }
}
```

Point-to-point admin replies use `{"type":"FEEDBACK_REPLY","playerId":"player-123","feedbackId":"uuid","message":"Thanks for reporting this!","sentAt":"2026-12-02T12:00:00Z"}`. The socket should reconnect with backoff and fetch latest announcements/replies after reconnecting. Cloud Run routes broadcasts between instances through the existing PostgreSQL realtime event bus; player presence uses expiring database leases.

### Mobile client example

```javascript
const API = 'https://<backend-host>/api/v1';
const WS = 'wss://<backend-host>/ws';
const GAME_CLIENT_KEY = '<GAME_CLIENT_KEY>';

async function loadAnnouncements() {
  const response = await fetch(`${API}/announcements/latest`, {
    headers: { 'x-game-client-key': GAME_CLIENT_KEY },
  });
  return response.ok ? response.json() : [];
}

const socket = new WebSocket(WS);
socket.onopen = () => socket.send(JSON.stringify({
  type: 'identify', playerId, gameClientKey: GAME_CLIENT_KEY,
}));
socket.onmessage = ({ data }) => {
  const event = JSON.parse(data);
  if (event.type === 'ADMIN_BROADCAST') showAnnouncement(event.announcement);
  if (event.type === 'FEEDBACK_REPLY') showReply(event.message);
};

async function sendFeedback(message) {
  return fetch(`${API}/feedback`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', 'x-game-client-key': GAME_CLIENT_KEY },
    body: JSON.stringify({ playerId, playerName, platform, appVersion, category, message }),
  });
}
```

The Flutter app fetches active announcements on process startup and app resume, then shows popup and marquee messages in a global app-level host. It deduplicates messages after display and keeps active broadcasts pending on the server until their configured TTL expires. Rebuild the game client with GAME_CLIENT_KEY after changing client integration.

## Deploy

Run the existing combined deployment script. It builds one image containing the Vite dashboard and Spring Boot backend, applies Flyway migrations to the existing `ludo` database, and configures Cloud Run WebSockets with a 60-minute request timeout and session affinity.

```bash
bash deploy-google-cloud.sh
```

`bash admin-portal/deploy-gcp.sh` deploys the combined backend/admin service only. For the EU-only deployment, use `bash backend/deploy-europe-west1.sh`; it pins the backend and bundled portal deployment to `europe-west1`.

The script uses the existing Cloud SQL instance and `db-user` / `db-password` Secret Manager entries. On first run it asks for an admin password and creates/reuses Secret Manager values for the password, JWT signing key, and game client key. The dashboard is available at `https://<backend-host>/admin/`.
