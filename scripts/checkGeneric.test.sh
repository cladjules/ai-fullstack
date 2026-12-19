#!/usr/bin/env bash
# Tests for checkGeneric.sh against throwaway git repositories and made-up terms.
# Usage: bash scripts/checkGeneric.test.sh
set -u
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
fixture="$(mktemp -d)"
trap 'rm -rf "$fixture"' EXIT

total=0
failed=0
expect() { # expect <label> <exit code> <text the output must contain, or ""> <text it must not contain, or "">
  total=$((total + 1))
  if [ "$code" -ne "$2" ] || { [ -n "$3" ] && ! printf '%s' "$out" | grep -q -F -- "$3"; } \
    || { [ -n "$4" ] && printf '%s' "$out" | grep -q -i -F -- "$4"; }; then
    failed=$((failed + 1))
    printf 'FAIL %s: exit %s, output:\n%s\n' "$1" "$code" "$out"
  fi
}
noreply="7@users.noreply.github.com"
new_repo() { # a repository with one clean commit
  repo="$fixture/$1"
  mkdir -p "$repo"
  git -C "$repo" init -q -b main
  printf 'A shop sells products.\n' > "$repo/README.md"
  git -C "$repo" add README.md
  git -C "$repo" -c user.name=someone -c user.email="$noreply" commit -q -m "feat: first"
}
run() { out="$(cd "$repo" && PRIVATE_TERMS_FILE="$fixture/none" bash "$here/checkGeneric.sh" "$@" 2>&1)"; code=$?; }
terms=$'# private\nAcmeCorp\n  widget-co  \n'

new_repo clean
out="$(cd "$repo" && PRIVATE_TERMS="$terms" bash "$here/checkGeneric.sh" --range "HEAD~0..HEAD" 2>&1)"; code=$?
expect "clean repository" 0 "nothing private found" ""

out="$(cd "$repo" && PRIVATE_TERMS="" PRIVATE_TERMS_FILE="$fixture/none" bash "$here/checkGeneric.sh" 2>&1)"; code=$?
expect "no terms fails" 1 "No private terms" ""

printf '%s' "$terms" > "$fixture/terms"
out="$(cd "$repo" && PRIVATE_TERMS="" PRIVATE_TERMS_FILE="$fixture/terms" bash "$here/checkGeneric.sh" 2>&1)"; code=$?
expect "terms from the file" 0 "nothing private found" ""

printf 'Found on acmecorp#12.\n' >> "$repo/README.md"
out="$(cd "$repo" && PRIVATE_TERMS="$terms" bash "$here/checkGeneric.sh" 2>&1)"; code=$?
expect "a term in a tracked file, any case, place only" 1 "file README.md:2" "acmecorp"

new_repo untracked
printf 'widget-co\n' > "$repo/notes.md"
out="$(cd "$repo" && PRIVATE_TERMS="$terms" bash "$here/checkGeneric.sh" 2>&1)"; code=$?
expect "a term in an untracked file, spaces around the term trimmed" 1 "file notes.md:1" ""

new_repo ignored
printf 'notes.md\n' > "$repo/.gitignore"
printf 'widget-co\n' > "$repo/notes.md"
out="$(cd "$repo" && PRIVATE_TERMS="$terms" bash "$here/checkGeneric.sh" 2>&1)"; code=$?
expect "an ignored file is left out" 0 "nothing private found" ""

new_repo comment
printf '# private\n' >> "$repo/README.md"
out="$(cd "$repo" && PRIVATE_TERMS="$terms" bash "$here/checkGeneric.sh" 2>&1)"; code=$?
expect "comment lines in the terms are not terms" 0 "nothing private found" ""

new_repo paths
mkdir -p "$repo/app/acmecorp"
printf 'x\n' > "$repo/app/acmecorp/page.tsx"
out="$(cd "$repo" && PRIVATE_TERMS="$terms" bash "$here/checkGeneric.sh" 2>&1)"; code=$?
expect "a term in a path" 1 "path app/" ""

new_repo message
base="$(git -C "$repo" rev-parse HEAD)"
printf 'more\n' >> "$repo/README.md"
git -C "$repo" -c user.name=someone -c user.email="$noreply" commit -q -am "fix: found on AcmeCorp's preview"
out="$(cd "$repo" && PRIVATE_TERMS="$terms" bash "$here/checkGeneric.sh" --range "$base..HEAD" 2>&1)"; code=$?
expect "a term in a commit message" 1 "a name or the message" "acmecorp"
out="$(cd "$repo" && PRIVATE_TERMS="$terms" bash "$here/checkGeneric.sh" --range "HEAD..HEAD" 2>&1)"; code=$?
expect "an empty range checks no commit" 0 "nothing private found" ""
out="$(cd "$repo" && PRIVATE_TERMS="$terms" bash "$here/checkGeneric.sh" --range "0000000000000000000000000000000000000000..HEAD" 2>&1)"; code=$?
expect "a new branch checks every commit" 1 "a name or the message" ""

new_repo email
base="$(git -C "$repo" rev-parse HEAD)"
printf 'more\n' >> "$repo/README.md"
git -C "$repo" -c user.name=someone -c user.email=someone@example.com commit -q -am "fix: more"
out="$(cd "$repo" && PRIVATE_TERMS="$terms" bash "$here/checkGeneric.sh" --range "$base..HEAD" 2>&1)"; code=$?
expect "a commit made with any address passes" 0 "nothing private found" ""

new_repo text
printf 'Title\n\nSeen on the Widget-Co dashboard.\n' > "$fixture/pr.txt"
out="$(cd "$repo" && PRIVATE_TERMS="$terms" bash "$here/checkGeneric.sh" --text-file "$fixture/pr.txt" 2>&1)"; code=$?
expect "a term in a pull request's text" 1 "text $fixture/pr.txt" "widget-co"
run --text-file "$fixture/missing.txt"
expect "a missing text file" 1 "No private terms" ""
out="$(cd "$repo" && PRIVATE_TERMS="$terms" bash "$here/checkGeneric.sh" --text-file "$fixture/missing.txt" 2>&1)"; code=$?
expect "a missing text file with terms" 2 "No such file" ""
out="$(cd "$repo" && PRIVATE_TERMS="$terms" bash "$here/checkGeneric.sh" --range "nope..HEAD" 2>&1)"; code=$?
expect "a bad range" 2 "Cannot read the commits" ""
out="$(cd "$repo" && PRIVATE_TERMS="$terms" bash "$here/checkGeneric.sh" --bogus 2>&1)"; code=$?
expect "an unknown option" 2 "Usage" ""

echo "$((total - failed))/$total checkGeneric cases passed"
[ "$failed" -eq 0 ]
