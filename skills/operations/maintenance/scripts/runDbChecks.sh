#!/usr/bin/env bash
# Finds a Postgres connection the project already has and runs the maintenance checks
# (references/postgres-checks.sql) with it, inside a read-only transaction.
# A connection string is never printed: the preview names only the variable, where it was found,
# and the host and database it points at.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SQL_FILE="$SCRIPT_DIR/../references/postgres-checks.sql"
# A stats-only connection first, then the names apps and hosting providers commonly use.
VARS=(DB_STATS_URL DB_URL DATABASE_URL POSTGRES_URL POSTGRES_URL_NON_POOLING SUPABASE_DB_URL DIRECT_URL)
# The agent's own file first (only the stats-only connection belongs there), then the other git-ignored
# .local files, then the shared ones.
ENV_FILES=(.env.agent.local .env.local .env.development.local .env.development .env)

usage() {
  cat <<'EOF'
Usage: runDbChecks.sh [--dir DIR] [--var NAME] [--env-file FILE] [--execute] [--out FILE]

Finds a Postgres connection and runs the maintenance database checks with it, read-only.

Search order: the environment first, then the env files in the project directory
(.env.agent.local, .env.local, .env.development.local, .env.development, .env), each for these
variables in order:
DB_STATS_URL, DB_URL, DATABASE_URL, POSTGRES_URL, POSTGRES_URL_NON_POOLING, SUPABASE_DB_URL, DIRECT_URL.

  --dir DIR        project directory holding the env files (default: current directory)
  --var NAME       look only for this variable
  --env-file FILE  look only in this env file after the environment (for example .env.production)
  --execute        run the checks; without it, only report what was found and send nothing
  --out FILE       write the check output to FILE instead of stdout
  --help           print this help

The checks run inside BEGIN READ ONLY, so nothing is written even when the role could write.
No value is ever printed. Exit codes: 0 found or ran, 3 no connection found, 4 psql missing.
EOF
}

dir="."
only_var=""
env_file=""
execute=0
out=""
while [ $# -gt 0 ]; do
  case "$1" in
    --dir) dir="${2:?--dir needs a directory}"; shift 2 ;;
    --var) only_var="${2:?--var needs a name}"; shift 2 ;;
    --env-file) env_file="${2:?--env-file needs a file}"; shift 2 ;;
    --execute) execute=1; shift ;;
    --out) out="${2:?--out needs a file}"; shift 2 ;;
    --help|-h) usage; exit 0 ;;
    *) echo "Unknown option: $1" >&2; usage >&2; exit 1 ;;
  esac
done

is_postgres() { case "$1" in postgres://*|postgresql://*) return 0 ;; *) return 1 ;; esac; }

# The value of NAME in an env file, for internal use only; it is captured, never shown.
value_from_file() {
  local line
  line="$(grep -m1 -E "^[[:space:]]*(export[[:space:]]+)?$2[[:space:]]*=" "$1" 2>/dev/null || true)"
  [ -n "$line" ] || return 1
  line="${line#*=}"
  line="${line#"${line%%[![:space:]]*}"}"
  line="${line%"${line##*[![:space:]]}"}"
  case "$line" in
    \"*) line="${line#\"}"; line="${line%%\"*}" ;;
    \'*) line="${line#\'}"; line="${line%%\'*}" ;;
    *) line="${line%% #*}" ;;
  esac
  printf '%s' "$line"
}

# Drops the query parameters ORMs add that libpq rejects (Prisma's pgbouncer, schema, ...).
clean_url() {
  local url="$1" base query kept="" kv
  case "$url" in
    *\?*) base="${url%%\?*}"; query="${url#*\?}" ;;
    *) printf '%s' "$url"; return ;;
  esac
  local parts=()
  IFS='&' read -r -a parts <<< "$query"
  for kv in "${parts[@]}"; do
    case "${kv%%=*}" in
      pgbouncer|connection_limit|pool_timeout|schema|statement_cache_size|socket_timeout) ;;
      *) kept="${kept:+$kept&}$kv" ;;
    esac
  done
  printf '%s' "$base${kept:+?$kept}"
}

