#!/usr/bin/env bash
# KubeAce FinOps - connect a Google Cloud billing account (read-only).
#
# Runs in Google Cloud Shell, already signed in as you. Click "Connect" on the
# GCP card in FinOps: Cloud Shell opens this folder with a step-by-step guide
# (tutorial.md), and its "Run in Cloud Shell" button runs:
#
#   bash connect.sh
#
# Nothing to copy or paste: the script prints a link; click it, and choose your
# GCP card in FinOps (where you're signed in). Or run `bash connect.sh <code>`
# with the code shown on the FinOps GCP card.
#
# What it does:
#   1. links this run to your FinOps GCP card (a link to click) and gets your
#      workspace's service account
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
# ask <question>: prints the answer. Fails when nothing can be read (no terminal): callers then stop,
# so a missing answer is never taken as "yes".
ask()  { local a; printf '%s' "$1" >&2; if ! read -r a 2>/dev/null </dev/tty; then printf '\n' >&2; return 1; fi; printf '%s' "$a"; }
no_answer() { die "Couldn't read your answer (run this in Cloud Shell's terminal). Nothing was changed."; }

for tool in gcloud bq jq curl; do
  command -v "$tool" >/dev/null || die "$tool not found - run this in Google Cloud Shell (https://shell.cloud.google.com)."
done

# --- FinOps: which setup is this? ----------------------------------------------
# 1. A code, if you gave one (bash connect.sh <code>).
# 2. Your Google sign-in, where gcloud can prove it (an ID token signed by Google;
#    works where you ran `gcloud auth login`, not in Cloud Shell).
# 3. Otherwise (Cloud Shell): a link. Click it; it opens FinOps in your browser,
#    where you're signed in, and you choose your GCP card. This script waits.
CODE="$(tr -d '[:space:]' <<<"${1:-${FINOPS_CODE:-}}" | tr '[:lower:]' '[:upper:]')"
LINK=''
ID_TOKEN=''

finops() { # finops <path> <json> -> prints the body; returns 0 (200), 3 (202 waiting), 1 (refused), 2 (no answer)
  local auth=() out status
  if [ -z "$CODE" ] && [ -z "$LINK" ] && [ -n "$ID_TOKEN" ]; then auth=(-H "Authorization: Bearer $ID_TOKEN"); fi
  out="$(curl -sS --max-time 60 -X POST -H 'Content-Type: application/json' "${auth[@]}" \
          --data "$2" -w '\n%{http_code}' "$FINOPS_URL/api/connect/gcp/$1")" || return 2
  status="${out##*$'\n'}"
  printf '%s' "${out%$'\n'*}"
  case "$status" in 200) return 0 ;; 202) return 3 ;; *) return 1 ;; esac
}
# Adds whichever of the code or the link this run uses to a JSON object.
with_ref() { jq -cn --arg code "$CODE" --arg link "$LINK" "$1 + (if \$code != \"\" then {code: \$code} elif \$link != \"\" then {link: \$link} else {} end)"; }
error_of() { jq -r '.error // "FinOps did not answer as expected."' 2>/dev/null <<<"$1" || echo "FinOps did not answer as expected."; }
ask_code() {
  local raw
  raw="$(ask 'Paste the code shown on the FinOps GCP card (or press Enter to stop): ')" || no_answer
  CODE="$(tr -d '[:space:]' <<<"$raw" | tr '[:lower:]' '[:upper:]')"
  LINK=''
  [ -n "$CODE" ] || die "Stopped. In FinOps, click Connect on GCP (or Open in Cloud Shell on the GCP card), then run this again."
}

say "Finding your FinOps setup"
FOUND=false
if [ -z "$CODE" ]; then
  ID_TOKEN="$(gcloud auth print-identity-token 2>/dev/null || true)"
  if [ -n "$ID_TOKEN" ] && RES="$(finops start '{}')"; then FOUND=true; fi
  ID_TOKEN=''
fi

if [ "$FOUND" = false ] && [ -z "$CODE" ]; then
  # The link: FinOps signs it (nothing is stored until you click it).
  LRES="$(finops link '{}')" || die "Could not reach FinOps at $FINOPS_URL. Check your connection and run the script again."
  LINK="$(jq -r '.data.link' <<<"$LRES")"
  URL="$(jq -r '.data.url' <<<"$LRES")"
  MATCH="$(jq -r '.data.matchCode // empty' <<<"$LRES")"
  printf '\n  \033[1mClick this link to connect this setup to FinOps\033[0m (it opens FinOps in your browser;\n  click \"Connect this setup to FinOps\" there):\n\n    %s\n\n' "$URL"
  # The same code shows on the FinOps page: it proves the page you link is this setup's.
  [ -z "$MATCH" ] || printf '  FinOps will show this code. Only click \"Connect this setup to FinOps\" if it matches:  \033[1m%s\033[0m\n\n' "$MATCH"
  printf "  Waiting… Can't click the link? Paste the setup code from your FinOps GCP card\n  (XXXX-XXXX-XXXX, not the code above) and press Enter.\n" >&2
  for _ in $(seq 1 200); do  # up to 10 minutes, every 3 seconds
    RC=0; RES="$(finops start "$(with_ref '{}')")" || RC=$?
    if [ "$RC" = 0 ]; then FOUND=true; break; fi
    if [ "$RC" = 2 ]; then die "Could not reach FinOps at $FINOPS_URL. Check your connection and run the script again."; fi
    if [ "$RC" = 1 ]; then warn "$(error_of "$RES")"; break; fi
    # Still waiting for the click. A code typed meanwhile wins.
    typed=''
    rc=0; read -r -t 3 typed 2>/dev/null </dev/tty || rc=$?
    if [ "$rc" -ne 0 ] && [ "$rc" -le 128 ]; then sleep 3; fi  # no terminal: still wait (128+ = timed out, already waited)
    if [ "$rc" -eq 0 ]; then
      typed="$(tr -d '[:space:]' <<<"$typed" | tr '[:lower:]' '[:upper:]')"
      if [[ "$typed" =~ ^[A-Z0-9]{4}-?[A-Z0-9]{4}-?[A-Z0-9]{4}$ ]]; then CODE="$typed"; LINK=''; break; fi
      [ -z "$typed" ] || warn "That isn't the setup code (XXXX-XXXX-XXXX, from your FinOps GCP card; not the code above). Still waiting for the link…"
    fi
  done
  if [ "$FOUND" = false ] && [ -z "$CODE" ]; then
    warn "The link wasn't used in time."
    ask_code
  fi
fi

while [ "$FOUND" = false ]; do
  if RES="$(finops start "$(with_ref '{}')")"; then FOUND=true; break; fi
  [ -n "${RES:-}" ] || die "Could not reach FinOps at $FINOPS_URL. Check your connection and run the script again."
  warn "$(error_of "$RES")"
  ask_code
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
  local n; n="$(ask '  Number [1]: ')" || no_answer; n="${n:-1}"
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
ANSWER="$(ask '  Continue? [Y/n] ')" || no_answer
case "$ANSWER" in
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
if [ -z "$CODE" ] && [ -z "$LINK" ]; then ID_TOKEN="$(gcloud auth print-identity-token 2>/dev/null || true)"; fi  # found by Google sign-in: a fresh token
BODY="$(with_ref "$(jq -cn --arg b "$BA" --arg p "$PROJECT" --arg d "$DATASET" '{billingAccountId: $b, projectId: $p, datasetId: $d}')")"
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
