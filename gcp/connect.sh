#!/usr/bin/env bash
# KubeAce FinOps - connect a Google Cloud billing account (read-only).
#
# Runs in Google Cloud Shell, already signed in as you. The easiest way is the
# "Open in Cloud Shell" button on the FinOps GCP card, which opens this folder
# with a step-by-step guide (tutorial.md). Then:
#
#   bash connect.sh <FinOps service account shown on the card>
#
# (or just `bash connect.sh` and paste it when asked).
#
# What it does:
#   1. picks the billing account and the project that holds (or will hold) the
#      BigQuery billing export
#   2. finds an existing "Detailed usage cost" export table, or creates the
#      dataset and prints the one console link needed to switch the export on
#      (Google has no API for that single step)
#   3. grants the FinOps service account READ-ONLY access to that dataset only
#      (BigQuery Data Viewer). FinOps runs its queries in its own project, so you
#      are never billed for them, and no key is created or shared
#   4. prints the three values to paste into FinOps
#
# It changes nothing else, and every command it runs is in this file.
# Needs: Billing Account Administrator (to see the billing account) and
# BigQuery Admin or Owner on the export project.
set -euo pipefail

DATASET="${FINOPS_DATASET:-finops_billing_export}"
LOCATION="${FINOPS_BQ_LOCATION:-US}"

say()  { printf '\033[1;34m==>\033[0m %s\n' "$*"; }
ok()   { printf '\033[1;32m ✓\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m !\033[0m %s\n' "$*" >&2; }
die()  { printf '\033[1;31m ✗\033[0m %s\n' "$*" >&2; exit 1; }

if ! command -v gcloud >/dev/null || ! command -v bq >/dev/null; then
  die "gcloud/bq not found - run this in Google Cloud Shell (https://shell.cloud.google.com)."
fi

# --- 0. The FinOps service account (shown on your FinOps GCP card) -------------
# Each FinOps workspace has its own service account, so only YOUR workspace can
# read the dataset you share.
FINOPS_SA="${1:-${FINOPS_SA:-}}"
if [ -z "$FINOPS_SA" ]; then
  printf 'Paste the FinOps service account from your FinOps GCP card: ' >&2
  read -r FINOPS_SA </dev/tty || true
fi
FINOPS_SA="$(tr -d '[:space:]' <<<"$FINOPS_SA")"
if ! [[ "$FINOPS_SA" =~ ^[a-z][a-z0-9-]{4,28}[a-z0-9]@[a-z][a-z0-9-]{4,28}[a-z0-9]\.iam\.gserviceaccount\.com$ ]]; then
  die "\"$FINOPS_SA\" is not a service account address. Copy it from the FinOps GCP card (it ends in .iam.gserviceaccount.com)."
fi
ok "FinOps service account $FINOPS_SA"

pick() { # pick <prompt> <lines...> -> echoes the chosen line's first field
  local prompt="$1"; shift
  local rows=("$@")
  if [ "${#rows[@]}" -eq 1 ]; then cut -f1 <<<"${rows[0]}"; return; fi
  printf '%s\n' "$prompt" >&2
  for i in "${!rows[@]}"; do printf '  %2d) %s\n' "$((i + 1))" "$(tr '\t' ' ' <<<"${rows[$i]}")" >&2; done
  local n; printf '  Number [1]: ' >&2; read -r n </dev/tty || n=1; n="${n:-1}"
  if ! [[ "$n" =~ ^[0-9]+$ ]] || [ "$n" -lt 1 ] || [ "$n" -gt "${#rows[@]}" ]; then die "Invalid choice: $n"; fi
  cut -f1 <<<"${rows[$((n - 1))]}"
}

# --- 1. Billing account + project ---------------------------------------------
if [ -z "${FINOPS_BILLING_ACCOUNT:-}" ]; then
  mapfile -t BAS < <(gcloud billing accounts list --filter=open=true --format='value(name.basename(),displayName)')
  [ "${#BAS[@]}" -gt 0 ] || die "No open billing accounts visible to $(gcloud config get-value account 2>/dev/null)."
  FINOPS_BILLING_ACCOUNT="$(pick 'Which billing account?' "${BAS[@]}")"
fi
BA="$FINOPS_BILLING_ACCOUNT"
BA_TABLE_SUFFIX="${BA//-/_}"
ok "Billing account $BA"

PROJECT="${FINOPS_PROJECT:-$(gcloud config get-value project 2>/dev/null || true)}"
if [ -z "$PROJECT" ]; then
  mapfile -t PRJ < <(gcloud projects list --format='value(projectId,name)' --limit=50)
  PROJECT="$(pick 'Which project holds (or should hold) the billing export?' "${PRJ[@]}")"
fi
ok "Project $PROJECT"
gcloud services enable bigquery.googleapis.com --project "$PROJECT" >/dev/null

# --- 2. Find or prepare the detailed billing export ---------------------------
TABLE="gcp_billing_export_resource_v1_${BA_TABLE_SUFFIX}"
FOUND_DS=""
say "Looking for an existing detailed billing export table ($TABLE)"
for ds in $(bq ls --project_id="$PROJECT" --max_results=1000 --format=json 2>/dev/null \
            | jq -r '.[].datasetReference.datasetId'); do
  if bq show --format=none "$PROJECT:$ds.$TABLE" >/dev/null 2>&1; then FOUND_DS="$ds"; break; fi
done

EXPORT_PENDING=false
if [ -n "$FOUND_DS" ]; then
  DATASET="$FOUND_DS"
  ok "Found $PROJECT:$DATASET.$TABLE - historical data will load right away"
else
  if ! bq show --format=none "$PROJECT:$DATASET" >/dev/null 2>&1; then
    bq --location="$LOCATION" mk --dataset --description "Cloud Billing export read by FinOps" "$PROJECT:$DATASET" >/dev/null
  fi
  ok "Dataset $PROJECT:$DATASET ready"
  EXPORT_PENDING=true
fi

# --- 3. Read-only access for FinOps on this dataset only ----------------------
say "Granting $FINOPS_SA read-only access to $PROJECT:$DATASET"
TMP="$(mktemp)"; trap 'rm -f "$TMP"' EXIT
bq show --format=prettyjson "$PROJECT:$DATASET" \
  | jq --arg sa "$FINOPS_SA" '
      .access |= ((. // []) | map(select(.userByEmail != $sa)) + [{role: "READER", userByEmail: $sa}])
      | {access: .access}' >"$TMP"
bq update --source "$TMP" "$PROJECT:$DATASET" >/dev/null
ok "Access granted (BigQuery Data Viewer on this dataset only)"

# --- 4. Values for FinOps ----------------------------------------------------
cat <<EOF

  Paste these into FinOps (Connect GCP, step 3):

    Billing account ID   $BA
    Project ID           $PROJECT
    Dataset ID           $DATASET
EOF

if [ "$EXPORT_PENDING" = true ]; then
  cat <<EOF

  One last click (Google has no API for this step):
    1. Open https://console.cloud.google.com/billing/$BA/export?project=$PROJECT
    2. Under "Detailed usage cost" click "Edit settings"
    3. Project: $PROJECT    Dataset: $DATASET    then Save

  FinOps shows "waiting for data" until Google writes the first rows (usually a few hours).
EOF
fi
