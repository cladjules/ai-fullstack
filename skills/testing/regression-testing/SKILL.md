---
name: regression-testing
description: Build layered regression coverage for bug fixes, refactors, releases, APIs, databases, UI, and performance. Use when preventing recurrence, defining regression suites, reviewing coverage, or creating release quality gates; use load-testing for capacity execution details.
---

# Regression Testing

Read the project's stack profile (`docs/stack.md`) before choosing tools. When it is missing or does not cover this area, run `project-setup` for that area rather than guessing.

## Goal

Prevent previously working behavior from silently breaking. Regression testing is not a separate final phase or one giant E2E suite; it is a maintained selection of tests and baselines across the cheapest reliable layer for each risk.

## Non-Negotiable Bug-Fix Rule

For every reproducible bug:

1. Add a test that fails for the reported scenario before or alongside the fix.
2. Put it at the lowest stable layer that proves the broken invariant.
3. Apply the fix and verify the new test passes for the right reason.
4. Add broader integration or E2E coverage only when the failure depended on boundaries the lower-level test cannot represent.

Do not accept a fix that changes only the implementation while leaving the failure unencoded. If automation is impossible, document the exact manual regression procedure, owner, and reason.

## Prove the Test Can Fail

A test or quality gate is only trustworthy if the cheapest wrong implementation fails it. Before trusting any new test, check or gate, run it against the states that must fail — not only the state that must pass:

- **The failing state must fail.** Run the test against the unfixed code (or temporarily revert the fix) and confirm it fails for the intended reason, not a setup error. A test that has never been seen red proves nothing.
- **The adversarial shortcut must fail.** Name the cheapest strategy that makes the test pass *without* performing the required behavior — a hard-coded return value, an empty/no-op handler, a stubbed response, an assertion that never evaluates the invariant — and confirm the test rejects it. If a shortcut passes, the test checks the shortcut, not the behavior.
- A genuinely correct but cheap solution is still valid: the target is behavior skipped, not effort. Only reject the shortcut that omits the invariant.
- Apply the same lens to a gate as to a test: a coverage threshold, lint rule, or performance budget that cannot be driven red by the regression it is meant to catch is decorative.

This is the test-side mirror of the empty/no-op controls a grader must survive.

## Trust The Tests

A passing suite proves the code does what the tests say. These checks show the tests say the right thing, and they run in CI, so none of them rests on the agent's word:

- **Fail-first, in CI.** On a `fix:` PR, CI runs the PR's new and changed tests against the base branch's code and expects them to fail, then against the PR's code and expects them to pass. The failure must be an assertion naming the bug, not a missing import: a test of a function the fix adds proves nothing here, so test the existing behavior instead. A sketch, to adapt to the project's runner:

  ```bash
  base="$(git merge-base origin/main HEAD)"
  tests="$(git diff --name-only --diff-filter=AM "$base" HEAD -- '*.test.*' '*.spec.*')"
  code="$(git diff --name-only --diff-filter=MD "$base" HEAD -- . ':!*.test.*' ':!*.spec.*')"
  added="$(git diff --name-only --diff-filter=A "$base" HEAD -- . ':!*.test.*' ':!*.spec.*')"
  [ -z "$code" ] || git checkout "$base" -- $code   # the base code, with the PR's tests
  [ -z "$added" ] || rm -f $added
  if npx vitest run $tests; then echo "::error::the new tests pass without the fix"; exit 1; fi
  ```

- **Weakened tests are flagged.** The most common way an agent makes a PR pass is to change the test. CI lists changes to existing tests: removed or edited assertions, a new `.skip`, `.only`, `.todo`, `xit`, or `test.fixme`, deleted test files, updated snapshots, and changed threshold config (coverage, performance budgets, k6 `thresholds`). It adds a `tests-changed` label and a comment listing them rather than failing, since a changed requirement can justify each one. The PR's Proof table gives the reason for each (see `pull-requests`), and `code-review` checks it.

  ```bash
  git diff -U0 "$base" HEAD -- '*.test.*' '*.spec.*' '**/__snapshots__/**' |
    grep -E '^-[^-].*(expect\(|assert|should)|^\+.*(\.(skip|only|todo|fixme)\(|[^A-Za-z_](xit|xdescribe)\()'
  git diff --name-only --diff-filter=D "$base" HEAD -- '*.test.*' '*.spec.*'
  ```

