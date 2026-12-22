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

diagnose() {
  echo "Startup failed. Pods that are not ready:"
  kubectl get pods -A | grep -vE 'Completed|([0-9]+)/\1 ' || true
  kubectl get events -n egov --field-selector type=Warning --sort-by=.lastTimestamp | tail -15
}

up() {
  need docker k3d kubectl helm
  check_memory
  if ! k3d cluster get "$CLUSTER" >/dev/null 2>&1; then
    k3d cluster create "$CLUSTER" --image "$K3S_IMAGE" --port "$PORT:80@loadbalancer" \
      --kubeconfig-update-default=false --wait
  fi
  k3d kubeconfig get "$CLUSTER" >"$KUBECONFIG" && chmod 600 "$KUBECONFIG"
  echo "Starting UPYOG. This takes 5 to 15 minutes the first time."
  helm upgrade --install upyog chart --namespace egov --create-namespace --wait --timeout 25m || { diagnose; exit 1; }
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
