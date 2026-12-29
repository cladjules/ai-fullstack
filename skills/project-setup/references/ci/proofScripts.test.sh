#!/usr/bin/env bash
# Tests for failFirst.sh and testsChanged.sh on throwaway git repositories. The "test runner" is bash, so
# nothing needs installing. Usage: bash skills/project-setup/references/ci/proofScripts.test.sh
set -u
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
fixture="$(mktemp -d)"
trap 'rm -rf "$fixture"' EXIT

total=0
failed=0
# expect <label> <got exit> <want exit> <output> <must contain> [must not contain]
expect() {
  total=$((total + 1))
  if [ "$2" != "$3" ] || [[ $4 != *"$5"* ]] || { [ -n "${6:-}" ] && [[ $4 == *"$6"* ]]; }; then
    failed=$((failed + 1))
    printf 'FAIL %s: exit %s (wanted %s), wanted "%s"%s\n%s\n' "$1" "$2" "$3" "$5" "${6:+ and not \"$6\"}" "$4"
  fi
}
gg() { git -c user.name=t -c user.email=t@example.com "$@"; }

# new_repo <name>: a base commit with a buggy total() and a passing test, then a branch "pr".
new_repo() {
  repo="$fixture/$1"
  mkdir -p "$repo/src" "$repo/src/__snapshots__"
  cd "$repo" || exit 1
  git init -q -b main .
  printf 'total() { echo 9; }\n' > src/cart.sh
  printf 'source src/cart.sh; [ "$(total)" = 9 ] || { echo "expected 9"; exit 1; }\nexpect_ok=1\n' > src/cart.test.sh
  printf 'it("totals", () => { expect(total()).toBe(9) })\n' > src/old.spec.ts
  printf 'exports[`x`] = 1\n' > src/__snapshots__/cart.snap
  printf 'export default { coverage: { thresholds: { lines: 90 } } }\n' > vitest.config.ts
  printf '# Docs\n' > README.md
  gg add -A
  gg commit -qm base
  git checkout -q -b pr
}
run_ff() { local out code; out="$(PR_BODY="${PR_BODY:-}" bash "$here/failFirst.sh" main -- "$@" 2>&1)"; code=$?; printf '%s\n%s' "$code" "$out"; }

# A real fix with a test that reproduces the bug: fails at base on the assertion.
new_repo good
printf 'total() { echo 10; }\n' > src/cart.sh
printf 'helper() { :; }\n' > src/new.sh
printf 'source src/cart.sh; [ "$(total)" = 10 ] || { echo "assertion: expected 10, got $(total)"; exit 1; }\n' > src/cart.test.sh
gg add -A; gg commit -qm 'fix: total'
r="$(run_ff bash)"; expect 'reproducing test fails at base' "${r%%$'\n'*}" 0 "$r" 'assertion: expected 10, got 9'
expect 'base code restored, added files removed' "$( [ -e src/new.sh ] && echo 1 || echo 0)" 0 "$(cat src/cart.sh)" 'echo 9'

# A test that passes without the fix proves nothing.
new_repo weak
printf 'total() { echo 9; }\n# refactor\n' > src/cart.sh
printf 'source src/cart.sh; [ -n "$(total)" ] || exit 1\n' > src/cart.test.sh
gg add -A; gg commit -qm 'fix: total'
r="$(run_ff bash)"; expect 'test passing at base is rejected' "${r%%$'\n'*}" 1 "$r" 'pass without the fix'

# A failure to load (here: a missing module message) is not an assertion.
new_repo load
printf 'total() { echo 10; }\n' > src/cart.sh
printf 'echo "Error: Cannot find module ./discount"; exit 1\n' > src/cart.test.sh
gg add -A; gg commit -qm 'fix: total'
r="$(run_ff bash)"; expect 'load error is rejected' "${r%%$'\n'*}" 1 "$r" 'failed to load'

# Jest (ts-jest) reports a suite that does not compile against the base code as "Test suite failed to run".
new_repo jestload
printf 'total() { echo 10; }\n' > src/cart.sh
printf '%s\n' 'echo "  ● Test suite failed to run"' 'echo "    error TS2305: Module has no exported member discount."' 'exit 1' > src/cart.test.sh
gg add -A; gg commit -qm 'fix: total'
r="$(run_ff bash)"; expect 'jest suite that fails to compile is rejected' "${r%%$'\n'*}" 1 "$r" 'failed to load'

