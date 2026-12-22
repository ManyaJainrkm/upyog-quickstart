#!/usr/bin/env bash
# Runs the UPYOG grievance module on a local k3d cluster.
set -euo pipefail
cd "$(dirname "$0")"

CLUSTER=${CLUSTER:-upyog}
PORT=${PORT:-8080}
K3S_IMAGE=rancher/k3s:v1.31.4-k3s1
export KUBECONFIG="$PWD/.kubeconfig" # leave the user's own kubeconfig alone

usage() {
  cat <<TXT
Usage: ./quickstart.sh <command>
  up      Create the cluster and start UPYOG (first run downloads about 2 GB)
  test    File a grievance and take it all the way to closed
  status  Show every pod
  login   Show the demo users
  down    Delete the cluster and all its data
Settings: PORT (default 8080), CLUSTER (default upyog)
TXT
}

need() { for tool in "$@"; do command -v "$tool" >/dev/null || { echo "Please install $tool first."; exit 1; }; done; }

check_memory() {
  local have
  have=$(docker info --format '{{.MemTotal}}')
  if ((have < 9000000000)); then
    echo "Docker has $((have / 1024 / 1024)) MB of memory. UPYOG needs about 9 GB, or its services get killed and restart forever."
    echo "Give Docker more memory, use GitHub Codespaces, or set SKIP_MEMORY_CHECK=1 to try anyway."
    [[ ${SKIP_MEMORY_CHECK:-} == 1 ]] || exit 1
  fi
}

crashing() { # pods with a container that keeps dying
  kubectl get pods -A -o json | jq -r '.items[]
    | select(any((.status.containerStatuses // []) + (.status.initContainerStatuses // []) | .[]; .restartCount >= 3 and .ready == false))
    | "\(.metadata.namespace) \(.metadata.name)"'
}

diagnose() {
  echo "Startup failed. Pods:"
  kubectl get pods -A
  crashing | while read -r namespace pod; do
    echo "--- last lines of $pod"
    kubectl logs -n "$namespace" "$pod" --all-containers --tail=40 || true
  done
  kubectl logs -n egov job/bootstrap --tail=20 2>/dev/null || true
}

install() {
  # Helm waits silently, so report progress and stop early when a service cannot start.
  helm upgrade --install upyog chart --namespace egov --create-namespace --wait --timeout 25m >/dev/null &
  local helm_pid=$!
  while kill -0 "$helm_pid" 2>/dev/null; do
    sleep 15
    echo "$(date +%T) $(kubectl get deploy -n egov -o json | jq -r '"\([.items[] | select(.status.readyReplicas == 1)] | length) of \(.items | length) services ready; waiting for: \([.items[] | select(.status.readyReplicas != 1) | .metadata.name] | join(" "))"')"
    if [[ -n $(crashing) ]]; then
      kill "$helm_pid" 2>/dev/null || true
      return 1
    fi
  done
  wait "$helm_pid"
}

up() {
  need docker k3d kubectl helm jq
  check_memory
  if ! k3d cluster get "$CLUSTER" >/dev/null 2>&1; then
    # Reachable from this machine only: the demo has weak logins on purpose.
    k3d cluster create "$CLUSTER" --image "$K3S_IMAGE" --port "127.0.0.1:$PORT:80@loadbalancer" \
      --kubeconfig-update-default=false --wait
  fi
  k3d kubeconfig get "$CLUSTER" >"$KUBECONFIG" && chmod 600 "$KUBECONFIG"
  echo "Starting UPYOG. This takes 5 to 15 minutes the first time."
  install || { diagnose; exit 1; }
  echo "Ready: http://localhost:$PORT"
  login
}

login() {
  echo "Staff: GRO (assigns) and LME (resolves), city A, password $(kubectl get secret demo-users -n egov -o jsonpath='{.data.password}' | base64 -d)"
  echo "Citizens: any 10-digit mobile number, one-time password 123456"
}

case ${1:-} in
  up) up ;;
  test) need curl jq; BASE_URL="http://localhost:$PORT" DEMO_PASSWORD=$(kubectl get secret demo-users -n egov -o jsonpath='{.data.password}' | base64 -d) ./scripts/grievance-test.sh ;;
  status) kubectl get pods -A ;;
  login) login ;;
  down) k3d cluster delete "$CLUSTER"; rm -f "$KUBECONFIG" ;;
  *) usage; [[ -z ${1:-} ]] || exit 1 ;;
esac
