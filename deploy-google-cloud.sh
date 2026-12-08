#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

PROJECT_ID="${PROJECT_ID:-$(gcloud config get-value project 2>/dev/null)}"
REGION="${REGION:-europe-west1}"
BACKEND_SERVICE="${BACKEND_SERVICE:-ludo-websocket-backend}"
WEB_SERVICE="${WEB_SERVICE:-ludo-world-web}"
ARTIFACT_REPOSITORY="${ARTIFACT_REPOSITORY:-cloud-run-source-deploy}"
SQL_INSTANCE="${SQL_INSTANCE:-ludo-world-free3:us-central1:lodu-postgres-instance}"
DATABASE_NAME="${DATABASE_NAME:-ludo}"
DATABASE_USER_SECRET="${DATABASE_USER_SECRET:-db-user}"
DATABASE_PASSWORD_SECRET="${DATABASE_PASSWORD_SECRET:-db-password}"
ADMIN_USERNAME="${ADMIN_USERNAME:-admin}"
ADMIN_PASSWORD_SECRET="${ADMIN_PASSWORD_SECRET:-ludo-admin-portal-admin-password}"
ADMIN_JWT_SECRET_NAME="${ADMIN_JWT_SECRET_NAME:-ludo-admin-portal-jwt-secret}"
GAME_CLIENT_KEY_SECRET="${GAME_CLIENT_KEY_SECRET:-ludo-admin-portal-game-client-key}"
ADMIN_PASSWORD="${ADMIN_PASSWORD:-}"
ADMIN_JWT_SECRET="${ADMIN_JWT_SECRET:-}"
GAME_CLIENT_KEY="${GAME_CLIENT_KEY:-}"
VOICE_TURN_URLS="${VOICE_TURN_URLS:-}"
TURN_SECRET_NAME="${TURN_SECRET_NAME:-voice-turn-shared-secret}"

if [[ -z "$PROJECT_ID" || "$PROJECT_ID" == "(unset)" ]]; then
  echo "Set PROJECT_ID or configure a default project with gcloud config." >&2
  exit 1
fi

gcloud config set project "$PROJECT_ID"
gcloud services enable \
  run.googleapis.com \
  cloudbuild.googleapis.com \
  artifactregistry.googleapis.com \
  secretmanager.googleapis.com \
  monitoring.googleapis.com \
  bigquery.googleapis.com \
  sqladmin.googleapis.com

gcloud artifacts repositories describe "$ARTIFACT_REPOSITORY" \
  --location="$REGION" >/dev/null 2>&1 || \
  gcloud artifacts repositories create "$ARTIFACT_REPOSITORY" \
    --repository-format=docker \
    --location="$REGION" \
    --description="Cloud Run application images"

PROJECT_NUMBER="$(gcloud projects describe "$PROJECT_ID" --format='value(projectNumber)')"
for member in "serviceAccount:${PROJECT_NUMBER}@cloudbuild.gserviceaccount.com" \
  "serviceAccount:service-${PROJECT_NUMBER}@gcp-sa-cloudbuild.iam.gserviceaccount.com"; do
  gcloud artifacts repositories add-iam-policy-binding "$ARTIFACT_REPOSITORY" \
    --location="$REGION" --member="$member" --role=roles/artifactregistry.writer \
    --project="$PROJECT_ID" --quiet >/dev/null
done

# Cloud Run throttles background CPU. Lazy connector refresh avoids scheduled
# metadata refreshes being paused while the instance is idle.
# The Cloud SQL connector encrypts the connection itself. Disable pgjdbc's
# separate SSL negotiation to avoid a second TLS handshake over its socket.
JDBC_URL="jdbc:postgresql:///${DATABASE_NAME}?cloudSqlInstance=${SQL_INSTANCE}&socketFactory=com.google.cloud.sql.postgres.SocketFactory&cloudSqlRefreshStrategy=lazy&sslmode=disable"

