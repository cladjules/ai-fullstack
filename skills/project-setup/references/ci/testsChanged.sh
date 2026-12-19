#!/usr/bin/env bash
# Lists changes to existing tests a reviewer must read: removed or edited assertions, new skips or .only,
# deleted test files, updated snapshots, and changed thresholds (coverage, performance budgets, k6).
# It never fails the build, since a changed requirement can justify each; the workflow labels the PR.
# Usage: testsChanged.sh <base-ref>    Prints Markdown, or nothing when there is nothing to read.
set -uo pipefail

base="$(git merge-base "${1:?Usage: testsChanged.sh <base-ref>}" HEAD)" || exit 2

# One "- `file`: what" line per finding. Lines are shortened and backticks replaced so the Markdown holds.
findings="$(
  {
    git diff -U0 --no-renames "$base" HEAD -- '*.test.*' '*.spec.*' |
      awk '
        function show(s) { gsub(/`/, "'\''", s); sub(/^[-+][[:space:]]*/, "", s); return length(s) > 100 ? substr(s, 1, 100) "..." : s }
        /^--- a\// { file = substr($0, 7); next }
        /^\+\+\+ b\// { file = substr($0, 7); next }
        /^(---|\+\+\+) / { next }
        /^-.*(expect\(|assert|should)/ { printf "- `%s`: removed or edited `%s`\n", file, show($0); next }
        /^\+.*(\.(skip|only|todo|fixme)\(|[^A-Za-z_](xit|xdescribe)\()/ { printf "- `%s`: added `%s`\n", file, show($0) }
      '
    git diff --name-only --no-renames --diff-filter=D "$base" HEAD -- '*.test.*' '*.spec.*' |
      sed 's/.*/- `&`: test file deleted/'
    git diff --name-only --no-renames --diff-filter=MD "$base" HEAD -- '*.snap' '**/__snapshots__/**' |
      sed 's/.*/- `&`: snapshot updated or removed/'
    git diff -U0 --no-renames "$base" HEAD -- '*.ts' '*.js' '*.mjs' '*.cjs' '*.json' '*.yml' '*.yaml' '*.toml' \
      ':!*.test.*' ':!*.spec.*' ':!*lock.json' |
      awk '
        /^\+\+\+ b\// { file = substr($0, 7); next }
        /^--- a\// { file = substr($0, 7); next }
        /^(---|\+\+\+) / { next }
        /^[-+].*[Tt]hreshold/ && !seen[file]++ { printf "- `%s`: threshold changed\n", file }
      '
  } | awk '!dup[$0]++'
)"

[ -n "$findings" ] || exit 0
cat <<EOF
<!-- tests-changed -->
### Changes to existing tests

Each one needs a reason in the PR's Proof table; a reviewer checks it against the PR's purpose (regression-testing, Trust The Tests).

$findings
EOF
