#!/usr/bin/env bash
# Fail-first for a bug-fix PR: the PR's new and changed tests must fail against the base branch's code, on
# an assertion. It rewrites the working tree, so run it as its own CI job on a throwaway checkout.
# Usage: failFirst.sh <base-ref> -- <test command...>    (the test files are appended to the command)
# A PR description line starting with "Tests: not needed" (passed in PR_BODY) skips it, with its reason.
# Exit: 0 the tests fail at base on an assertion, or the PR says no test is possible;
#       1 the PR adds no test, the tests pass without the fix, or they fail to load rather than assert;
#       2 usage or git error.
set -uo pipefail

base_ref="${1:-}"
shift || true
[ "${1:-}" = -- ] && shift
if [ -z "$base_ref" ] || [ $# -eq 0 ]; then
  echo "Usage: failFirst.sh <base-ref> -- <test command...>" >&2
  exit 2
fi
base="$(git merge-base "$base_ref" HEAD)" || exit 2

not_needed="$(printf '%s\n' "${PR_BODY:-}" | grep -m1 -E '^[[:space:]]*Tests: not needed' || true)"
test_globs=('*.test.*' '*.spec.*')
not_tests=(. ':!*.test.*' ':!*.spec.*')

tests=()
while IFS= read -r f; do [ -n "$f" ] && tests+=("$f"); done \
  < <(git diff --name-only --no-renames --diff-filter=AM "$base" HEAD -- "${test_globs[@]}")
if [ ${#tests[@]} -eq 0 ]; then
  if [ -n "$not_needed" ]; then
    echo "No test, and the PR says why: $not_needed"
    exit 0
  fi
  echo "::error::A fix: PR adds or changes no test. Add a regression test that fails without the fix, or add a 'Tests: not needed' line with the reason (regression-testing)."
  exit 1
fi

# Back to the base branch's code, keeping the PR's tests: changed and deleted files come back from base,
# and files the PR added are removed.
code=()
while IFS= read -r f; do [ -n "$f" ] && code+=("$f"); done \
  < <(git diff --name-only --no-renames --diff-filter=MD "$base" HEAD -- "${not_tests[@]}")
added=()
while IFS= read -r f; do [ -n "$f" ] && added+=("$f"); done \
  < <(git diff --name-only --no-renames --diff-filter=A "$base" HEAD -- "${not_tests[@]}")
[ ${#code[@]} -eq 0 ] || git checkout -q "$base" -- "${code[@]}"
[ ${#added[@]} -eq 0 ] || rm -f -- "${added[@]}"

echo "Running the PR's tests against the base code: ${tests[*]}"
out="$("$@" "${tests[@]}" 2>&1)"
status=$?
printf '%s\n' "$out"

if [ $status -eq 0 ]; then
  echo "::error::The PR's tests pass without the fix, so they do not prove it. Make them reproduce the bug."
  exit 1
fi
load_errors='Cannot find module|ERR_MODULE_NOT_FOUND|Failed to resolve import|does not provide an export named|is not exported from|SyntaxError|Test suite failed to run|has no exported member|\(0 , [[:alnum:]_$]+\.[[:alnum:]_$]+\) is not a function'
if grep -qE "$load_errors" <<< "$out"; then
  echo "::error::The tests failed to load against the base code (an import or syntax error), not on an assertion. Test behavior the base code already has, so the failure shows the bug."
  exit 1
fi
echo "Fail-first passed: the PR's tests fail without the fix."
