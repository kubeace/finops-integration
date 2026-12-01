#!/usr/bin/env bash
# KubeAce FinOps - connect a Google Cloud billing account (read-only).
#
# Runs in Google Cloud Shell, already signed in as you. Click "Connect" on the
# GCP card in FinOps: Cloud Shell opens this folder with a step-by-step guide
# (tutorial.md), and its "Run in Cloud Shell" button runs:
#
#   bash connect.sh
#
# Nothing to copy or paste: FinOps recognises the setup you started from your
# Google sign-in (the same email you use for FinOps). If you use another email
# for Google, the script asks for the code shown on the FinOps GCP card, or
# run `bash connect.sh <code>`.
#
# What it does:
#   1. asks FinOps which service account belongs to your workspace
#   2. picks the billing account and the project that holds (or will hold) the
#      BigQuery billing export
#   3. finds your "Detailed usage cost" export table, or creates a dataset for
#      it and prints the one console link needed to switch the export on
#      (Google has no API for that single setting)
#   4. shows the plan and, once you say yes, grants that service account
#      READ-ONLY access to that dataset only (BigQuery Data Viewer). FinOps runs
#      its queries in its own project, so you are never billed for them, and
#      no key is created or shared
#   5. tells FinOps where the export is, so the FinOps card connects by itself
#
# It changes nothing else, and every command it runs is in this file.
# Needs: Billing Account Administrator (to see the billing account) and
# BigQuery Admin or Owner on the export project.
set -euo pipefail

FINOPS_URL="${FINOPS_URL:-https://finops.kubeace.com}"
DATASET="${FINOPS_DATASET:-finops_billing_export}"
LOCATION="${FINOPS_BQ_LOCATION:-US}"

say()  { printf '\033[1;34m==>\033[0m %s\n' "$*"; }
ok()   { printf '\033[1;32m ✓\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m !\033[0m %s\n' "$*" >&2; }
die()  { printf '\033[1;31m ✗\033[0m %s\n' "$*" >&2; exit 1; }
ask()  { local a; printf '%s' "$1" >&2; read -r a </dev/tty || a=''; printf '%s' "$a"; }

for tool in gcloud bq jq curl; do
  command -v "$tool" >/dev/null || die "$tool not found - run this in Google Cloud Shell (https://shell.cloud.google.com)."
done

# --- FinOps: which setup is this? ----------------------------------------------
# With a code: the code. Without: your Google sign-in (an ID token signed by
# Google that says who you are; FinOps checks it and matches your email to the
# setup you started).
CODE="$(tr -d '[:space:]' <<<"${1:-${FINOPS_CODE:-}}" | tr '[:lower:]' '[:upper:]')"
ID_TOKEN=''

finops() { # finops <start|finish> <json> -> prints the response body; fails unless HTTP 200
  local auth=() out status
  if [ -z "$CODE" ] && [ -n "$ID_TOKEN" ]; then auth=(-H "Authorization: Bearer $ID_TOKEN"); fi
  out="$(curl -sS --max-time 60 -X POST -H 'Content-Type: application/json' "${auth[@]}" \
          --data "$2" -w '\n%{http_code}' "$FINOPS_URL/api/connect/gcp/$1")" || return 2
  status="${out##*$'\n'}"
  printf '%s' "${out%$'\n'*}"
  [ "$status" = 200 ]
}
with_code() { jq -cn --arg code "$CODE" "$1 + (if \$code == \"\" then {} else {code: \$code} end)"; }
error_of() { jq -r '.error // "FinOps did not answer as expected."' 2>/dev/null <<<"$1" || echo "FinOps did not answer as expected."; }

if [ -z "$CODE" ]; then
  ID_TOKEN="$(gcloud auth print-identity-token 2>/dev/null || true)"
fi
say "Finding your FinOps setup"
while :; do
  if RES="$(finops start "$(with_code '{}')")"; then break; fi
  [ -n "${RES:-}" ] || die "Could not reach FinOps at $FINOPS_URL. Check your connection and run the script again."
  warn "$(error_of "$RES")"
  CODE="$(ask 'Paste the code shown on the FinOps GCP card (or press Enter to stop): ' | tr -d '[:space:]' | tr '[:lower:]' '[:upper:]')"
  [ -n "$CODE" ] || die "Stopped. In FinOps, click Connect on GCP (or Open in Cloud Shell on the GCP card), then run this again."
