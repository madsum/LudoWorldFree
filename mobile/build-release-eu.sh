#!/usr/bin/env bash
set -Eeuo pipefail

PROJECT_ID="${PROJECT_ID:-ludo-world-free3}"
REGION="${REGION:-europe-west1}"
SERVICE_NAME="${BACKEND_SERVICE:-ludo-websocket-backend}"
GAME_CLIENT_KEY_SECRET="${GAME_CLIENT_KEY_SECRET:-ludo-admin-portal-game-client-key}"
SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"

for command in gcloud flutter; do
  if ! command -v "$command" >/dev/null 2>&1; then
    printf 'Required command not found: %s\n' "$command" >&2
    exit 1
  fi
done

printf 'Reading backend URL from Cloud Run service %s (%s, project %s)...\n' \
  "$SERVICE_NAME" "$REGION" "$PROJECT_ID"
BACKEND_URL="$(gcloud run services describe "$SERVICE_NAME" \
  --project="$PROJECT_ID" \
  --region="$REGION" \
  --format='value(status.url)')"
if [[ -z "$BACKEND_URL" ]]; then
  printf 'Could not read the Cloud Run service URL. Check the service, region, project, and gcloud access.\n' >&2
  exit 1
fi

printf 'Reading game client key from Secret Manager...\n'
GAME_CLIENT_KEY="$(gcloud secrets versions access latest \
  --secret="$GAME_CLIENT_KEY_SECRET" \
  --project="$PROJECT_ID")"
if [[ -z "$GAME_CLIENT_KEY" ]]; then
  printf 'Secret %s is empty or unavailable in project %s.\n' \
    "$GAME_CLIENT_KEY_SECRET" "$PROJECT_ID" >&2
  exit 1
fi

WEBSOCKET_URL="${BACKEND_URL/https:/wss:}/ws"
export BACKEND_URL GAME_CLIENT_KEY WEBSOCKET_URL
API_BASE_URL="${BACKEND_URL}/api/v1"

printf 'Building universal Android APK for %s...\n' "$BACKEND_URL"
cd "$SCRIPT_DIR"
flutter pub get
flutter build apk --release \
  --dart-define="API_BASE_URL=${API_BASE_URL}" \
  --dart-define="WEBSOCKET_URL=${WEBSOCKET_URL}" \
  --dart-define="GAME_CLIENT_KEY=${GAME_CLIENT_KEY}"

printf '\nBuild complete: %s\n' "$SCRIPT_DIR/build/app/outputs/flutter-apk/app-release.apk"
