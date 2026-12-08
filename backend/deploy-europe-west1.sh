#!/usr/bin/env bash
set -Eeuo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd -- "$SCRIPT_DIR/.." && pwd)"
cd "$REPO_ROOT"

export PROJECT_ID="${PROJECT_ID:-ludo-world-free3}"
export REGION="europe-west1"
export BACKEND_SERVICE="${BACKEND_SERVICE:-${SERVICE_NAME:-ludo-websocket-backend}}"
export SQL_INSTANCE="${SQL_INSTANCE:-${CLOUD_SQL_INSTANCE:-ludo-world-free3:us-central1:lodu-postgres-instance}}"
export DATABASE_NAME="${DATABASE_NAME:-ludo}"
export DATABASE_USER_SECRET="${DATABASE_USER_SECRET:-${DB_USER_SECRET:-db-user}}"
export DATABASE_PASSWORD_SECRET="${DATABASE_PASSWORD_SECRET:-${DB_PASSWORD_SECRET:-db-password}}"
export BACKEND_ONLY=1

BQ_PROJECT="${BQ_PROJECT:-$PROJECT_ID}"
BQ_DATASET="${BQ_DATASET:-12634693552968670954}"
for command in bq jq; do
  if ! command -v "$command" >/dev/null 2>&1; then
    printf 'Required command not found: %s\n' "$command" >&2
    exit 1
  fi
done

echo "Finding the Standard Billing export table in ${BQ_PROJECT}:${BQ_DATASET}..."
TABLE_ID="$(bq ls --format=prettyjson "${BQ_PROJECT}:${BQ_DATASET}" |
  jq -r '[.[]? | .tableReference.tableId? // empty | select(startswith("gcp_billing_export_v1_"))][0] // empty')"
if [[ -z "$TABLE_ID" ]]; then
  printf 'No Standard Billing export table found in %s:%s\n' "$BQ_PROJECT" "$BQ_DATASET" >&2
  exit 1
fi

export CLOUD_BILLING_EXPORT_TABLE="${BQ_PROJECT}.${BQ_DATASET}.${TABLE_ID}"
echo "Using billing export table ${CLOUD_BILLING_EXPORT_TABLE}."

echo "Deploying the Spring Boot backend and bundled admin portal to europe-west1."
exec bash "$REPO_ROOT/deploy-google-cloud.sh"