done
FINOPS_SA="$(jq -r '.data.serviceAccountEmail' <<<"$RES")"
if ! [[ "$FINOPS_SA" =~ ^[a-z][a-z0-9-]{4,28}[a-z0-9]@[a-z][a-z0-9-]{4,28}[a-z0-9]\.iam\.gserviceaccount\.com$ ]]; then
  die "FinOps sent an unexpected service account ($FINOPS_SA). Nothing was changed; contact info@kubeace.com."
fi
ok "FinOps setup found: $(jq -r '.data.connectionName' <<<"$RES") · service account $FINOPS_SA"

pick() { # pick <prompt> <lines...> -> echoes the chosen line's first field
  local prompt="$1"; shift
  local rows=("$@")
  if [ "${#rows[@]}" -eq 1 ]; then cut -f1 <<<"${rows[0]}"; return; fi
  printf '%s\n' "$prompt" >&2
  for i in "${!rows[@]}"; do printf '  %2d) %s\n' "$((i + 1))" "$(tr '\t' ' ' <<<"${rows[$i]}")" >&2; done
  local n; n="$(ask '  Number [1]: ')"; n="${n:-1}"
  if ! [[ "$n" =~ ^[0-9]+$ ]] || [ "$n" -lt 1 ] || [ "$n" -gt "${#rows[@]}" ]; then die "Invalid choice: $n"; fi
  cut -f1 <<<"${rows[$((n - 1))]}"
}

# --- Billing account + project --------------------------------------------------
if [ -z "${FINOPS_BILLING_ACCOUNT:-}" ]; then
  mapfile -t BAS < <(gcloud billing accounts list --filter=open=true --format='value(name.basename(),displayName)')
  [ "${#BAS[@]}" -gt 0 ] || die "No open billing accounts visible to $(gcloud config get-value account 2>/dev/null). You need Billing Account Administrator."
  FINOPS_BILLING_ACCOUNT="$(pick 'Which billing account?' "${BAS[@]}")"
fi
BA="$FINOPS_BILLING_ACCOUNT"
BA_TABLE_SUFFIX="${BA//-/_}"
ok "Billing account $BA"

PROJECT="${FINOPS_PROJECT:-$(gcloud config get-value project 2>/dev/null || true)}"
if [ -z "$PROJECT" ]; then
  mapfile -t PRJ < <(gcloud projects list --format='value(projectId,name)' --limit=50)
  [ "${#PRJ[@]}" -gt 0 ] || die "No projects visible to you."
  PROJECT="$(pick 'Which project holds (or should hold) the billing export?' "${PRJ[@]}")"
fi
ok "Project $PROJECT"
# Only looks: turning the BigQuery API on (if it's off) is part of the plan below.
BQ_API_ON=false
if [ -n "$(gcloud services list --enabled --project "$PROJECT" --filter='config.name=bigquery.googleapis.com' --format='value(config.name)' 2>/dev/null)" ]; then
  BQ_API_ON=true
fi

# --- Find the detailed billing export ----------------------------------------
TABLE="gcp_billing_export_resource_v1_${BA_TABLE_SUFFIX}"
FOUND_DS=""
say "Looking for your detailed billing export ($TABLE)"
for ds in $(bq ls --project_id="$PROJECT" --max_results=1000 --format=json 2>/dev/null \
            | jq -r '.[]?.datasetReference.datasetId'); do
  if bq show --format=none "$PROJECT:$ds.$TABLE" >/dev/null 2>&1; then FOUND_DS="$ds"; break; fi
done

EXPORT_PENDING=false
CREATE_DATASET=false
if [ -n "$FOUND_DS" ]; then
  DATASET="$FOUND_DS"
  ok "Found $PROJECT:$DATASET.$TABLE - your history loads right away"