- **Mutation testing on the changed files.** Coverage shows a line ran, not that a test would notice it breaking. A mutation tool (StrykerJS for TypeScript) changes the code one small way at a time, such as a flipped condition, a removed call, or a different constant, and reruns the tests. A change no test notices (a surviving mutant) marks a line nothing really checks. Run it on the PR's changed source files only (`npx stryker run --incremental --mutate <files>`), list the survivors in the Proof table, and treat them as review input, not a gate, until the project sets a score. `project-setup` offers it.
- **Tests come from the requirement.** Write the tests from the acceptance criteria before the code, and leave them alone while implementing: a test edited to match the code checks the code, not the requirement. When the requirement turns out wrong, change the test in its own commit and say why in the PR. When the runtime allows, write them in a separate pass that sees only the criteria, so they do not share the implementation's blind spots.
- **Escapes grade the tests.** A bug that ships in code a test covered means that test checked the wrong thing. Put the regression test next to the one that missed, and `../../reviews/review-eval/SKILL.md` counts it.

## Regression Layers

| Risk | Preferred coverage |
| --- | --- |
| Pure business logic | Fast Vitest/Jest unit or property tests with boundaries and historical failing inputs. |
| Server Actions, APIs, providers | Integration and contract tests for validation, auth, responses, retries, and sanitized failures. |
| Database/query behavior | Repository/integration tests with realistic schema, cardinality, transactions, and query-count assertions where useful. |
| User journeys | Focused Playwright tests for critical paths and cross-boundary behavior. |
| Visual/layout behavior | Playwright screenshot or component visual baselines in a pinned browser/OS/font environment. |
| Accessibility behavior | Checks inside each journey's E2E spec (axe, keyboard, zoom, reduced motion; see `e2e-testing`); the screen-reader audit stays manual (see `coding`'s accessibility reference). |
| Schema/migrations/backfills | Forward/backward compatibility, mixed-version deploy, idempotent resume, reconciliation, and rollback tests. |
| Performance/capacity | Stable k6 smoke/baseline scenarios with SLO thresholds and trend comparison; use the load-testing skill for full runs. |
| Permissions/security | Role/tenant isolation matrices tested directly at the server boundary and through selected E2E flows. |

Coverage percentage is not regression confidence. Prioritize invariants, boundaries, historical failures, high-change modules, and high-impact flows.

## Change-Impact Workflow

For each change:

1. Map changed behavior, callers, data contracts, schema, cache/invalidation, jobs, external events, UI states, and deployment order.
2. Identify what previously worked and could now regress, including neighboring behavior outside the edited file.
3. Select the smallest deterministic tests that cover each invariant.
4. Add or update contract, visual, data, or performance baselines only where outputs are intentionally stable.
5. Run targeted tests first, then the appropriate broader suite based on blast radius.
6. Record untested risks and why they cannot be automated yet.

For refactors, pin observable behavior before changing structure. For new features, include regression coverage for existing paths that share the modified code or data model.

## Snapshot and Baseline Discipline

- Treat snapshot changes as product changes that require review. Never fix a failing regression job by blindly updating all snapshots or performance baselines.
- Keep visual runs deterministic: pin browser, OS/container, viewport, fonts, timezone, locale, animations, and volatile content.
- Prefer focused semantic assertions over large snapshots. Mask or stabilize timestamps, random ids, ads, and other intentional variability.
- Version performance baselines when workload, environment, infrastructure, schema, or dataset changes; do not compare unlike runs.
- Store the reason for an approved baseline change in the PR or release record.

## Performance Regressions

Use both:

- **Absolute gates** tied to SLOs, such as maximum error rate or p95 journey latency.
- **Relative comparison** against a stable baseline for throughput, latency percentiles, resource use, query count, cache hit rate, or queue lag.

Control the environment and workload, warm up consistently, and repeat runs when variance is meaningful. Small differences in a noisy shared environment should warn and collect evidence before blocking a release. A result that is faster but incorrect is still a regression.

## CI and Release Suite

- **On every PR:** changed-area unit/integration tests, historical bug tests, API contracts, and the checks in Trust The Tests (fail-first on `fix:` PRs, the weakened-test flag, mutation testing when the project uses it). The E2E suite and load tests do not run per PR. A PR's own new or changed journey specs are proven before merge against staging, through the manual suite (see `e2e-testing`).
- **Post-merge:** full deterministic unit/integration suite, and visual regression for affected surfaces.
- **Daily (scheduled):** the small `@daily` subset (see Daily And Manual Suites below) of the E2E specs, with their accessibility checks, and of the load scenarios at the smoke profile, plus longer-running data/job checks. Run it as a scheduled GitHub Actions or Jenkins job, and notify someone when it fails; a daily run that fails silently is not a gate.
- **Manual (on demand):** every E2E spec and every load scenario at full depth, load at the profile chosen when it starts, plus cross-browser and role matrices. Run it before a launch, a big change to a hot path, or an expected traffic event.
- **Pre-release:** migration/backfill rehearsal, rollback/mixed-version checks, and the manual suite when the release changes a user journey or a hot path.

