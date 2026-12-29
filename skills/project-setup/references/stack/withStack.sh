#!/usr/bin/env bash
# Runs a command inside its own stack of backing services (a database, a cache), so agent runs that build and
# test at the same time never share a port or a database (project-setup, A stack per agent run). It starts the
# compose file's services (compose.agent.yml by default) under a project name of their own, on free ports on
# 127.0.0.1; exports the variables each service's `agent.env` label names, where {5432} becomes the host port
# mapped to the service's port 5432; picks a free port for the app (APP_PORT, PORT, BASE_URL); runs the
# command; and always removes the stack, its volumes included, when the command ends, whatever its exit code.
# --env-file loads other variables the app needs into the command's environment, before the stack's (which win).
# Only test-mode values belong there: the agent the command starts can read its own environment.
# Usage: withStack.sh <name> [--file <compose file>] [--env-file <file>] -- <command...>
# Exit: the command's exit code; 2 for a usage error; 3 when the stack cannot start (the command did not run).
set -uo pipefail

usage="Usage: withStack.sh <name> [--file <compose file>] [--env-file <file>] -- <command...>"
[ $# -gt 0 ] || { echo "$usage" >&2; exit 2; }
name="$1"
shift
file=compose.agent.yml
env_file=""
while [ $# -gt 0 ]; do
  case "$1" in
    --file) [ $# -ge 2 ] || { echo "$usage" >&2; exit 2; }; file="$2"; shift 2 ;;
    --env-file) [ $# -ge 2 ] || { echo "$usage" >&2; exit 2; }; env_file="$2"; shift 2 ;;
    --) shift; break ;;
    *) echo "$usage" >&2; exit 2 ;;
  esac
done
[ $# -gt 0 ] || { echo "$usage" >&2; exit 2; }
[ -f "$file" ] || { echo "No compose file: $file" >&2; exit 3; }
command -v jq >/dev/null 2>&1 || { echo "jq is needed to read the compose file's agent.env labels." >&2; exit 3; }
{ command -v docker >/dev/null 2>&1 && docker info >/dev/null 2>&1; } || { echo "Docker is not running here, so the stack cannot start." >&2; exit 3; }

project="agent-$(printf '%s' "$name" | tr '[:upper:]' '[:lower:]' | tr -c 'a-z0-9_-' '-' | sed -e 's/^-*//' -e 's/-*$//' | cut -c1-50)"
compose() { docker compose -p "$project" -f "$file" "$@"; }
cleanup() { compose down -v --remove-orphans >/dev/null 2>&1; }
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

if ! compose up -d --wait >&2; then
  echo "The stack $project did not start; see the compose output above." >&2
  exit 3
fi

if [ -n "$env_file" ]; then
  [ -f "$env_file" ] || { echo "No env file: $env_file" >&2; exit 3; }
  set -a
  # shellcheck disable=SC1090
  . "$env_file"
  set +a
fi

labels="$(compose config --format json | jq -r '.services | to_entries[] | select(.value.labels["agent.env"] != null) | [.key, .value.labels["agent.env"]] | @tsv')" ||
  { echo "Could not read the compose file's agent.env labels." >&2; exit 3; }
while IFS=$'\t' read -r service assignments; do
  [ -n "$service" ] || continue
  for assignment in $assignments; do
    key="${assignment%%=*}"
    value="${assignment#*=}"
    while [[ $value =~ \{([0-9]+)\} ]]; do
      container_port="${BASH_REMATCH[1]}"
      host_port="$(compose port "$service" "$container_port" 2>/dev/null | tail -1)"
      host_port="${host_port##*:}"
      [ -n "$host_port" ] || { echo "No host port for $service:$container_port." >&2; exit 3; }
      value="${value//\{$container_port\}/$host_port}"
    done
    export "$key=$value"
    echo "$key from $service" >&2
  done
done <<< "$labels"

# A free port for the app: nothing answers on it.
port_free() { ! (exec 3<>"/dev/tcp/127.0.0.1/$1") 2>/dev/null; }
app_port=""
for _ in $(seq 1 50); do
  candidate=$((3100 + RANDOM % 800))
  if port_free "$candidate"; then app_port="$candidate"; break; fi
done
[ -n "$app_port" ] || { echo "No free port for the app." >&2; exit 3; }
export APP_PORT="$app_port" PORT="$app_port" BASE_URL="http://127.0.0.1:$app_port"
echo "Stack $project is up; the app port is $APP_PORT." >&2

"$@"
exit $?