# Transpiled without type checks, a missing named import fails at the call: "(0 , mod_1.name) is not a function".
new_repo missingexport
printf 'total() { echo 10; }\n' > src/cart.sh
printf '%s\n' 'echo "    TypeError: (0 , math_1.sum) is not a function"' 'exit 1' > src/cart.test.sh
gg add -A; gg commit -qm 'fix: total'
r="$(run_ff bash)"; expect 'call to a missing import is rejected' "${r%%$'\n'*}" 1 "$r" 'failed to load'

# A real TypeError from the bug itself is still an assertion-level failure.
new_repo realtypeerror
printf 'total() { echo 10; }\n' > src/cart.sh
printf '%s\n' 'echo "    TypeError: cart.items is not a function"' 'exit 1' > src/cart.test.sh
gg add -A; gg commit -qm 'fix: total'
r="$(run_ff bash)"; expect 'other TypeErrors still count as the bug' "${r%%$'\n'*}" 0 "$r" 'Fail-first passed'

# A fix with no test fails, unless the PR says why none is possible.
new_repo notest
printf 'total() { echo 10; }\n' > src/cart.sh
gg add -A; gg commit -qm 'fix: total'
r="$(run_ff bash)"; expect 'fix without a test is rejected' "${r%%$'\n'*}" 1 "$r" 'adds or changes no test'
r="$(PR_BODY=$'Summary\nTests: not needed - a copy change only' run_ff bash)"
expect 'Tests: not needed is accepted' "${r%%$'\n'*}" 0 "$r" 'a copy change only'

# testsChanged: removed assertion, new skip, deleted test, snapshot, threshold; not docs or unrelated code.
new_repo changed
printf 'it.skip("totals", () => { })\nfunction f() { process.exit(1) }\n' > src/old.spec.ts
git rm -q src/cart.test.sh
printf 'exports[`x`] = 2\n' > src/__snapshots__/cart.snap
printf 'export default { coverage: { thresholds: { lines: 70 } } }\n' > vitest.config.ts
printf '# Docs\nThe threshold is 90.\n' > README.md
gg add -A; gg commit -qm 'feat: change'
out="$(bash "$here/testsChanged.sh" main 2>&1)"; code=$?
expect 'marker for the PR comment' "$code" 0 "$out" '<!-- tests-changed -->'
expect 'removed assertion' "$code" 0 "$out" "\`src/old.spec.ts\`: removed or edited \`it(\"totals\", () => { expect(total()).toBe(9) })\`"
expect 'added skip' "$code" 0 "$out" "\`src/old.spec.ts\`: added \`it.skip("
expect 'process.exit is not xit' "$code" 0 "$out" 'Changes' 'process.exit'
expect 'deleted test' "$code" 0 "$out" '`src/cart.test.sh`' 'cart.test.sh`: added'
expect 'snapshot' "$code" 0 "$out" '`src/__snapshots__/cart.snap`: snapshot updated or removed'
expect 'threshold' "$code" 0 "$out" '`vitest.config.ts`: threshold changed' 'README.md'

# Nothing to read: no output.
new_repo clean
printf 'it("more", () => { expect(1).toBe(1) })\n' > src/more.spec.ts
gg add -A; gg commit -qm 'feat: more tests'
out="$(bash "$here/testsChanged.sh" main 2>&1)"; code=$?
total=$((total + 1))
[ $code -eq 0 ] && [ -z "$out" ] || { failed=$((failed + 1)); printf 'FAIL clean PR: exit %s, output:\n%s\n' "$code" "$out"; }

# prScreenshotRoutes.sh: the PR's listed routes first, then the pages its changed files define. Route groups and
# slots are dropped, a dynamic page with no example and API routes are skipped, and only plain routes pass.
shots="$fixture/shots"
mkdir -p "$shots"
printf '%s\n' 'app/(shop)/catalog/page.tsx' 'app/products/[slug]/page.tsx' 'src/app/page.tsx' 'components/ProductCard.tsx' \
  'pages/api/health.ts' 'pages/blog/index.tsx' 'app/@modal/settings/page.tsx' 'app/checkout/page.tsx' > "$shots/changed.txt"
printf '%s\n' '## Summary' '- /not-this-one' '## Screenshots' '- `/products/blue-mug` the new product page' '- /checkout' \
  '- /x;rm -rf /' '- `/a b`' '* /faq?tab=shipping' '## Proof' '- /nor-this' > "$shots/body.md"
out="$(bash "$here/prScreenshotRoutes.sh" "$shots/changed.txt" "$shots/body.md" 2>&1)"; code=$?
want="$(printf '%s\n' /products/blue-mug /checkout '/faq?tab=shipping' /catalog / /blog /settings)"
total=$((total + 1))
[ $code -eq 0 ] && [ "$out" = "$want" ] || { failed=$((failed + 1)); printf 'FAIL screenshot routes: exit %s, got:\n%s\nwanted:\n%s\n' "$code" "$out" "$want"; }

