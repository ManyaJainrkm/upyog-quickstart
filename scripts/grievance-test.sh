#!/usr/bin/env bash
# Takes one grievance from filed to closed through the public gateway, as three different users.
# This crosses every service: login, encryption, access control, master data, ids, workflow, Kafka and the database.
set -euo pipefail

BASE_URL=${BASE_URL:-http://localhost:8080}
: "${DEMO_PASSWORD:?set DEMO_PASSWORD, or run ./quickstart.sh test}"
MOBILE=${MOBILE:-98765$(printf '%05d' $((RANDOM % 100000)))}
STATE=pg CITY=pg.citya

say() { printf '%-38s %s\n' "$1" "$2"; }
fail() { echo "FAILED: $1"; echo "$2" | head -c 2000; echo; exit 1; }

post() { # path json
  local out code
  out=$(curl -sS --retry 4 --retry-delay 3 --max-time 60 -w '\n%{http_code}' \
    -H 'Content-Type: application/json' -d "$2" "$BASE_URL$1")
  code=${out##*$'\n'} out=${out%$'\n'*}
  [[ $code == 2* ]] || fail "$1 returned $code" "$out"
  echo "$out"
}

login() { # username password tenant type
  local out
  out=$(curl -sS --max-time 60 "$BASE_URL/user/oauth/token" -u egov-user-client: \
    --data-urlencode "username=$1" --data-urlencode "password=$2" -d "tenantId=$3&userType=$4&grant_type=password&scope=read")
  jq -e .access_token >/dev/null 2>&1 <<<"$out" || fail "login as $1" "$out"
  jq '{apiId: "Rainmaker", ver: "1.0", msgId: "test|en_IN", authToken: .access_token, userInfo: .UserRequest}' <<<"$out"
}

find_grievance() { # request-info
  post "/pgr-services/v2/request/_search?tenantId=$CITY&serviceRequestId=$id" "$(jq -n --argjson r "$1" '{RequestInfo: $r}')"
}

expect_status() { # request-info status
  # Writes go through Kafka, so the new status shows up a moment later.
  local out
  for _ in $(seq 1 30); do
    out=$(find_grievance "$1")
    [[ $(jq -r '.ServiceWrappers[0].service.applicationStatus // empty' <<<"$out") == "$2" ]] && { service=$(jq -c '.ServiceWrappers[0].service' <<<"$out"); return; }
    sleep 2
  done
  fail "grievance never reached $2" "$out"
}

move() { # request-info action expected-status
  post /pgr-services/v2/request/_update \
    "$(jq -n --argjson r "$1" --argjson s "$service" --arg a "$2" '{RequestInfo: $r, service: $s, workflow: {action: $a}}')" >/dev/null
  expect_status "$1" "$3"
  say "$2" "$3"
}

out=$(curl -sS -o /dev/null -w '%{http_code}' -H 'Content-Type: application/json' -d '{"RequestInfo":{}}' "$BASE_URL/pgr-services/v2/request/_create")
[[ $out == 40[0-3] ]] || fail "filing without logging in should be refused" "HTTP $out"
say "File without logging in" "refused ($out)"

post /user/citizen/_create "$(jq -n --arg m "$MOBILE" --arg t "$STATE" \
  '{RequestInfo: {apiId: "Rainmaker"}, User: {name: "Test Citizen", userName: $m, mobileNumber: $m, otpReference: "123456", tenantId: $t, permanentCity: "pg.citya"}}')" >/dev/null
citizen=$(login "$MOBILE" 123456 $STATE CITIZEN)
say "Citizen registers and logs in" "$MOBILE"
gro=$(login GRO "$DEMO_PASSWORD" $CITY EMPLOYEE)
lme=$(login LME "$DEMO_PASSWORD" $CITY EMPLOYEE)

created=$(post /pgr-services/v2/request/_create "$(jq -n --argjson r "$citizen" --arg t $CITY '{
  RequestInfo: $r,
  service: {
    tenantId: $t, serviceCode: "NoStreetlight", description: "Streetlight not working since Monday",
    source: "web", priority: "MEDIUM", active: true, citizen: $r.userInfo, accountId: $r.userInfo.uuid,
    address: {tenantId: $t, city: "City A", locality: {code: "JLC476", name: "Main Road Abadpura"}, geoLocation: {}}
  },
  workflow: {action: "APPLY"}
}')")
id=$(jq -r '.ServiceWrappers[0].service.serviceRequestId // empty' <<<"$created")
[[ -n $id ]] || fail "no grievance id returned" "$created"
expect_status "$citizen" PENDINGFORASSIGNMENT
say "Citizen files $id" PENDINGFORASSIGNMENT

move "$gro" ASSIGN PENDINGATLME
move "$lme" RESOLVE RESOLVED
service=$(jq -c '.rating = 5' <<<"$service")
move "$citizen" RATE CLOSEDAFTERRESOLUTION
echo "All steps passed."
