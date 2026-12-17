#!/usr/bin/env bash
# make up / make down / make status: start or stop (never delete) vault-1..3.
#
#   vms.sh up      refuse while golden_ticket or red_pass VMs run, start the
#                  stopped nodes, wait until each guest answers, check its
#                  clock, then converge (unseals, renews the platform token)
#                  and validate. Safe to rerun.
#   vms.sh down    stop the running nodes; Raft and Vault data stay.
#   vms.sh status  VM state and Vault seal/HA state per node (no token).
set -euo pipefail
SCRIPT_DIR="$(CDPATH='' cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=common.sh
source "${SCRIPT_DIR}/common.sh"
require_cmd multipass
require_cmd jq
require_cmd timeout
require_cmd vault

MAX_DRIFT=5

vm_state() {
  multipass list --format json | jq -r --arg n "$1" '(.list[] | select(.name == $n) | .state) // "Missing"'
}

# multipass exec can hang right after a start; never wait on it unbounded.
guest() {
  local node="$1"
  shift
  timeout 20 multipass exec "${node}" -- "$@"
}

wait_ready() {
  local node="$1" _
  for _ in $(seq 1 45); do
    if guest "${node}" systemctl is-active --quiet vault 2>/dev/null; then
      info "${node} answers and its Vault service is active."
      return
    fi
    sleep 2
  done
  die "${node} did not answer within 90 s (multipass exec ${node} -- systemctl status vault)."
}

check_clock() {
  local node="$1" drift
  drift=$(($(guest "${node}" date -u +%s) - $(date -u +%s)))
  if ((drift > MAX_DRIFT || drift < -MAX_DRIFT)); then
    info "${node} clock is ${drift} s off; stepping chrony."
    guest "${node}" sudo chronyc -a makestep >/dev/null || true
    sleep 2
    drift=$(($(guest "${node}" date -u +%s) - $(date -u +%s)))
    ((drift <= MAX_DRIFT && drift >= -MAX_DRIFT)) ||
      die "${node} clock is still ${drift} s off (Vault TTLs and TLS break). Fix chrony in the guest first."
  fi
  info "${node} clock within ${MAX_DRIFT} s of this Mac (${drift} s)."
}

up() {
  local others node to_start=()
  others="$(multipass list --format json | jq -r '.list[] | select(.state == "Running") | .name' | grep -E '^(gt|red)-' || true)"
  [[ -z "${others}" ]] ||
    die "Other Multipass labs are running ($(tr '\n' ' ' <<<"${others}")). Run make down in golden_ticket or red_pass first."
  require_managed_nodes
  for node in "${NODES[@]}"; do
    [[ "$(vm_state "${node}")" == "Running" ]] || to_start+=("${node}")
  done
  if ((${#to_start[@]})); then
    info "Starting ${to_start[*]}"
    multipass start "${to_start[@]}"
  else
    info "All three VMs already run."
  fi
  for node in "${NODES[@]}"; do
    wait_ready "${node}"
    check_clock "${node}"
  done
  # The documented restart path: unseals from .secrets/vault-init.json and
  # re-issues the platform token when Vault refuses it (24 h period).
  make -C "${ROOT_DIR}" ansible-converge
  "${SCRIPT_DIR}/validate.sh"
  info "multi_pass is up: https://$(node_ip vault-1):8200/ui (make trust once for the browser)."
}

down() {
  local node running=()
  for node in "${NODES[@]}"; do
    [[ "$(vm_state "${node}")" == "Running" ]] && running+=("${node}")
  done
  if ((${#running[@]})); then
    info "Stopping ${running[*]}"
    multipass stop "${running[@]}"
  fi
  # multipass stop can return while a VM still reports another state.
  for node in "${NODES[@]}"; do
    for _ in $(seq 1 30); do
      [[ "$(vm_state "${node}")" =~ ^(Stopped|Missing)$ ]] && continue 2
      sleep 2
    done
    die "${node} is $(vm_state "${node}"), not Stopped, after 60 s."
  done
  info "multi_pass VMs stopped (nothing deleted). Start again with: make up"
}

status() {
  local node state json
  for node in "${NODES[@]}"; do
    state="$(vm_state "${node}")"
    if [[ "${state}" != "Running" ]]; then
      printf '%-8s %s\n' "${node}" "${state}"
      continue
    fi
    json="$(VAULT_CLIENT_TIMEOUT=5s vault_cli "${node}" status -format=json 2>/dev/null || true)"
    if [[ -z "${json}" ]]; then
      printf '%-8s Running, Vault not answering\n' "${node}"
    else
      jq -r --arg n "${node}" '
        (if .sealed then "sealed" elif .is_self == true then "active"
         elif .performance_standby then "performance standby" else "standby" end) as $mode
        | "\($n|.+"        "|.[0:8]) Running, \($mode), initialized=\(.initialized) version=\(.version)"' <<<"${json}"
    fi
  done
}

case "${1:-}" in
up) up ;;
down) down ;;
status) status ;;
*) die "Usage: vms.sh up|down|status" ;;
esac