# At most 8 routes; none at all for a PR that changes no page and lists none.
for i in 1 2 3 4 5 6 7 8 9 10; do printf 'app/p%s/page.tsx\n' "$i"; done > "$shots/many.txt"
: > "$shots/empty.md"
out="$(bash "$here/prScreenshotRoutes.sh" "$shots/many.txt" "$shots/empty.md" | wc -l | tr -d ' ')"
total=$((total + 1))
[ "$out" = 8 ] || { failed=$((failed + 1)); printf 'FAIL screenshot routes cap: %s routes\n' "$out"; }
printf 'components/Card.tsx\n' > "$shots/none.txt"
out="$(bash "$here/prScreenshotRoutes.sh" "$shots/none.txt" "$shots/empty.md")"
total=$((total + 1))
[ -z "$out" ] || { failed=$((failed + 1)); printf 'FAIL screenshot routes, no page: got %s\n' "$out"; }

# prBody.sh: the Proof table and the metric decision on a change to behavior, `Introduced by:` on a fix, the
# footer on an agent PR. Warn mode reports and passes; enforce fails.
good_body='## Summary
- Adds the order list.

## Proof
| Claim | Proof | Kind |
| --- | --- | --- |
| The list is paginated | `orders.test.ts` in the CI run | CI check |
| The empty state reads well | none | Check by hand |

## Monitoring
- none: the list reads one indexed query; `orders.list` errors already page.

## Testing
- `npm test`: passed.

Agent: Claude Code · Model: claude-opus-5-5 · Skills: ai-fullstack 0.5.20 · Session: abc · Task: card'
run_body() { # run_body <title> <labels> <files> <body> [mode]
  local out code
  out="$(PR_TITLE="$1" PR_LABELS="$2" CHANGED_FILES="$3" PR_BODY="$4" PR_BODY_CHECK="${5:-enforce}" bash "$here/prBody.sh" 2>&1)"
  code=$?
  printf '%s\n%s' "$code" "$out"
}
code_files="$(printf 'app/orders/page.tsx\nREADME.md')"
r="$(run_body 'feat: Order list' agent "$code_files" "$good_body")"; expect 'complete body passes' "${r%%$'\n'*}" 0 "$r" 'carries what'
r="$(run_body 'docs: Fix a typo' agent "$(printf 'README.md\ndocs/setup.md')" "Fixes a typo.

