#!/bin/sh
# Creates the demo staff and the grievance workflow. Safe to run again.
set -eu

request_info='{"apiId":"Rainmaker","ver":"1.0","ts":0,"action":"","did":"1","key":"","msgId":"bootstrap|en_IN","userInfo":{"id":1,"uuid":"bootstrap","userName":"bootstrap","name":"bootstrap","type":"SYSTEM","tenantId":"'"$STATE"'","roles":[{"name":"Superuser","code":"SUPERUSER","tenantId":"'"$STATE"'"}]}}'

post() { # url json -> body on stdout, fails on an HTTP error
  code=$(curl -sS -o /tmp/response -w '%{http_code}' -H 'Content-Type: application/json' -d "$2" "$1")
  cat /tmp/response
  [ "$code" -lt 300 ]
}

role() { printf '{"name":"%s","code":"%s","tenantId":"%s"}' "$1" "$1" "$2"; }

create_user() { # username mobile roles
  found=$(post http://egov-user:8080/user/_search \
    '{"RequestInfo":'"$request_info"',"tenantId":"'"$CITY"'","userName":"'"$1"'","userType":"EMPLOYEE"}') || { echo "$found"; exit 1; }
  case $found in *'"uuid"'*) echo "user $1 exists"; return ;; esac
  out=$(post http://egov-user:8080/user/users/_createnovalidate \
    '{"requestInfo":'"$request_info"',"user":{"userName":"'"$1"'","name":"'"$1"'","mobileNumber":"'"$2"'","type":"EMPLOYEE","active":true,"password":"'"$DEMO_PASSWORD"'","tenantId":"'"$CITY"'","roles":['"$3"']}}') \
    || { echo "could not create $1: $out"; exit 1; }
  echo "user $1 created"
}

create_user GRO 9999900001 "$(role EMPLOYEE "$CITY"),$(role GRO "$CITY")"
create_user LME 9999900002 "$(role EMPLOYEE "$CITY"),$(role PGR_LME "$CITY")"

wf=http://egov-workflow-v2:8080/egov-workflow-v2/egov-wf/businessservice
search() { post "$wf/_search?tenantId=$STATE&businessServices=PGR" '{"RequestInfo":'"$request_info"'}'; }
found=$(search) || { echo "$found"; exit 1; }
case $found in *'"PGR"'*) echo "workflow exists"; exit 0 ;; esac

out=$(post "$wf/_create" '{"RequestInfo":'"$request_info"',"BusinessServices":['"$(cat /bootstrap/pgr-workflow.json)"']}') \
  || { echo "could not create the workflow: $out"; exit 1; }

# The service answers before the persister has written the row, so wait for the row.
for _ in $(seq 1 30); do
  case $(search) in *'"PGR"'*) echo "workflow created"; exit 0 ;; esac
  sleep 2
done
echo "the workflow was accepted but never reached the database"
exit 1