Tag or group suites by feature/risk so CI can select tests from the diff without making the full suite the only safety net. Keep a small blocking critical-path suite even when test selection is used.

## Daily And Manual Suites

Every feature with a user journey ships its tests in the same PR (see `coding`): an E2E spec with its accessibility checks (`e2e-testing`) and a load scenario (`load-testing`). The manual suite runs all of them. The daily runs a small subset that the agent picks; nobody chooses by hand.

**Score each journey** from what the code and its history show:

| Signal | Points | How to detect it |
| --- | --- | --- |
| Moves money or value (a payment, purchase, transfer, payout, or signed transaction) | 3 | The journey's code calls payment, wallet-signing, or transfer code |
| Sign-in or account access | 3 | The journey goes through the auth flow |
| Entry page (home, the main listing, the top navigation) | 2 | Route and navigation files |
| Changed in the last 30 days | 1 | `git log` on the journey's files |
| A `fix:` commit in the last 90 days | 1 | `git log --grep '^fix'` on the same files |

**Fill the daily in score order** until its time budget is spent: about 10 minutes for the browser specs, measured from the last run's report, and one load run of a few minutes for the smoke scenarios. Ties go to the shorter test. A journey in the daily brings exactly its E2E happy path, with that path's accessibility checks, and its load scenario at the smoke profile. Failure paths, edge cases, and lower-scored journeys run only in the manual suite.

**Never in the daily, whatever the score,** unless the stack profile's E2E tests row says the project allows it:

- **A test or load scenario that signs up a new account.** Each sign-up is a new user at the auth provider, and many bill per monthly active user or cap them, so a daily run that signs up adds users every day. The daily signs in only with the fixed test accounts (`project-setup`, Test accounts).
- **One that moves money or value** (a payment, purchase, transfer, or payout, even on a test network). It spends a funded account that a person tops up.
- **One that makes a one-time change to a fixed account** (accepting an invite, a first-time choice, a new role). It passes once and fails every run after. A daily test may change a fixed account only in a way the next run can repeat, such as saving a setting.

These run in the manual suite. The score still ranks them there, and a high-scoring journey keeps a place in the daily through its repeatable path with a fixed account: the returning sign-in, the page that shows what was bought.

**Mark it in the code:**

- **Playwright** (1.42 or later; older versions put `@daily` in the test title): `test("shows the collection", { tag: "@daily" }, async ({ page }) => { … })`. The daily runs `npx playwright test --grep @daily`; the manual suite runs `npx playwright test`.
- **k6:** each scenario in the scenario list declares `daily: true` or not. With `SUITE=daily` the script runs only the daily scenarios at the smoke profile; otherwise it runs all of them at the chosen profile.

**Keep it current:**

- The agent scores the journey when it writes its tests in the feature PR, and tags them when they make the cut.
- The monthly `maintenance` pass re-scores every journey, since recent changes and fixes shift the scores, and opens a PR moving the tags when the subset changes.
- Code review checks that the tests exist, that the tags match the scores, and that no `@daily` test signs up, moves money, or makes a one-time change.

## Flake Policy

- Treat flakes as defects in test isolation, product concurrency, or environment stability.
- Capture traces, screenshots, logs, seed/run ids, and timing needed to diagnose them.
- Do not hide flakes with unlimited retries. A small retry count may collect evidence, but the original failure remains visible.
- Quarantine only with an owner, issue, reason, and expiry; keep quarantined tests running non-blocking until fixed.
- Use unique test data, controlled clocks/randomness, deterministic cleanup, and explicit readiness checks instead of sleeps.

## When The Daily Run Fails

The daily scheduled run notifies an owner, in the job-reports channel the stack profile names. The notification names the failing tests with the first line of each error, the first step, and the run link, never only that the run failed (see `../../operations/monitoring/references/alerting.md`, Scheduled-Job Notifications). Triage it the same day:

- **Real regression:** treat it as a bug. Fix it, and add a lower-layer regression test where one can reproduce it. Find the PR that caused it among those merged since the last green run (`git bisect` when several could have) and name it in the fix (`Introduced by: #N`, see `../../reviews/pull-requests`, PR Body).
- **Flaky spec:** follow the Flake Policy above. Fix it or quarantine it with an owner, an issue and an expiry.
- **Environment problem:** fix the environment (data, credentials, a dependency outage) and note it.
- A run that stays red without an owner is treated as a failing gate, not as noise.

## Regression Plan Output

Provide:

- Changed surface and protected invariants.
- Historical failure or regression risk.
- Test layer, scenario, fixtures/data, and expected result.
- Execution tier: PR, post-merge, daily, manual, or pre-release.
- Baseline/snapshot ownership and update rules.
- Known gaps, flake risks, and release-blocking criteria.
