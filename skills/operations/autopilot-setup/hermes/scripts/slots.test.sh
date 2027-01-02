#!/usr/bin/env bash
# Tests for slots.sh with a fake ps that only calls the pids listed in ALIVE live. No process is started
# and no state is read from a real profile.
# Usage: bash skills/operations/autopilot-setup/hermes/scripts/slots.test.sh
set -u
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
script="$here/slots.sh"

fixture="$(mktemp -d)"
trap 'rm -rf "$fixture"' EXIT
mkdir -p "$fixture/bin"
cat > "$fixture/bin/ps" <<'EOF'
#!/usr/bin/env bash
# ps -p <pid>: exit 0 only when the pid is in ALIVE.
pid=""
while [ $# -gt 0 ]; do
  case "$1" in -p) pid="${2-}"; shift 2 ;; *) shift ;; esac
done
case " ${ALIVE-} " in *" $pid "*) printf '  PID\n%s\n' "$pid"; exit 0 ;; esac
exit 1
EOF
chmod +x "$fixture/bin/ps"

total=0
failed=0
# expect <label> <output> <must contain> [must not contain]
expect() {
  total=$((total + 1))
  if [[ $2 != *"$3"* ]] || { [ -n "${4:-}" ] && [[ $2 == *"$4"* ]]; }; then
    failed=$((failed + 1))
    printf 'FAIL %s\n  wanted: %s%s\n  got: |%s|\n' "$1" "$3" "${4:+ and not $4}" "$2"
  fi
}
# run <alive pids> <state> <candidates> [options]: the fake ps first on PATH.
run() {
  local alive="$1" state="$2" cands="$3"
  shift 3
  # Written with a trailing newline, as a real dump has; the no-newline case is covered separately.
  printf '%s\n' "$state" > "$fixture/state"
  printf '%s\n' "$cands" > "$fixture/cands"
  env -i PATH="$fixture/bin:/usr/bin:/bin" ALIVE="$alive" \
    bash "$script" --state "$fixture/state" --candidates "$fixture/cands" "$@" 2>&1
}

now=1000000
# 61 and 125 minutes ago, and 5 minutes ago.
old=$((now - 61 * 60))
older=$((now - 125 * 60))
fresh=$((now - 5 * 60))

# --- Counting what is going -----------------------------------------------------------------------
r="$(run '111 222' "run:pr-12	pid=111 started=$fresh
run:card-ABC	pid=222 started=$fresh" '' --now $now)"
expect 'a live run keeps its slot' "$r" 'live	pr-12	111'
expect 'two live runs leave one slot' "$r" 'free	1'

r="$(run '111' "run:pr-12	pid=111 started=$fresh
run:card-ABC	pid=222 started=$fresh" '' --now $now)"
expect 'a run whose process ended is finished' "$r" 'finish	card-ABC	222'
expect 'a finished run frees its slot at once' "$r" 'free	2'

r="$(run '' '' '' --now $now)"
expect 'no runs means every slot is free' "$r" 'free	3'

r="$(run '111 222 333' "run:a	pid=111 started=$fresh
run:b	pid=222 started=$fresh
run:c	pid=333 started=$fresh" 'card-build	card-X' --now $now)"
expect 'a full house has no free slot' "$r" 'free	0'
expect 'nothing starts with no slot' "$r" 'skip	card-build	card-X	no-slot' 'start'

r="$(run '111 222 333 444' "run:a	pid=111 started=$fresh
run:b	pid=222 started=$fresh
run:c	pid=333 started=$fresh
run:d	pid=444 started=$fresh" '' --now $now)"
expect 'more runs than the limit never go negative' "$r" 'free	0'

r="$(run '111' "run:a	pid=111 started=$fresh" '' --now $now --limit 1)"
expect 'the limit is configurable' "$r" 'free	0'

# --- Stuck runs -----------------------------------------------------------------------------------
r="$(run '111' "run:pr-12	pid=111 started=$old" '' --now $now)"
expect 'a run past the limit is stuck' "$r" 'stuck	pr-12	111	61'
expect 'a stuck run is not reported as live' "$r" 'free	2' 'live	pr-12'

r="$(run '111' "run:pr-12	pid=111 started=$older stuck" '' --now $now)"
expect 'a stuck run already reported is held, not reported again' "$r" 'held	pr-12	111	125' 'stuck	pr-12'

r="$(run '111' "run:pr-12	pid=111 started=$old stuck" 'card-build	card-X' --now $now)"
expect 'a held run keeps its slot' "$r" 'free	2'

