#!/usr/bin/env bash
# Tests for withStack.sh: with a fake docker that records its calls, then, when a Docker daemon is running
# (GitHub's Ubuntu runners have one), with a real stack of one small service.
# Usage: bash skills/project-setup/references/stack/withStack.test.sh
set -u
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
script="$here/withStack.sh"
fixture="$(mktemp -d)"
trap 'rm -rf "$fixture"' EXIT

total=0
failed=0
# expect <label> <condition...>
expect() {
  local label="$1"
  shift
  total=$((total + 1))
  "$@" || { failed=$((failed + 1)); echo "FAIL $label"; }
}

# A fake docker: `info` answers unless FAKE_DOCKER_DOWN is set, `compose ... up` exits FAKE_UP_EXIT, `config`
# prints two services with agent.env labels and one without, `port` maps 5432 and 6379, and every call is logged.
bin="$fixture/bin"
mkdir -p "$bin"
cat > "$bin/docker" <<'EOF'
#!/usr/bin/env bash
echo "docker $*" >> "$FAKE_LOG"
case "$1" in
  info) [ -z "${FAKE_DOCKER_DOWN:-}" ] ;;
  compose)
    case " $* " in
      *" up "*) exit "${FAKE_UP_EXIT:-0}" ;;
      *" config "*) printf '%s\n' '{"services":{"postgres":{"labels":{"agent.env":"DATABASE_URL=postgres://agent:agent@127.0.0.1:{5432}/agent"}},"redis":{"labels":{"agent.env":"REDIS_URL=redis://127.0.0.1:{6379} REDIS_PORT={6379}"}},"mail":{}}}' ;;
      *" port postgres 5432 "*) echo "127.0.0.1:55432" ;;
      *" port redis 6379 "*) echo "127.0.0.1:56379" ;;
      *" down "*) ;;
    esac ;;
esac
EOF
chmod +x "$bin/docker"
proj="$fixture/proj"
mkdir -p "$proj"
printf 'services: {}\n' > "$proj/compose.agent.yml"
printf 'AUTH_SECRET=test-only\nDATABASE_URL=postgres://wrong/db\n' > "$proj/.env.agent.local"
export FAKE_LOG="$fixture/docker.log"
run() { (cd "$proj" && PATH="$bin:$PATH" bash "$script" "$@" 2> "$fixture/err.log"); }
show_env='echo "$DATABASE_URL|$REDIS_URL|$REDIS_PORT|$APP_PORT|$PORT|$BASE_URL|${AUTH_SECRET:-}"'

# The command gets the stack's variables and an app port; the stack is removed afterwards.
: > "$FAKE_LOG"
out="$(run card-12 -- bash -c "$show_env")"
code=$?
IFS='|' read -r db redis redis_port app port base secret <<< "$out"
expect 'runs the command' [ $code -eq 0 ]
expect 'DATABASE_URL from the label, with the host port' [ "$db" = postgres://agent:agent@127.0.0.1:55432/agent ]
expect 'REDIS_URL from the label' [ "$redis" = redis://127.0.0.1:56379 ]
expect 'a second variable from the same label' [ "$redis_port" = 56379 ]
expect 'an app port is picked' [ -n "$app" ]
expect 'PORT matches APP_PORT' [ "$port" = "$app" ]
expect 'BASE_URL uses the app port' [ "$base" = "http://127.0.0.1:$app" ]
expect 'no env file, no extra variables' [ -z "$secret" ]
expect 'the project name comes from the run' grep -q 'compose -p agent-card-12 -f compose.agent.yml up -d --wait' "$FAKE_LOG"
expect 'the stack is removed with its volumes' grep -q 'compose -p agent-card-12 -f compose.agent.yml down -v --remove-orphans' "$FAKE_LOG"

# A failing command keeps its exit code, and the stack is still removed.
: > "$FAKE_LOG"
run card-12 -- bash -c 'exit 7'
code=$?
expect 'the command exit code comes back' [ $code -eq 7 ]
expect 'removed after a failure' grep -q ' down -v ' "$FAKE_LOG"

# --env-file adds variables, and the stack's win over the file's.
out="$(run card-12 --env-file .env.agent.local -- bash -c "$show_env")"
IFS='|' read -r db _ _ _ _ _ secret <<< "$out"
expect 'the env file adds a variable' [ "$secret" = test-only ]
expect "the stack's DATABASE_URL wins" [ "$db" = postgres://agent:agent@127.0.0.1:55432/agent ]

# A name with spaces, capitals, and slashes becomes a valid project name.
: > "$FAKE_LOG"
run 'Card PROJ-12/fix login' -- true
expect 'the project name is sanitized' grep -q 'compose -p agent-card-proj-12-fix-login ' "$FAKE_LOG"

# The command does not run when the stack cannot start, and the exit is 3.
: > "$FAKE_LOG"
FAKE_UP_EXIT=1 run card-12 -- touch "$fixture/ran"
code=$?
expect 'a stack that fails to start exits 3' [ $code -eq 3 ]
expect 'the command did not run' [ ! -e "$fixture/ran" ]
expect 'a half-started stack is removed' grep -q ' down -v ' "$FAKE_LOG"
FAKE_DOCKER_DOWN=1 run card-12 -- touch "$fixture/ran"
expect 'no Docker exits 3' [ $? -eq 3 ]
expect 'no Docker, no command' [ ! -e "$fixture/ran" ]
run card-12 --file missing.yml -- true
expect 'a missing compose file exits 3' [ $? -eq 3 ]
run card-12 --
expect 'no command is a usage error' [ $? -eq 2 ]

# A real stack, when a Docker daemon is running: a Redis that answers PING on its exported port, then is gone.
if docker info >/dev/null 2>&1; then
  real="$fixture/real"
  mkdir -p "$real"
  cat > "$real/compose.agent.yml" <<'EOF'
services:
  redis:
    image: redis:7-alpine
    ports: ["127.0.0.1::6379"]
    healthcheck:
      test: ["CMD", "redis-cli", "ping"]
      interval: 1s
      timeout: 3s
      retries: 30
    labels:
      agent.env: REDIS_PORT={6379}
EOF
  ping='exec 3<>/dev/tcp/127.0.0.1/$REDIS_PORT; printf "PING\r\n" >&3; head -c 5 <&3'
  out="$(cd "$real" && bash "$script" real-check -- bash -c "$ping" 2>/dev/null)"
  expect 'a real Redis answers on the exported port' [ "$out" = "+PONG" ]
  expect 'the real stack is gone afterwards' [ -z "$(docker ps -aq --filter label=com.docker.compose.project=agent-real-check)" ]
else
  echo "withStack: no Docker daemon here, so the real-stack cases were skipped."
fi

printf '%d/%d withStack cases passed\n' "$((total - failed))" "$total"
[ $failed -eq 0 ]