secret_value() {
  gcloud secrets versions access latest --secret="$1" --project="$PROJECT_ID" 2>/dev/null || true
}
ensure_secret() {
  local secret_name="$1" secret_data="$2"
  gcloud secrets describe "$secret_name" --project="$PROJECT_ID" >/dev/null 2>&1 || \
    gcloud secrets create "$secret_name" --replication-policy=automatic --project="$PROJECT_ID"
  printf '%s' "$secret_data" | gcloud secrets versions add "$secret_name" \
    --data-file=- --project="$PROJECT_ID" >/dev/null
}

if [[ -z "$ADMIN_PASSWORD" ]]; then ADMIN_PASSWORD="$(secret_value "$ADMIN_PASSWORD_SECRET")"; fi
if [[ -z "$ADMIN_PASSWORD" ]]; then
  read -rsp "Set admin password (12+ characters): " ADMIN_PASSWORD
  printf '\n'
fi
if [[ ${#ADMIN_PASSWORD} -lt 12 ]]; then
  echo "ADMIN_PASSWORD must contain at least 12 characters." >&2
  exit 1
fi
if [[ -z "$ADMIN_JWT_SECRET" ]]; then ADMIN_JWT_SECRET="$(secret_value "$ADMIN_JWT_SECRET_NAME")"; fi
if [[ -z "$ADMIN_JWT_SECRET" ]]; then ADMIN_JWT_SECRET="$(openssl rand -hex 32)"; fi
if [[ -z "$GAME_CLIENT_KEY" ]]; then GAME_CLIENT_KEY="$(secret_value "$GAME_CLIENT_KEY_SECRET")"; fi
if [[ -z "$GAME_CLIENT_KEY" ]]; then GAME_CLIENT_KEY="$(openssl rand -hex 32)"; fi
ensure_secret "$ADMIN_PASSWORD_SECRET" "$ADMIN_PASSWORD"
ensure_secret "$ADMIN_JWT_SECRET_NAME" "$ADMIN_JWT_SECRET"
ensure_secret "$GAME_CLIENT_KEY_SECRET" "$GAME_CLIENT_KEY"
RUNTIME_SERVICE_ACCOUNT="${RUNTIME_SERVICE_ACCOUNT:-${PROJECT_NUMBER}-compute@developer.gserviceaccount.com}"
for secret_name in "$DATABASE_USER_SECRET" "$DATABASE_PASSWORD_SECRET" \
  "$ADMIN_PASSWORD_SECRET" "$ADMIN_JWT_SECRET_NAME" "$GAME_CLIENT_KEY_SECRET"; do
  gcloud secrets add-iam-policy-binding "$secret_name" \
    --member="serviceAccount:${RUNTIME_SERVICE_ACCOUNT}" \
    --role="roles/secretmanager.secretAccessor" \
    --project="$PROJECT_ID" --quiet >/dev/null
done
if [[ -n "$VOICE_TURN_URLS" ]]; then
  gcloud secrets add-iam-policy-binding "$TURN_SECRET_NAME" \
    --member="serviceAccount:${RUNTIME_SERVICE_ACCOUNT}" \
    --role="roles/secretmanager.secretAccessor" \
    --project="$PROJECT_ID" --quiet >/dev/null
fi
gcloud projects add-iam-policy-binding "$PROJECT_ID" \
  --member="serviceAccount:${RUNTIME_SERVICE_ACCOUNT}" \
  --role="roles/cloudsql.client" --quiet >/dev/null
unset ADMIN_PASSWORD ADMIN_JWT_SECRET

IMAGE_URI="${REGION}-docker.pkg.dev/${PROJECT_ID}/${ARTIFACT_REPOSITORY}/${BACKEND_SERVICE}:$(date -u +%Y%m%d%H%M%S)"
gcloud builds submit . \
  --config=backend/cloudbuild.admin-portal.yaml \
  --substitutions="_IMAGE_URI=${IMAGE_URI}" \
  --project="$PROJECT_ID" \
  --region="$REGION"

ENV_VARS="^|^SPRING_PROFILES_ACTIVE=prod|SPRING_DATASOURCE_URL=${JDBC_URL}|APP_CORS_ALLOWED_ORIGINS=*|DB_POOL_MAX_SIZE=5|DB_POOL_MIN_IDLE=1|ADMIN_USERNAME=${ADMIN_USERNAME}|SPRING_JPA_SHOW_SQL=false|CLOUD_PROJECT_ID=${PROJECT_ID}|CLOUD_REGION=${REGION}|CLOUD_RUN_SERVICE=${BACKEND_SERVICE}|CLOUD_RUN_MAX_INSTANCES=${MAX_INSTANCES:-5}|CLOUD_RUN_CONCURRENCY=500|CLOUD_RUN_CPU=1|CLOUD_RUN_MEMORY=1Gi|CLOUD_SQL_INSTANCE_ID=${SQL_INSTANCE}"
if [[ -n "${CLOUD_BILLING_EXPORT_TABLE:-}" ]]; then
  ENV_VARS+="|CLOUD_BILLING_EXPORT_TABLE=${CLOUD_BILLING_EXPORT_TABLE}"
  ENV_VARS+="|CLOUD_BILLING_QUERY_PROJECT_ID=${CLOUD_BILLING_QUERY_PROJECT_ID:-$PROJECT_ID}"
fi
SECRET_BINDINGS="SPRING_DATASOURCE_USERNAME=${DATABASE_USER_SECRET}:latest,SPRING_DATASOURCE_PASSWORD=${DATABASE_PASSWORD_SECRET}:latest,ADMIN_PASSWORD=${ADMIN_PASSWORD_SECRET}:latest,ADMIN_JWT_SECRET=${ADMIN_JWT_SECRET_NAME}:latest,GAME_CLIENT_KEY=${GAME_CLIENT_KEY_SECRET}:latest"
if [[ -n "$VOICE_TURN_URLS" ]]; then
  ENV_VARS+="|VOICE_TURN_URLS=${VOICE_TURN_URLS}"
  SECRET_BINDINGS+=",VOICE_TURN_SHARED_SECRET=${TURN_SECRET_NAME}:latest"
fi

gcloud run deploy "$BACKEND_SERVICE" \
  --image="$IMAGE_URI" \
  --region="$REGION" \
  --platform=managed \
  --cpu=1 \
  --memory=1Gi \
  --concurrency=500 \
  --min=1 \
  --max="${MAX_INSTANCES:-5}" \
  --timeout=3600 \
  --session-affinity \
  --allow-unauthenticated \
  --add-cloudsql-instances="$SQL_INSTANCE" \
  --set-env-vars="$ENV_VARS" \
  --set-secrets="$SECRET_BINDINGS"

BACKEND_URL="$(gcloud run services describe "$BACKEND_SERVICE" \
  --region="$REGION" \
  --format='value(status.url)')"
if [[ "${BACKEND_ONLY:-0}" == "1" ]]; then
  echo "Backend: ${BACKEND_URL}"
  echo "Admin portal: ${BACKEND_URL}/admin/"
  exit 0
fi
API_BASE_URL="${BACKEND_URL}/api/v1"
WEBSOCKET_URL="${BACKEND_URL/https:/wss:}/ws"
IMAGE_URI="${REGION}-docker.pkg.dev/${PROJECT_ID}/${ARTIFACT_REPOSITORY}/${WEB_SERVICE}:$(date -u +%Y%m%d%H%M%S)"

gcloud builds submit mobile \
  --config=mobile/cloudbuild.yaml \
  --substitutions="_API_BASE_URL=${API_BASE_URL},_WEBSOCKET_URL=${WEBSOCKET_URL},_GAME_CLIENT_KEY=${GAME_CLIENT_KEY},_IMAGE_URI=${IMAGE_URI}"

gcloud run deploy "$WEB_SERVICE" \
  --image="$IMAGE_URI" \
  --region="$REGION" \
  --platform=managed \
  --allow-unauthenticated

WEB_URL="$(gcloud run services describe "$WEB_SERVICE" \
  --region="$REGION" \
  --format='value(status.url)')"

echo "Backend: ${BACKEND_URL}"
echo "Admin portal: ${BACKEND_URL}/admin/"
echo "Web app: ${WEB_URL}"
echo "The Android/iOS release builds must also be rebuilt with GAME_CLIENT_KEY from Secret Manager."
echo "Set WEB_URL as a trusted OAuth redirect/origin in each provider console where needed."