r="$(run '' "run:pr-12	pid=111 started=$older" '' --now $now)"
expect 'a stuck run whose process ended is finished, not stuck' "$r" 'finish	pr-12	111' 'stuck'

r="$(run '111' "run:pr-12	pid=111 started=$fresh" '' --now $now --stuck-minutes 1)"
expect 'the stuck limit is configurable' "$r" 'stuck	pr-12	111	5'

# --- Priority order -------------------------------------------------------------------------------
cands='routine	maintenance-2027-01-01
review	review-9
card-plan	card-P
card-build	card-B
ci-fail	pr-7
pr-comment	pr-3'
r="$(run '' '' "$cands" --now $now)"
expect 'the highest priority starts first' "${r%%$'\n'*}" 'free	3'
starts="$(printf '%s\n' "$r" | grep '^start' | cut -f3 | tr '\n' ' ')"
expect 'priority comes from the kind, not the order listed' "$starts" 'pr-3 pr-7 card-B '
expect 'a card waits behind a comment and failing CI' "$r" 'skip	card-plan	card-P	no-slot'
expect 'a routine waits behind the rest' "$r" 'skip	routine	maintenance-2027-01-01	no-slot'

r="$(run '' '' 'card-build	card-B
card-build	card-A' --now $now)"
expect 'within one kind the listed order holds' "$(printf '%s\n' "$r" | grep '^start' | cut -f3 | tr '\n' ' ')" 'card-B card-A '

# --- Never two runs on the same item --------------------------------------------------------------
r="$(run '111' "run:pr-12	pid=111 started=$fresh" 'pr-comment	pr-12' --now $now)"
expect 'an item that already has a run is skipped' "$r" 'skip	pr-comment	pr-12	running' 'start	pr-comment	pr-12'

r="$(run '' '' 'pr-comment	pr-12
ci-fail	pr-12' --now $now)"
expect 'the same item twice in the candidates starts once' "$r" 'skip	ci-fail	pr-12	running'

# A finished run frees its slot at once, but not its item: the result still has to be harvested and the
# key deleted, so a second run on the same pull request would race that. The item comes back next check.
r="$(run '' "run:pr-12	pid=111 started=$fresh" 'pr-comment	pr-12' --now $now)"
expect 'a finished run frees its slot but not its item' "$r" 'skip	pr-comment	pr-12	running'
expect 'the freed slot is still counted' "$r" 'free	3'

# --- Bad or partial state --------------------------------------------------------------------------
r="$(run '111' "run:pr-12	worktree=/tmp/wt started=$fresh" '' --now $now)"
expect 'a run with no pid is finished, so its key is cleaned up' "$r" 'finish	pr-12	?'

r="$(run '111' "run:pr-12	pid=abc started=$fresh" '' --now $now)"
expect 'a pid that is not a number is finished, never passed to ps' "$r" 'finish	pr-12	abc'

r="$(run '111' "run:pr-12	pid=111" '' --now $now)"
expect 'a run with no start time is live, not stuck' "$r" 'live	pr-12	111' 'stuck'

r="$(run '111' "run:pr-12	pid=111 started=$((now + 600))" '' --now $now)"
expect 'a start time in the future is not stuck' "$r" 'live	pr-12	111' 'stuck'

r="$(run '111' "seen:daily	4821
run:pr-12	pid=111 started=$fresh
merge:41	docs-only a1b2c3" '' --now $now)"
expect 'keys that are not runs are ignored' "$r" 'live	pr-12	111'
expect 'only run keys count toward the slots' "$r" 'free	2'

r="$(run '111' "run:	pid=111 started=$fresh" '' --now $now)"
expect 'a run key with no item is ignored' "$r" 'free	3'

r="$(run '' '' 'card-build	card-X
nonsense	card-Y' --now $now)"
expect 'an unknown candidate kind is left alone' "$r" 'start	card-build	card-X' 'card-Y'

# --- The launch lock --------------------------------------------------------------------------------
# Counting is always safe; only the start decisions are gated.
lock="$fixture/launch.lock"
rm -rf "$lock"
r="$(run '' '' 'card-build	card-X' --now $now --lock "$lock")"
expect 'a free lock is taken and the start decisions are made' "$r" 'start	card-build	card-X'
expect 'taking the lock creates the directory' "$([ -d "$lock" ] && echo yes)" 'yes'

r="$(run '' '' 'card-build	card-Y' --now $now --lock "$lock")"
expect 'a held lock starts nothing' "$r" "locked	$lock" 'start'

