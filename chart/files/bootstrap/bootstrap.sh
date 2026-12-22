#!/bin/sh
# Creates the demo staff, the grievance workflow and the UI labels. Safe to run again.
set -eu

USER=http://egov-user:8080/user
WORKFLOW=http://egov-workflow-v2:8080/egov-workflow-v2/egov-wf/businessservice
LABELS=http://egov-localization:8080/localization/messages/v1

post() { # url, JSON on stdin -> response on stdout
  code=$(jq -c --arg state "$STATE" '. + (
      {apiId: "Rainmaker", ver: "1.0", ts: 0, msgId: "bootstrap|en_IN", userInfo: {
        id: 1, uuid: "bootstrap", userName: "bootstrap", name: "bootstrap", type: "SYSTEM", tenantId: $state,
        roles: [{name: "Superuser", code: "SUPERUSER", tenantId: $state}]}}
      | {RequestInfo: ., requestInfo: .})' |
    curl -sS -o /tmp/response -w '%{http_code}' -H 'Content-Type: application/json' -d @- "$1")
  if [ "$code" -ge 300 ]; then
    echo "$1 returned $code: $(head -c 1500 /tmp/response)" >&2
    exit 1
  fi
  cat /tmp/response
}

create_user() { # username mobile role
  found=$(jq -n --arg t "$CITY" --arg u "$1" '{tenantId: $t, userName: $u, userType: "EMPLOYEE"}' | post "$USER/_search")
  if [ "$(echo "$found" | jq '.user | length')" -gt 0 ]; then echo "user $1 exists"; return; fi
  # The staff menu is looked up at state level, so EMPLOYEE is granted there as well.
  jq -n --arg t "$CITY" --arg s "$STATE" --arg u "$1" --arg m "$2" --arg r "$3" --arg p "$DEMO_PASSWORD" '{user: {
    userName: $u, name: $u, mobileNumber: $m, type: "EMPLOYEE", active: true, password: $p, tenantId: $t,
    roles: [["EMPLOYEE", $s], ["EMPLOYEE", $t], [$r, $t] | {name: .[0], code: .[0], tenantId: .[1]}]}}' | post "$USER/users/_createnovalidate" >/dev/null
  echo "user $1 created"
}

workflow_exists() { # attempt
  # UPYOG caches an empty answer until the next create, so each attempt asks a slightly different question.
  found=$(echo '{}' | post "$WORKFLOW/_search?tenantId=$STATE&businessServices=PGR,attempt-$1")
  [ "$(echo "$found" | jq '.BusinessServices | length')" -gt 0 ]
}

create_workflow() {
  if workflow_exists 0; then echo "workflow exists"; return; fi
  jq '{BusinessServices: [.]}' /bootstrap/pgr-workflow.json | post "$WORKFLOW/_create" >/dev/null
  # The service answers before the persister has written the row, so wait for the row.
  for attempt in $(seq 1 45); do
    if workflow_exists "$attempt"; then echo "workflow created"; return; fi
    sleep 2
  done
  echo "the workflow was accepted but never reached the database" >&2
  exit 1
}

load_labels() {
  curl -fsSL --retry 5 -o /tmp/seed.json "$LABELS_URL"
  # labels.json fills in what that file, which is older than this UI, does not have.
  jq -c --arg t "$STATE" --slurpfile extra /bootstrap/labels.json '
    [.item[] | select(.name | startswith("Upsert")) | .request.body.raw | fromjson | .messages[]]
    + [$extra[0] | to_entries[] | {code: .key, message: .value, module: "rainmaker-common", locale: "en_IN"}]
    | unique_by([.module, .locale, .code]) | range(0; length; 400) as $i | {tenantId: $t, messages: .[$i:$i + 400]}' /tmp/seed.json >/tmp/batches
  while read -r batch; do echo "$batch" | post "$LABELS/_upsert" >/dev/null; done </tmp/batches
  echo "UI labels loaded"
}

create_user GRO 9999900001 GRO
create_user LME 9999900002 PGR_LME
create_workflow
load_labels
