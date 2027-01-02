#!/usr/bin/env bash
# Decides what the autopilot starts, harvests, and reports this check, from its own recorded state.
# This is the clerical half of the loop skill's Parallel Runs section: counting what is going, noticing
# what ended or is stuck, and filling the free slots in priority order. It has one right answer, so it
# is code with tests instead of prose a model re-reads every check.
#
# It decides nothing that needs judgment: it never starts, kills, or reports anything itself, and it
# reads no pull request, card, or log. The loop still decides whether an item deserves a run at all and
# what to say about it; this only says how many slots are free and which candidates fit them.
set -euo pipefail

limit=3
stuck_minutes=60
now=""
state_file=""
candidates_file=""
lock_dir=""
lock_stale_minutes=5

usage() {
  cat <<'EOF'
Usage: slots.sh --state FILE --candidates FILE [--limit N] [--stuck-minutes N]
                [--lock DIR] [--now EPOCH]

Reads the autopilot's run state and the items waiting, and prints what this check should do.

  --state FILE       recorded state, one `key<TAB>value` line per notepad key (`-` for stdin)
  --candidates FILE  items waiting, one `kind<TAB>item` line (`-` for stdin)
  --limit N          how many runs may go at once (default: 3, the Autopilot row's `runs:`)
  --stuck-minutes N  a run going longer than this is stuck (default: 60)
  --lock DIR         take this directory before deciding what to start, so two jobs cannot
                     fill the same slot; a lock older than 5 minutes is stale and taken over
  --now EPOCH        the current time in seconds, for tests (default: now)

A `run:<item>` value holds `pid=<n> started=<epoch>`, and `stuck` once it has been reported as stuck.
Any other field on the line (worktree, branch, output file) is carried along untouched.

Candidate kinds, highest priority first, as Parallel Runs orders them:
  pr-comment, ci-fail, card-build, card-plan, review, routine

Output, one decision per line:
  live    <item> <pid>          still going, keeps its slot
  finish  <item> <pid>          its process ended; harvest, report, and delete its key
  stuck   <item> <pid> <mins>   past the limit and not yet reported; report once and mark it
  held    <item> <pid> <mins>   already reported stuck; it still keeps its slot
  free    <n>                   slots open after the live, stuck, and held runs
  start   <kind> <item>         start this one, in the order printed
  skip    <kind> <item> <why>   not started: `running` (already has a run) or `no-slot`
  locked  <dir>                another job holds the lock; nothing is started this run

Exit status is 0 whenever the state parsed, whether or not anything is free to start.
EOF
}

while [ $# -gt 0 ]; do
  case "$1" in
    --state) state_file="${2-}"; shift 2 ;;
    --candidates) candidates_file="${2-}"; shift 2 ;;
    --limit) limit="${2-}"; shift 2 ;;
    --stuck-minutes) stuck_minutes="${2-}"; shift 2 ;;
    --lock) lock_dir="${2-}"; shift 2 ;;
    --now) now="${2-}"; shift 2 ;;
    --help | -h) usage; exit 0 ;;
    *) printf 'slots.sh: unknown option %s\n' "$1" >&2; exit 2 ;;
  esac
done

[ -n "$state_file" ] || { printf 'slots.sh: --state is required\n' >&2; exit 2; }
[ -n "$candidates_file" ] || { printf 'slots.sh: --candidates is required\n' >&2; exit 2; }
for n in "$limit" "$stuck_minutes" ${now:+"$now"}; do
  case "$n" in '' | *[!0-9]*) printf 'slots.sh: %s is not a whole number\n' "$n" >&2; exit 2 ;; esac
done
[ -n "$now" ] || now="$(date +%s)"

read_lines() { # $1 = file or -
  if [ "$1" = - ]; then cat; else
    # -e, not -f: /dev/null is the plain way to pass an empty list, and it is a character device.
    [ -e "$1" ] || { printf 'slots.sh: no such file: %s\n' "$1" >&2; exit 2; }
    cat -- "$1"
  fi
}

# field <line> <name>: the value of `name=value` in a space-separated line, empty when absent.
field() {
  local word
  for word in $1; do
    case "$word" in "$2"=*) printf '%s' "${word#*=}"; return 0 ;; esac
  done
  printf ''
}

# A process this machine still has. `ps -p` and not `kill -0`, which cannot tell a live process owned by
# somebody else from one that is gone.
alive() { ps -p "$1" > /dev/null 2>&1; }

