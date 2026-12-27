---
name: project-audit
description: Audit an existing project end to end and report what it does wrong and what it is missing — bad practices in the code (authorization, input validation, injection, secrets, error leaks, logging, abuse limits, data access, money handling, types, tests), vulnerable and stale dependencies, secrets in the code and its git history, and the setup a production project needs but lacks (CI gates, branch protection, secret and dependency scanning, monitoring and alarms, backups, firewall, docs). Reads the whole codebase, not a diff, runs only read-only checks and scanners, ranks every finding with its evidence in one report, and fixes nothing until the user picks what to fix, then fixes it in pull requests. Use when inheriting or onboarding an existing codebase, before a launch or a security review, after a breach, quarterly, or when the user asks what bad practices a project has or what it is missing; use code-review for one change, infra-review for availability and recovery in depth, and dependency-triage to act on dependency alerts.
---

# Project Audit

Read the project's stack profile (`docs/stack.md`) when it exists. Unlike the other skills, a missing profile does not stop an audit: an audit is often the first thing run on an inherited project. Detect the stack from the repository instead (`project-setup`, Plan Mode step 2), say what was detected, and offer `project-setup` at the end to record it. Load `references/checks.md` for the per-area checks and the sweeps.

## Goal

Answer two questions about a project that already exists: what is it doing wrong, and what is it missing. An audit is done when every area in the summary has a status backed by evidence, every finding is ranked and points at a `file:line` or the command that shows it, the coverage says which parts were read in full and which were only swept, and the user has a short list of fixes to choose from.

## Non-Negotiable Rules

1. **Read-only.** The audit changes no code, setting, account, or data. It runs the type check, the linter in check mode (never `--fix`), the unit tests only when they need no outside service, and scanners that only read. Fixes come after the report, in pull requests, for the findings the user picks.
2. **Never read a secret.** Env files stay closed (the guardrails deny them). Which variables exist comes from `.env.example` and the code's references. A secret found by a scanner or a sweep is reported by file, line, commit, and kind, never by value, and is exposed from that moment (`../../coding/skills/secrets.md`, If A Secret May Have Been Exposed): tell the user at once, before the rest of the report, and ask them to rotate it.
3. **Evidence on every finding:** a `file:line`, or the command and the line of its output. A suspicion without evidence goes under Unknowns, with the check that would settle it.
4. **A finding is reachable.** Check each one against a real path: a public route, a signed-in user, a second account, a webhook, a job. Code that is dead, test-only, or behind a check that already holds is not a finding. A scanner hit is a lead until the code is read.
5. **Install nothing without asking.** Use the scanners already installed or configured. Offer the missing ones once, with the exact command, and fall back to what needs no install (`npm audit` reads only the lockfile; a `git grep` sweep needs nothing). `npx` downloads a package, so it counts as an install.
6. **Accounts are read-only and opt-in.** GitHub settings are read with `gh` read calls. The host, cloud, and error tracker are read only when the user agrees, with list, get, and describe calls that select only the fields a check needs (`infra-review`, Non-Negotiable Review Rules), after naming the account back. Live URLs get one plain `GET` each, to read the response headers. Anything that attacks the running app (fuzzing, login attempts, load) is a separate, authorized activity.
7. **The report stays private while it holds an open exploit.** Show it in the conversation. Write it to a file only when the user asks, in a git-ignored path or outside the repository, and never into a public repository, issue, pull request, or chat channel while a P0 or P1 security finding is unfixed. On a public repository, a security fix PR says what it hardens, not how to exploit the old code.
8. **No style wishlist.** Report what can cause a breach, data loss, a wrong result, an outage, a cost spike, or what makes the next change unsafe. Formatting, naming taste, and refactors with no failure mode are out. The project's own written rules (its `AGENTS.md`, lint config) count: breaking one is a finding, P3 unless it causes harm.

## Scope First

Ask in one message, filled in from what was detected, and go ahead with the defaults when the user skips a question:

```markdown
### Audit scope (skip any; the default applies)
1. Code: the default branch at its latest commit (default), or another branch? In a monorepo: every package (default), apps first.
2. GitHub settings, read-only through `gh`: yes (default) or no?
3. Host, cloud, and error tracker, read-only (detected: Vercel, Sentry): which may I read? Default: none until you say.
4. Live URLs for a header check, one GET each (detected: https://example.com): confirm, or none.
5. What matters most (detected: card payments, sign-in, personal data): these paths are read in full.
6. Depth: standard (one pass) or deep (three passes on different models)? Default: deep when the project moves money, signs people in, or stores personal data.
```

## Workflow