names=("${VARS[@]}")
[ -n "$only_var" ] && names=("$only_var")

found_name=""
found_from=""
found_url=""
for name in "${names[@]}"; do
  value="${!name:-}"
  if [ -n "$value" ] && is_postgres "$value"; then
    found_name="$name"; found_from="environment"; found_url="$value"; break
  fi
done

if [ -z "$found_url" ]; then
  files=()
  if [ -n "$env_file" ]; then
    case "$env_file" in /*) files=("$env_file") ;; *) files=("$dir/$env_file") ;; esac
  else
    for f in "${ENV_FILES[@]}"; do files+=("$dir/$f"); done
  fi
  for f in "${files[@]}"; do
    [ -f "$f" ] || continue
    for name in "${names[@]}"; do
      value="$(value_from_file "$f" "$name" || true)"
      if [ -n "$value" ] && is_postgres "$value"; then
        found_name="$name"; found_from="$f"; found_url="$value"; break 2
      fi
    done
  done
fi

if [ -z "$found_url" ]; then
  echo "No Postgres connection found in the environment or the env files (looked for: ${names[*]})." >&2
  exit 3
fi

# Host and database only: the credentials before '@' are dropped.
rest="${found_url#*://}"
authority="${rest%%/*}"
authority="${authority%%\?*}"
host="${authority##*@}"
database="${rest#"$authority"}"
database="${database#/}"
database="${database%%\?*}"
echo "Found $found_name in $found_from: host ${host:-local socket}, database ${database:-default}."
case "${host%%:*}" in
  ""|localhost|127.0.0.1|"[::1]"|host.docker.internal)
    echo "This is a local database: its statistics show local use only, not production traffic." ;;
esac

if ! command -v psql >/dev/null 2>&1; then
  echo "psql is not installed. Install it (for example: brew install libpq), or run the checks in guided mode." >&2
  exit 4
fi

if [ "$execute" -ne 1 ]; then
  echo "Would run, read-only: psql <$found_name> -X -v ON_ERROR_ROLLBACK=on -c 'BEGIN READ ONLY' -f $SQL_FILE -c 'ROLLBACK'"
  echo "Nothing was sent. Add --execute to run it."
  exit 0
fi

url="$(clean_url "$found_url")"

# The password goes to psql through PGPASSWORD, not the command line, where `ps` shows it to every user
# on the machine (a shared CI runner, for example). The URL psql sees keeps the user, host, and options.
scheme="${url%%://*}"
rest="${url#*://}"
authority="${rest%%[/?]*}"
after_authority="${rest#"$authority"}"
password=""
case "$authority" in
  *@*)
    userinfo="${authority%@*}"
    hostport="${authority##*@}"
    case "$userinfo" in
      *:*) password="${userinfo#*:}"; userinfo="${userinfo%%:*}" ;;
    esac
    authority="${userinfo:+$userinfo@}$hostport" ;;
esac
url="$scheme://$authority$after_authority"
# URL-encoded characters (%40 for @) are decoded, as libpq would.
[ -n "$password" ] && printf -v password '%b' "${password//%/\\x}"

run_checks() {
  if [ -n "$password" ]; then
    PGPASSWORD="$password" PGCONNECT_TIMEOUT=15 psql "$url" -X -q -P pager=off -v ON_ERROR_ROLLBACK=on \
      -c 'BEGIN READ ONLY' -f "$SQL_FILE" -c 'ROLLBACK'
  else
    PGCONNECT_TIMEOUT=15 psql "$url" -X -q -P pager=off -v ON_ERROR_ROLLBACK=on \
      -c 'BEGIN READ ONLY' -f "$SQL_FILE" -c 'ROLLBACK'
  fi
}
if [ -n "$out" ]; then
  run_checks > "$out"
  echo "Wrote the check output to $out."
else
  run_checks
fi