# A lock older than the stale limit is taken over, so a job that died holding it cannot block for ever.
touch -t 200001010000 "$lock"
# No --now here: the lock's mtime is real, so the age is measured against the real clock.
r="$(run '' '' 'card-build	card-Z' --lock "$lock")"
expect 'a stale lock is taken over' "$r" 'start	card-build	card-Z' 'locked'
rm -rf "$lock"

r="$(run '111' "run:pr-12	pid=111 started=$fresh" '' --now $now --lock "$fixture/held.lock")"
expect 'without the lock, counting still reports' "$r" 'live	pr-12	111'
mkdir -p "$fixture/held.lock"
r="$(run '111' "run:pr-12	pid=111 started=$fresh" 'card-build	card-X' --now $now --lock "$fixture/held.lock")"
expect 'a locked run still reports what is going' "$r" 'live	pr-12	111'
expect 'a locked run still reports the free slots' "$r" 'free	2'
expect 'a locked run makes no start decision' "$r" "locked	$fixture/held.lock" 'start'
rm -rf "$fixture/held.lock"

# --- stat on either platform ------------------------------------------------------------------------
# The stale-lock check needs an mtime, and the two stats disagree: GNU takes -c and treats -f as "show the
# filesystem", printing text that starts with "File:"; BSD takes -f and rejects -c. Both are faked here,
# because a wrong answer does not fail loudly — it reaches arithmetic as a word.
mkgnu() {
  mkdir -p "$1"
  cat > "$1/stat" <<'STATEOF'
#!/usr/bin/env bash
case "${1-}" in
  -c) shift 2; printf '%s\n' 946684800 ;;            # GNU: -c %Y works
  -f) shift 2; printf '  File: "%s"\n' "${1-}" ;;     # GNU: -f is the filesystem, and it succeeds
  *) exit 1 ;;
esac
STATEOF
  chmod +x "$1/stat"
}
mkbsd() {
  mkdir -p "$1"
  cat > "$1/stat" <<'STATEOF'
#!/usr/bin/env bash
case "${1-}" in
  -f) shift 2; printf '%s\n' 946684800 ;;            # BSD: -f %m works
  *) printf 'stat: illegal option\n' >&2; exit 1 ;;  # BSD: -c is rejected
esac
STATEOF
  chmod +x "$1/stat"
}
mkgnu "$fixture/gnu"
mkbsd "$fixture/bsd"
for platform in gnu bsd; do
  lk="$fixture/$platform.lock"
  mkdir -p "$lk"
  out="$(printf '' > "$fixture/state"; printf 'card-build\tcard-S\n' > "$fixture/cands"
    env -i PATH="$fixture/$platform:$fixture/bin:/usr/bin:/bin" ALIVE="" \
      bash "$script" --state "$fixture/state" --candidates "$fixture/cands" --lock "$lk" 2>&1)"
  expect "a stale lock is taken over with $platform stat" "$out" 'start	card-build	card-S' 'locked'
  expect "no word reaches arithmetic with $platform stat" "$out" 'start' 'unbound variable'
  rm -rf "$lk"
done

# --- Arguments --------------------------------------------------------------------------------------
out="$(env -i PATH="$fixture/bin:/usr/bin:/bin" bash "$script" --help 2>&1)"
expect '--help explains the output' "$out" 'start   <kind> <item>'

out="$(env -i PATH="$fixture/bin:/usr/bin:/bin" bash "$script" --candidates /dev/null 2>&1)"
expect '--state is required' "$out" '--state is required'

out="$(env -i PATH="$fixture/bin:/usr/bin:/bin" bash "$script" --state /dev/null --candidates /dev/null --limit x 2>&1)"
expect 'a limit that is not a number is refused' "$out" 'not a whole number'

out="$(env -i PATH="$fixture/bin:/usr/bin:/bin" bash "$script" --state "$fixture/missing" --candidates /dev/null 2>&1)"
expect 'a missing state file is named' "$out" 'no such file'

# /dev/null is how an empty list is passed; it is a character device, not a regular file.
out="$(env -i PATH="$fixture/bin:/usr/bin:/bin" bash "$script" --state /dev/null --candidates /dev/null 2>&1)"
expect '/dev/null is accepted as an empty list' "$out" 'free	3' 'no such file'

out="$(printf 'run:a\tpid=111 started=%s\n' "$fresh" |
  env -i PATH="$fixture/bin:/usr/bin:/bin" ALIVE=111 bash "$script" --state - --candidates /dev/null --now $now 2>&1)"
expect 'state reads from stdin with -' "$out" 'live	a	111'

printf '%s/%s slots cases passed\n' "$((total - failed))" "$total"
[ "$failed" = 0 ]