else
  warn "No detailed usage cost export yet"
  EXPORT_PENDING=true
  if ! bq show --format=none "$PROJECT:$DATASET" >/dev/null 2>&1; then CREATE_DATASET=true; fi
fi

# --- The plan: everything it will create or change, then yes ------------------------
printf '\n  Plan (nothing has been changed yet):\n'
[ "$BQ_API_ON" = true ] || printf '    + Turn on the BigQuery API in project %s (needed for the billing export; free)\n' "$PROJECT"
[ "$CREATE_DATASET" = false ] || printf '    + Create BigQuery dataset %s:%s (%s), empty, for the billing export\n' "$PROJECT" "$DATASET" "$LOCATION"
printf '    + Give %s\n      BigQuery Data Viewer (read-only) on dataset %s:%s only\n' "$FINOPS_SA" "$PROJECT" "$DATASET"
printf '  Nothing else changes. No service account, key or password is created in your account.\n'
case "$(ask '  Continue? [Y/n] ')" in
  ''|y|Y|yes|YES|Yes) ;;
  *) die "Stopped. Nothing was changed." ;;
esac

if [ "$BQ_API_ON" = false ]; then
  gcloud services enable bigquery.googleapis.com --project "$PROJECT" >/dev/null
  ok "BigQuery API turned on in $PROJECT"
fi
if [ "$CREATE_DATASET" = true ]; then
  bq --location="$LOCATION" mk --dataset --description "Cloud Billing export read by KubeAce FinOps" "$PROJECT:$DATASET" >/dev/null
  ok "Dataset $PROJECT:$DATASET created"
fi

# --- Read-only access for FinOps on this dataset only ----------------------------
TMP="$(mktemp)"; trap 'rm -f "$TMP"' EXIT
bq show --format=prettyjson "$PROJECT:$DATASET" \
  | jq --arg sa "$FINOPS_SA" '
      .access |= ((. // []) | map(select(.userByEmail != $sa)) + [{role: "READER", userByEmail: $sa}])
      | {access: .access}' >"$TMP"
bq update --source "$TMP" "$PROJECT:$DATASET" >/dev/null
ok "Access granted (BigQuery Data Viewer on $PROJECT:$DATASET only)"

# --- Tell FinOps where the export is ------------------------------------------------
if [ -z "$CODE" ]; then ID_TOKEN="$(gcloud auth print-identity-token 2>/dev/null || true)"; fi  # fresh, in case the run took long
BODY="$(with_code "$(jq -cn --arg b "$BA" --arg p "$PROJECT" --arg d "$DATASET" '{billingAccountId: $b, projectId: $p, datasetId: $d}')")"
CONNECTED=false
if RES="$(finops finish "$BODY")"; then
  ok "Sent to FinOps: billing account $BA, project $PROJECT, dataset $DATASET"
  case "$(jq -r '.data.status' <<<"$RES")" in
    healthy|connected) CONNECTED=true; ok "Your FinOps GCP card is connected." ;;
    *) warn "FinOps checked the connection: $(jq -r '[.data.checks[]? | select(.ok | not) | .message] | first // "see the GCP card"' <<<"$RES")" ;;
  esac
else
  warn "$(error_of "${RES:-}")"
  cat <<EOF

  FinOps did not take the details automatically. On the FinOps GCP card, open
  "Set up by hand instead" and enter:

    Billing account ID   $BA
    Project ID           $PROJECT
    Dataset ID           $DATASET
EOF
fi

if [ "$EXPORT_PENDING" = true ]; then
  cat <<EOF

  One last click (Google has no API for this setting):
    1. Open https://console.cloud.google.com/billing/$BA/export?project=$PROJECT
    2. Under "Detailed usage cost" click "Edit settings"
    3. Project: $PROJECT    Dataset: $DATASET    then Save

  The FinOps card shows "waiting for data" until Google writes the first rows (usually a few hours).
EOF
elif [ "$CONNECTED" = true ]; then
  printf '\n  Done. Go back to FinOps: your GCP card has connected.\n'
else
  printf '\n  Go back to FinOps: the GCP card shows what to fix.\n'
fi
