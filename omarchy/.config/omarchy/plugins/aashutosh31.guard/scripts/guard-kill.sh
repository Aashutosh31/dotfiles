#!/usr/bin/env bash
# Guarded, two-stage stop for processes accepted by agent-identity.sh.
#
#   guard-kill.sh <pid> <agent> <start-time> <identity-digest> [--escalate]
#
# The default sends SIGTERM and waits at most five seconds. It never escalates
# on its own. --escalate is a separate explicit SIGKILL request.

set -uo pipefail
export LC_ALL=C
SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
source "$SCRIPT_DIR/agent-identity.sh"

reply() {
  jq -cn --arg state "$1" --arg error "${2:-}" \
    --arg agent "${agent:-}" --arg pid "${pid:-0}" \
    '{ok:($state != "refused"),state:$state,pid:($pid|try tonumber catch 0),agent:$agent,error:($error|select(length>0))}'
}

refuse() {
  reply refused "$1"
  exit 1
}

if (($# < 4 || $# > 5)); then
  printf '{"ok":false,"state":"refused","error":"usage: guard-kill.sh <pid> <agent> <start-time> <identity-digest> [--escalate]}\n'
  exit 2
fi

pid=$1
agent=$2
expected_start=$3
expected_identity=$4
mode=${5:-term}

[[ $pid =~ ^[0-9]{1,7}$ ]] || refuse "PID must be a bounded decimal integer"
pid=$((10#$pid))
((pid > 1)) || refuse "refusing to target PID 1 or the system idle task"
[[ $pid != "$$" ]] || refuse "refusing to target the guard helper"
[[ $agent =~ ^(claude|codex|opencode|gemini|ollama)$ ]] || refuse "unrecognized agent id"
[[ $expected_start =~ ^[0-9]+$ ]] || refuse "invalid process start-time"
[[ $expected_identity =~ ^[0-9a-f]{64}$ ]] || refuse "invalid identity token"
[[ $mode == term || $mode == --escalate ]] || refuse "invalid stop mode"

validate_target() {
  local owner current
  [[ -d /proc/$pid ]] || return 1
  owner=$(stat -c %u "/proc/$pid" 2>/dev/null) || return 1
  [[ $owner == "$EUID" ]] || return 1
  current=$(guard_agent_identity "$pid") || return 1
  local current_agent current_start current_identity
  IFS=$'\t' read -r current_agent current_start current_identity <<<"$current"
  [[ $current_agent == "$agent" &&
    $current_start == "$expected_start" &&
    $current_identity == "$expected_identity" ]]
}

# Check once before the wait/decision and again immediately before signaling.
validate_target || refuse "target no longer matches the displayed agent identity"

if [[ $mode == term ]]; then
  validate_target || refuse "target identity changed before SIGTERM"
  kill -TERM "$pid" 2>/dev/null || refuse "could not send SIGTERM"

  deadline=$((SECONDS + 5))
  while ((SECONDS < deadline)); do
    if [[ ! -d /proc/$pid ]]; then
      reply terminated
      exit 0
    fi
    validate_target || {
      # A changed identity must never be reported as the selected process.
      reply terminated
      exit 0
    }
    sleep 0.2
  done

  if validate_target; then
    reply needs-escalation "SIGTERM sent; process is still running"
  else
    reply terminated
  fi
  exit 0
fi

# SIGKILL is only reached through a separate UI confirmation and explicit
# --escalate invocation; identity, owner, PID start-time and digest are checked
# again right before the signal.
validate_target || refuse "target identity changed before SIGKILL"
kill -KILL "$pid" 2>/dev/null || refuse "could not send SIGKILL"

deadline=$((SECONDS + 2))
while ((SECONDS < deadline)); do
  [[ -d /proc/$pid ]] || { reply killed; exit 0; }
  validate_target || { reply killed; exit 0; }
  sleep 0.1
done
reply kill-unconfirmed "SIGKILL sent but the process has not exited yet"
