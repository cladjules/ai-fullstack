#!/usr/bin/env bash
# Tests for runDbChecks.sh with a fake psql that records its arguments and PGPASSWORD. Nothing connects
# to a database. Usage: bash skills/operations/maintenance/scripts/runDbChecks.test.sh
set -u
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
script="$here/runDbChecks.sh"

fixture="$(mktemp -d)"
trap 'rm -rf "$fixture"' EXIT
project="$fixture/project"
mkdir -p "$fixture/bin" "$project"
cat > "$fixture/bin/psql" <<'EOF'
#!/usr/bin/env bash
printf 'ARGS %s\n' "$*"
printf 'PGPASSWORD %s\n' "${PGPASSWORD-<unset>}"
EOF
chmod +x "$fixture/bin/psql"

total=0
failed=0
# expect <label> <output> <must contain> [must not contain]
expect() {
  total=$((total + 1))
  if [[ $2 != *"$3"* ]] || { [ -n "${4:-}" ] && [[ $2 == *"$4"* ]]; }; then
    failed=$((failed + 1))
    printf 'FAIL %s\n  wanted: %s%s\n  got: %s\n' "$1" "$3" "${4:+ and not $4}" "$2"
  fi
}
# run [VAR=value ...] [script options]: a clean environment with the fake psql first on PATH.
run() {
  local -a vars=()
  while [ $# -gt 0 ] && [[ $1 == [A-Z_]*=* ]]; do vars+=("$1"); shift; done
  env -i PATH="$fixture/bin:/usr/bin:/bin" HOME="$fixture" ${vars[@]+"${vars[@]}"} bash "$script" --dir "$project" "$@" 2>&1
}

url='postgresql://maintenance_stats:p%40ss@db.example.com:5432/app?sslmode=require&pgbouncer=true'

# The preview names the variable, file, host, and database, never the credentials.
out="$(run DB_STATS_URL="$url")"
expect 'preview names the source' "$out" 'Found DB_STATS_URL in environment: host db.example.com:5432, database app.'
expect 'preview sends nothing and hides the password' "$out" 'Nothing was sent' 'p%40ss'

# --execute: the password reaches psql through PGPASSWORD (decoded), never as an argument.
out="$(run DB_STATS_URL="$url" --execute)"
expect 'password not in arguments' "$out" 'ARGS postgresql://maintenance_stats@db.example.com:5432/app?sslmode=require ' 'p%40ss'
expect 'password via PGPASSWORD, decoded' "$out" 'PGPASSWORD p@ss'
expect 'ORM-only options dropped' "$out" 'sslmode=require' 'pgbouncer'

# A URL without a password leaves PGPASSWORD unset, so libpq falls back to ~/.pgpass.
out="$(run DB_STATS_URL='postgres://stats@db.example.com/app' --execute)"
expect 'no password, no PGPASSWORD' "$out" 'PGPASSWORD <unset>'
expect 'no password, URL unchanged' "$out" 'ARGS postgres://stats@db.example.com/app '

# Env files: the agent's own .env.agent.local first, then the other .local files, then the shared ones.
printf 'DATABASE_URL=postgres://app:x@shared.example.com/app\n' > "$project/.env"
printf 'DATABASE_URL=postgres://app:x@local.example.com/app\n' > "$project/.env.local"
out="$(run)"
expect '.env.local before .env' "$out" "Found DATABASE_URL in $project/.env.local: host local.example.com"
printf 'DB_STATS_URL="postgres://maintenance_stats:y@stats.example.com/app"\n' > "$project/.env.agent.local"
out="$(run)"
expect '.env.agent.local first' "$out" "Found DB_STATS_URL in $project/.env.agent.local: host stats.example.com"

# Nothing found: exit 3 and a message, and psql never runs.
rm "$project/.env" "$project/.env.local" "$project/.env.agent.local"
out="$(run --execute)"
code=$?
expect 'nothing found' "$out" 'No Postgres connection found' 'ARGS'
total=$((total + 1))
[ $code -eq 3 ] || { failed=$((failed + 1)); echo "FAIL nothing found: exit $code, expected 3"; }

printf '%d/%d runDbChecks cases passed\n' "$((total - failed))" "$total"
[ $failed -eq 0 ]