Agent: Claude Code · Model: m · Skills: s · Task: chat")"; expect 'documentation needs no Proof' "${r%%$'\n'*}" 0 "$r" 'carries what'
r="$(run_body 'feat: Order list' '' "$code_files" "${good_body/\#\# Proof/## Notes}")"; expect 'missing Proof fails' "${r%%$'\n'*}" 1 "$r" 'No `## Proof` table'
r="$(run_body 'feat: Order list' '' "$code_files" "${good_body/Check by hand/Trust me}")"; expect 'unknown Kind fails' "${r%%$'\n'*}" 1 "$r" 'Kind is "Trust me"'
r="$(run_body 'feat: Order list' '' "$code_files" "${good_body/| Kind |/| Type |}")"; expect 'no Kind column fails' "${r%%$'\n'*}" 1 "$r" 'needs a Kind column'
r="$(run_body 'feat: Order list' '' "$code_files" "${good_body/- none: the list*page./- TBD}")"; expect 'no metric decision fails' "${r%%$'\n'*}" 1 "$r" 'No metric decision'
r="$(run_body 'feat: Order list' '' "$code_files" "${good_body/- none: the list*page./- new metric orders.list_ms, panel and alert added (log line)}")"; expect 'a new metric counts' "${r%%$'\n'*}" 0 "$r" 'carries what'
r="$(run_body 'fix: Empty cart total' '' "$code_files" "$good_body")"; expect 'fix without Introduced by fails' "${r%%$'\n'*}" 1 "$r" 'Introduced by: #N'
r="$(run_body 'fix(cart): Empty cart total' '' "$code_files" "Introduced by: #41
$good_body")"; expect 'fix with Introduced by passes' "${r%%$'\n'*}" 0 "$r" 'carries what'
r="$(run_body 'fix: Empty cart total' '' "$code_files" "Introduced by: unknown (predates pull requests)
$good_body")"; expect 'unknown origin with a reason passes' "${r%%$'\n'*}" 0 "$r" 'carries what'
r="$(run_body 'feat: Order list' agent "$code_files" "${good_body%%Agent:*}")"; expect 'agent PR without footer fails' "${r%%$'\n'*}" 1 "$r" 'ends with the footer'
r="$(run_body 'feat: Order list' '' "$code_files" "${good_body%%Agent:*}")"; expect 'a person PR needs no footer' "${r%%$'\n'*}" 0 "$r" 'carries what'
r="$(run_body 'feat: Order list' agent '' 'No sections at all.')"; expect 'no file list counts as behavior' "${r%%$'\n'*}" 1 "$r" 'No `## Proof` table'
r="$(run_body 'chore: Bump the version' agent 'package.json' "Proof: not needed - only the version changes.

Agent: Claude Code · Model: m · Skills: s · Task: chat")"; expect 'Proof: not needed with a reason passes' "${r%%$'\n'*}" 0 "$r" 'carries what'
r="$(run_body 'chore: Bump the version' '' 'package.json' 'Proof: not needed')"; expect 'Proof: not needed without a reason fails' "${r%%$'\n'*}" 1 "$r" 'No `## Proof` table'
r="$(run_body 'feat: Order list' '' "$code_files" 'Nothing.' warn)"; expect 'warn mode passes and warns' "${r%%$'\n'*}" 0 "$r" '::warning title=PR description::'
r="$(run_body 'feat: Order list' '' "$code_files" "$(printf '%s' "$good_body" | sed 's/$/\r/')")"; expect 'Windows line endings pass' "${r%%$'\n'*}" 0 "$r" 'carries what'

# prWalkthrough.sh: the changed E2E specs, then a GIF and a line per recorded test in one comment.
walk="$fixture/walk"
mkdir -p "$walk/bin"
printf 'e2e/orders.spec.ts\ntests/e2e/login.test.ts\ne2e/helpers/axe.ts\nsrc/orders.ts\napp/e2e.md\n' > "$walk/changed.txt"
out="$(bash "$here/prWalkthrough.sh" specs "$walk/changed.txt")"
total=$((total + 1))
[ "$out" = "$(printf 'e2e/orders.spec.ts\ntests/e2e/login.test.ts')" ] || { failed=$((failed + 1)); printf 'FAIL walkthrough specs: got\n%s\n' "$out"; }
# A fake ffmpeg writes its last argument, the GIF.
printf '#!/usr/bin/env bash\nfor last; do :; done\necho gif > "$last"\n' > "$walk/bin/ffmpeg"
chmod +x "$walk/bin/ffmpeg"
: > "$walk/v1.webm"
printf '%s' '{"suites":[{"title":"orders.spec.ts","file":"e2e/orders.spec.ts","specs":[],"suites":[{"title":"Orders","specs":[
  {"title":"lists orders newest first","file":"e2e/orders.spec.ts","tests":[{"status":"expected","results":[{"attachments":[{"name":"video","path":"VIDEO"}]}]}]},
  {"title":"shows the empty state","file":"e2e/orders.spec.ts","tests":[{"status":"unexpected","results":[{"attachments":[]}]}]}]}]}]}' |
  sed "s#VIDEO#$walk/v1.webm#" > "$walk/report.json"
r="$(PATH="$walk/bin:$PATH" bash "$here/prWalkthrough.sh" comment "$walk/report.json" "$walk/out" https://example.com/shots 2>&1)"
code=$?
c="$(cat "$walk/out/comment.md" 2>/dev/null)"
expect 'walkthrough counts what it recorded' "$code" 0 "$r" 'Recorded 1 of 2 tests'
expect 'walkthrough comment is marked' 0 0 "$c" '<!-- pr-walkthrough -->'
expect 'a passing test with its describe block' 0 0 "$c" '#### ✅ Orders › lists orders newest first'
expect 'its GIF is shown from the image base' 0 0 "$c" '![Orders › lists orders newest first](https://example.com/shots/walk-1.gif?raw=true)'
expect 'a failing test without a video' 0 0 "$c" "$(printf '#### ❌ Orders › shows the empty state\n\n`e2e/orders.spec.ts`\n\nNo video was recorded')"
total=$((total + 1))
[ -f "$walk/out/walk-1.gif" ] || { failed=$((failed + 1)); echo 'FAIL walkthrough GIF file'; }
printf '{"suites":[]}' > "$walk/empty.json"
PATH="$walk/bin:$PATH" bash "$here/prWalkthrough.sh" comment "$walk/empty.json" "$walk/out2" https://example.com/shots > /dev/null
expect 'no @daily test says so' 0 0 "$(cat "$walk/out2/comment.md")" 'No `@daily` test ran'

printf '%d/%d proof script cases passed\n' "$((total - failed))" "$total"
[ $failed -eq 0 ]
