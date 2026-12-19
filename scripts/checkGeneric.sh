#!/usr/bin/env bash
# Fails when the repository's files, a commit range, or a text such as a pull request's title
# and body contains a private term (a personal name or email address, a real project's name). It prints where, never
# the matched text, so its output is safe to share.
# Terms: one per line, case-insensitive, matched as plain text; blank lines and lines starting with # are ignored. They
# come from PRIVATE_TERMS or the file PRIVATE_TERMS_FILE (default
# ~/.config/ai-fullstack/private-terms), never from the repository.
# Usage: bash scripts/checkGeneric.sh [--range <base>..<head>] [--text-file <file>]...
set -u
usage="Usage: bash scripts/checkGeneric.sh [--range <base>..<head>] [--text-file <file>]..."
range=""
texts=()
while [ $# -gt 0 ]; do
  case "$1" in
    --range) [ $# -ge 2 ] || { echo "$usage" >&2; exit 2; }; range="$2"; shift 2 ;;
    --text-file) [ $# -ge 2 ] || { echo "$usage" >&2; exit 2; }; texts+=("$2"); shift 2 ;;
    *) echo "$usage" >&2; exit 2 ;;
  esac
done

terms_file="${PRIVATE_TERMS_FILE:-$HOME/.config/ai-fullstack/private-terms}"
terms="$(mktemp)"
trap 'rm -f "$terms"' EXIT
if [ -n "${PRIVATE_TERMS:-}" ]; then
  printf '%s\n' "$PRIVATE_TERMS"
elif [ -f "$terms_file" ]; then
  cat "$terms_file"
fi | tr -d '\r' | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//' | grep -v -E '^(#|$)' > "$terms"
if [ ! -s "$terms" ]; then
  echo "No private terms: set PRIVATE_TERMS, or list them in $terms_file, one per line." >&2
  exit 1
fi

found=0
report() { found=$((found + 1)); echo "$1"; }

# Files, tracked and untracked (ignored files left out): where a term appears, and paths that contain one.
while IFS= read -r hit; do report "file $hit"; done < <(git grep -n -I -i -F --untracked -f "$terms" 2>/dev/null | cut -d: -f1,2)
while IFS= read -r path; do report "path $path"; done < <(git ls-files --cached --others --exclude-standard | grep -i -F -f "$terms")

# Commits: names and messages.
if [ -n "$range" ]; then
  base="${range%%..*}"
  head="${range##*..}"
  case "$base" in
    "" | 0000000000000000000000000000000000000000) revs="$(git rev-list "$head" 2>/dev/null)" ;;
    *) revs="$(git rev-list "$base..$head" 2>/dev/null)" ;;
  esac || { echo "Cannot read the commits in $range." >&2; exit 2; }
  for c in $revs; do
    git show -s --format='%an%n%cn%n%B' "$c" | grep -q -i -F -f "$terms" && report "commit $c: a name or the message"
  done
fi

# Texts, such as a pull request's title and body.
for f in ${texts[@]+"${texts[@]}"}; do
  [ -f "$f" ] || { echo "No such file: $f" >&2; exit 2; }
  grep -q -i -F -f "$terms" "$f" && report "text $f"
done

if [ "$found" -gt 0 ]; then
  echo "Private data check: $found finding(s); the matched text is not printed." >&2
  exit 1
fi
echo "Private data check: nothing private found."
