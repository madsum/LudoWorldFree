# Cloud cost dashboard setup

The Cloud page in the admin portal and Android app reads from the backend. It uses Cloud Monitoring for Cloud Run load and a Cloud Billing export in BigQuery for actual costs. Cost data stays unavailable until the billing export is enabled and its table is configured.

## Enable billing export

1. In Google Cloud Console, open **Billing → Billing export** and select the billing account that pays for `ludo-world-free3`.
2. On **BigQuery export**, enable **Standard usage cost**. It provides project, service, SKU, cost, credits, and currency. Enable **Detailed usage cost** only if you also want resource-level billing detail; the dashboard currently groups by service and SKU.
3. Choose `ludo-world-free3` as the BigQuery dataset project (or another project linked to the same billing account) and create/select a dataset. Choose a supported dataset location carefully; BigQuery dataset locations cannot be changed later.
4. Wait for the export table to appear. Standard export table names look like `gcp_billing_export_v1_<BILLING_ACCOUNT_ID>`. Copy the complete `project.dataset.table` name.

Google says the first billing rows can take a few hours to appear. Exported data is for the billing account and the dashboard filters it to project ID `ludo-world-free3`. [Google's setup guide](https://docs.cloud.google.com/billing/docs/how-to/export-data-bigquery-setup) explains the export permissions and [standard table schema](https://docs.cloud.google.com/billing/docs/how-to/export-data-bigquery-tables/standard-usage) lists the generated table name and fields.

## Grant read access to the backend

The Cloud Run runtime identity needs Monitoring Viewer on `ludo-world-free3`, BigQuery Job User on the project used to run queries, and BigQuery Data Viewer on the export dataset. The deployment script defaults to the project's Compute Engine default service account. If the Cloud Run service has a dedicated service account, use that identity instead.

```bash
PROJECT_ID=ludo-world-free3
PROJECT_NUMBER="$(gcloud projects describe "$PROJECT_ID" --format='value(projectNumber)')"
RUNTIME_SA="$(gcloud run services describe ludo-websocket-backend \
  --project="$PROJECT_ID" --region=europe-west1 \
  --format='value(spec.template.spec.serviceAccountName)')"
if [[ -z "$RUNTIME_SA" ]]; then
  RUNTIME_SA="${PROJECT_NUMBER}-compute@developer.gserviceaccount.com"
fi

gcloud projects add-iam-policy-binding "$PROJECT_ID" \
  --member="serviceAccount:${RUNTIME_SA}" --role="roles/monitoring.viewer"
gcloud projects add-iam-policy-binding "$PROJECT_ID" \
  --member="serviceAccount:${RUNTIME_SA}" --role="roles/bigquery.jobUser"
BQ_PROJECT=ludo-world-free3
BQ_DATASET=12634693552968670954
ACL_FILE="$(mktemp)"
trap 'rm -f "$ACL_FILE"' EXIT
bq show --format=prettyjson "${BQ_PROJECT}:${BQ_DATASET}" |
  jq --arg email "$RUNTIME_SA" \
    '.access = ((.access // []) | if any(.[]; .userByEmail == $email and .role == "READER") then . else . + [{"role":"READER","userByEmail":$email}] end)' \
    > "$ACL_FILE"
bq update --source "$ACL_FILE" "${BQ_PROJECT}:${BQ_DATASET}"
```

This adds the runtime service account as a dataset reader while preserving existing dataset access entries. The dataset access grant is separate from the project-level IAM grants above.

## Configure and deploy

Do not use the example placeholder as the value. This command finds the Standard Billing export table in the dataset that was granted above, then deploys only to `europe-west1`:

```bash
cd ~/dev/LudoWorldFree
PROJECT_ID=ludo-world-free3
BQ_PROJECT=ludo-world-free3
BQ_DATASET=12634693552968670954
TABLE_ID="$(bq ls --format=prettyjson "${BQ_PROJECT}:${BQ_DATASET}" | jq -r '[.[]? | .tableReference.tableId? // empty | select(startswith("gcp_billing_export_v1_"))][0] // empty')"
if [[ -z "$TABLE_ID" ]]; then
  echo "No Standard Billing export table found in ${BQ_PROJECT}:${BQ_DATASET}" >&2
  exit 1
fi
PROJECT_ID="$PROJECT_ID" \
CLOUD_BILLING_EXPORT_TABLE="${BQ_PROJECT}.${BQ_DATASET}.${TABLE_ID}" \
./backend/deploy-europe-west1.sh
```

The backend reads the BigQuery dataset location automatically. Successful BigQuery cost results are cached for 15 minutes; failures are retried after 15 seconds so setup changes appear quickly. Monitoring summaries are cached for 1 minute when successful and retried after 15 seconds when unavailable. The page shows the Google API error detail if a request still fails. Scale alerts are advisory and do not automatically change Cloud Run settings.