1. **Scope** (above).
2. **Detect the stack** (`project-setup`, Plan Mode step 2): languages, frameworks, package manager and lockfiles, database and ORM, hosting and cloud config, IaC, CI, test tools, scanners, the update bot, auth, payment, email, and chain packages, `.env.example`, docs, and the project's `AGENTS.md`. With a profile, read it too and note where the repository disagrees.
3. **Map the surfaces** before judging anything (`references/checks.md`, Map The Surfaces): every entry point with its caller and its auth, the data stores and what they hold, the outside providers, and the user journeys. This map is the audit's coverage: every finding hangs off a row, and a row nobody read is reported as not read.
4. **Run the automated checks** (below), and keep each tool's result and counts.
5. **Read the code by area** with `references/checks.md`. Read in full every entry point that touches money, authentication, authorization, or personal data, and every route a platform or provider calls. Sweep the rest with the reference's patterns and read every hit. Load the `../../coding/skills/` files the stack needs: `performance.md` whenever there is a database, and `typescript.md`, `react-nextjs.md`, `drizzle-orm.md`, `accessibility.md`, and `secrets.md` as they apply.
6. **Check what is missing** (Setup And Operations, below).
7. **Verify and merge.** Confirm each finding is reachable (rule 4). Merge findings with one root cause: twenty routes with no rate limit is one finding that lists the twenty, ranked by the worst of them. Rank (Severity).
8. **Report** (Output Format).
9. **Offer the fixes** (After The Report).

## Depth: One Pass Or Three

A standard audit is one pass by the agent running the skill. A deep audit runs three passes, each over the whole repository and every area, with `code-review`'s Multi-Reviewer Dispatch and its Agents and Models for the Passes (one model per pass, most different first, only the agents the AI agents row allows):

| Pass | Deep-dive focus |
| --- | --- |
| **A — Correctness and data integrity** | money handling, races between a check and a write, idempotency of webhooks and retries, transactions, migrations |
| **B — Security** | a threat model of the whole project, built from the surfaces map with `code-review`'s Adversarial Threat-Model Pass, then authorization, injection, secrets, and abuse, route by route |
| **C — Data access, tests, and operations** | query shape and indexes, caching and polling, test trust, monitoring, and the setup gaps |

Each pass gets the surfaces map, the automated results, `references/checks.md`, and the instruction from `code-review` ("Be thorough and critical..."). On a large repository, split the work by package as well, so no pass only skims. Merge the passes with `code-review`'s Synthesis and Convergence, and record each pass's agent and model in the report's scope.

## Automated Checks

Run what the project already has first. A check that could not run is reported as not run, never as clean.