# file_mtime <path>: the path's last-modified time in epoch seconds. BSD stat and GNU stat disagree on the
# flag, so try both. GNU first, because BSD stat rejects -c outright while GNU stat accepts -f as "show the
# filesystem" and prints something that is not a number at all. The answer is checked either way: a caller
# doing arithmetic on "File: ..." would read its first word as a variable name.
file_mtime() {
  local m
  for m in "$(stat -c %Y -- "$1" 2> /dev/null)" "$(stat -f %m -- "$1" 2> /dev/null)"; do
    case "$m" in '' | *[!0-9]*) continue ;; *) printf '%s' "$m"; return 0 ;; esac
  done
  return 1
}

busy=0
running_items=" "

# --- What is already going -------------------------------------------------------------------------
# Read every `run:` key once, in the order the state gives, so the output is stable.
while IFS=$'\t' read -r key value || [ -n "$key" ]; do
  case "$key" in 'run:'*) ;; *) continue ;; esac
  item="${key#run:}"
  [ -n "$item" ] || continue
  pid="$(field "$value" pid)"
  started="$(field "$value" started)"
  case "$pid" in '' | *[!0-9]*) printf 'finish\t%s\t%s\n' "$item" "${pid:-?}"; continue ;; esac

  running_items="$running_items$item "
  if ! alive "$pid"; then
    # Its process ended: the loop harvests the result, reports it, and deletes the key. The slot is free
    # again this check, so another item can take it, but this item is not: its result is not read yet, and
    # a second run on the same pull request or card would race the harvest. It comes back next check.
    printf 'finish\t%s\t%s\n' "$item" "$pid"
    continue
  fi

  busy=$((busy + 1))
  mins=0
  case "$started" in
    '' | *[!0-9]*) ;;
    *) [ "$now" -gt "$started" ] && mins=$(((now - started) / 60)) ;;
  esac
  if [ "$mins" -ge "$stuck_minutes" ]; then
    # Never killed: a stuck run keeps its slot until it ends, and is reported once.
    case " $value " in
      *' stuck '*) printf 'held\t%s\t%s\t%s\n' "$item" "$pid" "$mins" ;;
      *) printf 'stuck\t%s\t%s\t%s\n' "$item" "$pid" "$mins" ;;
    esac
  else
    printf 'live\t%s\t%s\n' "$item" "$pid"
  fi
done < <(read_lines "$state_file")

free=$((limit - busy))
[ "$free" -ge 0 ] || free=0
printf 'free\t%s\n' "$free"

# --- The launch lock ---------------------------------------------------------------------------
# Counting what is going is safe from anywhere; deciding what to start is not. Two jobs that wake in the
# same tick would both read the same free slots and both launch into them. `mkdir` either creates the
# directory or fails, in one step, so whoever creates it decides and the other starts nothing this run.
# A job that dies between taking the lock and launching would hold it for ever, so a lock whose own
# mtime is older than the stale limit is taken over: longer than a check needs, shorter than the gap
# between them.
take_lock() {
  [ -n "$lock_dir" ] || return 0
  if mkdir "$lock_dir" 2> /dev/null; then return 0; fi
  local held age
  held="$(file_mtime "$lock_dir")" || return 1
  age=$(((now - held) / 60))
  [ "$age" -ge "$lock_stale_minutes" ] || return 1
  # Stale: drop it and try once more. A second job racing this same recovery loses the mkdir and defers.
  rmdir "$lock_dir" 2> /dev/null || return 1
  mkdir "$lock_dir" 2> /dev/null || return 1
  return 0
}

if ! take_lock; then
  printf 'locked\t%s\n' "$lock_dir"
  exit 0
fi

# --- What fills the free slots ---------------------------------------------------------------------
# Priority order comes from the kind, not from the order the candidates were listed, so a card cannot
# jump ahead of a reviewer's comment just by being read first.
order="pr-comment ci-fail card-build card-plan review routine"
candidates="$(read_lines "$candidates_file")"

for kind in $order; do
  while IFS=$'\t' read -r k item || [ -n "$k" ]; do
    [ "$k" = "$kind" ] || continue
    [ -n "$item" ] || continue
    # Never two runs on the same pull request, card, or branch.
    case "$running_items" in *" $item "*) printf 'skip\t%s\t%s\trunning\n' "$kind" "$item"; continue ;; esac
    if [ "$free" -gt 0 ]; then
      free=$((free - 1))
      running_items="$running_items$item "
      printf 'start\t%s\t%s\n' "$kind" "$item"
    else
      # What gets no slot waits for a later check. It is not news and nothing is reported for it.
      printf 'skip\t%s\t%s\tno-slot\n' "$kind" "$item"
    fi
  done <<< "$candidates"
done