| Check | Use | When it is missing |
| --- | --- | --- |
| Types | The project's type check (`tsc --noEmit`, or its script) | A gap: no type check |
| Lint | The project's lint script, check mode only | A gap: no linter |
| Unit tests | The project's unit test script, when it runs without a database, network, or secret; record passed, failed, skipped, and time | List how they would run, and why they did not |
| Secrets in git history | Gitleaks (`gitleaks git --redact .`) or TruffleHog, already installed | Offer to install; meanwhile sweep the working tree (`references/checks.md`, Secrets) and say history was not scanned |
| Dependencies | `dependency-triage`'s sources, in its order (Dependabot alerts, OSV-Scanner, the package manager's audit), and its reachability judgment for each high or critical finding | Report the scan as not running |
| Code scan | GitHub code scanning alerts when they are on (`gh api "repos/{owner}/{repo}/code-scanning/alerts?state=open"`), else Semgrep when installed (`semgrep scan --config p/default --metrics=off`) | Offer Semgrep; meanwhile rely on the sweeps |
| Unused code and dependencies | knip, when installed | Offer it; meanwhile compare `package.json` with the imports |
| Outdated packages | `npm outdated` (or the ecosystem's equivalent) | — |
| IaC and containers | Trivy or Checkov, when installed | Leave it to `infra-review` |
| Response headers | One `GET` per live URL (`curl -sS -o /dev/null -D - <url>`): HSTS, CSP, `X-Content-Type-Options`, frame ancestors, `Referrer-Policy`, cookie flags, a leaked server or framework version | Unverifiable without a URL |

Never run E2E or load tests, migrations, seeds, or any script that writes to a shared database, sends a message, or calls a paid API.

## Setup And Operations

What the project is missing is judged from what it does, not from a generic list.

- **With a profile:** run `project-setup`'s Check Mode steps 1 to 4 (re-detect, verify every row, report the gap table) and stop there. Its questions and its fixes wait for After The Report.
- **Without a profile:** take the needs the code shows (it signs people in, it charges cards, it has a database, it has public pages, it calls an RPC provider) through `project-setup`'s From Description To Needs table, and check each need against the repository and the GitHub settings: present, missing, or unverifiable. `references/checks.md`, Setup And Operations, lists the checks that apply to every project that runs in production.

A missing control is a gap, ranked by what it would have caught here: no secret scanning on a repository with a key in its history is worse than no secret scanning on a clean one.

## Hand-Offs, Not Duplicates

The audit runs each owning skill's quick checks and names its deep pass as a follow-up. It never redoes that work at full depth.

| Area | In the audit | Deep pass |
| --- | --- | --- |
| Dependencies | The scan, and reachability of each high or critical finding | `dependency-triage` opens the fix or acceptance PR |
| Infrastructure | `infra-review`'s Edge and Exposure, and whether backups and restores exist, from IaC and config | `infra-review` |
| Database | Query shape, N+1 and unbounded reads in code; indexes against the schema's filters and joins | `maintenance`, with real statistics |
| Monitoring | Which failure paths have no signal, no alarm, or no error tracking | `monitoring` |
| Production errors | When the error tracker is connected: how many open errors, and the worst | `error-triage` |
| Tests | Journeys with no E2E spec or load scenario; money and auth paths with no test; hollow tests | `e2e-testing`, `load-testing`, `regression-testing` |
| Accessibility | The static sweep, and whether the E2E specs run axe | The manual audit in `../../coding/skills/accessibility.md` |
| Smart contracts | Whether an audit, invariant tests, and Slither exist | `solidity-audit` |
| Setup | The gap table | `project-setup` scaffolds what the user approves and records the profile |

## Severity

The same levels as `code-review`, so findings carry into fix PRs and reviews unchanged. `infra-review`'s levels map onto them: Critical is P0, High P1, Medium P2, Low P3.

| Level | Meaning in an audit | Examples |
| --- | --- | --- |
| P0 | Exploitable now, or losing data now | A secret in the repository or its history; a route anyone can call that reads or changes another user's data or money; injection from a reachable input; a payment webhook that accepts unsigned requests; no restorable backup of the main data store |
| P1 | A reachable flaw that needs one more step, or a missing control on a money, auth, or personal-data path | Access to another user's records once signed in; a paid or AI route with no rate limit; raw errors or personal data leaking to clients or logs; a reachable high or critical dependency vulnerability; money stored or summed as floats |
| P2 | A missing safety net, or a practice that causes an incident under growth or change | No tests on a money or auth path; no error tracking or alarms in production; N+1 or unbounded reads on a user path; strict mode off; no secret scanning or dependency alerts; the base branch takes direct pushes with no checks |
| P3 | Hardening and hygiene | Unused dependencies; majors behind with no known vulnerability; missing docs; `any` away from an input boundary; a written project rule broken without harm |

Within a level, rank by what is at stake: money first, then personal data, then availability, then the rest.

## After The Report

1. **Ask which findings to fix.** Default: every P0 and P1. A leaked secret is rotated by the user first; the code change comes second.
2. **Plan the fix PRs.** Group the chosen fixes by theme and risk, each PR about 400 changed lines at most (`pull-requests`, Workflow): security fixes first and on their own, then money and data integrity, then performance, then tests and setup. Each fix follows `coding`, with a test that fails before the fix for every bug (`regression-testing`), and opens through `pull-requests`. Nothing is built before the user approves the plan.
3. **Hand off** what another skill owns (Hand-Offs, above). With no profile, offer `project-setup` first: it records the profile every other skill reads, and asks about the gaps one by one.
4. **Offer to keep the report** (rule 7), so the next audit can mark each finding New, Still open, Fixed, or Accepted. An accepted finding carries the user's reason and an expiry date, up to 90 days, and the next audit leaves it out until then.

## Trigger And Cadence

- **On demand:** when inheriting or onboarding an existing codebase (before or alongside `project-setup`), before a launch or an outside security review, after a breach or a P1 incident, and once a quarter.
- **Not scheduled:** a full audit reads the whole codebase and costs far more than the recurring checks, which already cover the parts that change daily (`dependency-triage` daily, `error-triage` hourly, `maintenance` monthly). The monthly `maintenance` pass reports when the last audit is more than a quarter old.

## Anti-Patterns

- Pasting scanner output as findings without reading the code behind each hit.
- Reporting "no vulnerabilities" or "no secrets" when the scan did not run.
- Sweeping with `grep` only, without reading the money and auth paths in full.
- Listing one root cause fifty times.
- A refactor and style wishlist presented as an audit.
- Fixing while auditing, which leaves a half-done audit and a half-reviewed fix.
- Printing a secret value, or writing a working exploit somewhere public.
- Redoing `infra-review` or `maintenance` at full depth inside the audit instead of handing off.
- Running tests or scripts that write to a shared database, send email, or spend paid API credits.
- Marking an area good because nothing was found, when nothing in it was read.

## Output Format

```markdown
### Scope
[Repository and commit, packages, accounts read, URLs checked, depth (passes, with each pass's agent and model), what could not be reached]

### Summary
| Area | Status (Good / Gaps / Bad / Not checked) | Worst finding |
[Areas: Secrets, Authentication and access, Input and injection, Errors, logging, and personal data, Abuse and cost, Money and data integrity, Data access and performance, Dependencies, Types and code health, Tests, Accessibility, CI and repository, Monitoring and alerting, Infrastructure and recovery, Docs]

### Surfaces
| Entry point | Kind | Auth | Touches (money / personal data / admin) | Read (full / swept / not read) |

### Findings: what is wrong
- [P0] Short title — `path/to/file.ts:42`
  Trigger, impact, and fix. Evidence: the code path, or the command and its output line.

### Gaps: what is missing
| Severity | Missing | Why it matters here | Evidence | Fix | Skill |

### Automated checks
| Check | Tool | Result | Notes (not run, and why) |

### Fix plan
| PR | Findings | Order | Skill |

### Hand-offs
[Deep passes to run next, with the skill for each]

### Unknowns
[What could not be checked, and the check that settles it]
```
