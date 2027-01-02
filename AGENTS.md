# AGENTS.md — AI Fullstack Instructions

## Scope

This repository owns reusable coding, review, testing, performance, and audit guidance.

## No personal or project data

This repository is public. Never write a personal name or email address, or the name, routes, domain words, hosts, repository name, or issue and pull request links of any real project or app, into any file, test, fixture, commit message, branch name, pull request title or body, or review comment. That includes the projects these skills were used on. Use neutral examples (`/shop`, `/products/[slug]`, `orderId`, `example.com`). Describe a lesson learned on another project by what happened, never by where. Before opening a pull request, write its title and body to a file and run `npm run generic:check -- --range origin/main..HEAD --text-file <that file>` and `gitleaks git .`; fix every finding first.

## Skill routing

- Read the project's stack profile (`docs/stack.md`) before choosing tools or conventions. When it is missing or incomplete, use `skills/project-setup/SKILL.md` to present a setup plan from the user's description and write it. Run it again to check what is still missing, answer what was skipped, or change a recorded value.
- Start with `skills/coding/SKILL.md` for implementation, debugging, refactoring, or architecture work. Its references include the rules for secrets and credentials (`skills/coding/skills/secrets.md`) and for accessible UI, with the manual WCAG audit (`skills/coding/skills/accessibility.md`).
- Use `skills/reviews/pull-requests/SKILL.md` to create or prepare a pull request.
- Use `skills/reviews/code-review/SKILL.md` for PR and diff reviews.
- Use `skills/reviews/project-audit/SKILL.md` to audit an existing project end to end: what it does wrong (security, money handling, data access, tests, code health) and what it is missing (dependency and secret scans, CI gates, monitoring, backups), in one ranked report, with fixes in PRs only for the findings the user picks.
- Use `skills/reviews/review-eval/SKILL.md` to learn from pull-request feedback: score the agents from reviewer comments, review findings, and shipped bugs, and propose tested changes to the skills or project rules.
- Use `skills/operations/monitoring/SKILL.md` to define the metrics, alarms, thresholds, and dashboards a feature ships with, and when something breaks in production, to turn it into follow-ups. Its references put traces, metrics, and structured logs in place (`references/telemetry.md`) and provision the alarms, route them to page/ticket/chat, and verify delivery (`references/alerting.md`).
- Use `skills/operations/error-triage/SKILL.md` to triage production errors (Vercel, AWS CloudWatch, Sentry): group them by cause, then open a fix PR, give the configuration or provider step, accept noise, or follow up a missing alarm; hourly from the autopilot, or when asked what is breaking in production.
- Use `skills/operations/deploy-rollback/SKILL.md` for safe deploys, migration compatibility, live verification, and rollback criteria.
- Use `skills/operations/infra-review/SKILL.md` to review infrastructure availability, multi-AZ redundancy, backup and restore, failover, and scaling limits (AWS in depth), and for the IaC rules a review applies when a diff touches infrastructure code.
- Use `skills/operations/maintenance/SKILL.md` for the periodic health pass: database performance and indexes (guided step by step when there is no database access), and the other skills' recurring checks.
- Use `skills/operations/autopilot-setup/SKILL.md` to set up, check, pause, update, or remove a project's autopilot: a Hermes Agent profile that watches the project and hands each item to Claude Code with these skills.
- Use `skills/operations/dependency-triage/SKILL.md` to triage dependency findings (Dependabot alerts, or an OSV-Scanner scan) into fix or acceptance PRs, to act on a Dependabot PR whose CI fails, and on a manual run to open the routine-updates PR.
- Use `skills/operations/release/SKILL.md` to version, draft notes, tag, and publish a release.
- Use `skills/testing/e2e-testing/SKILL.md` for browser E2E specs, with their accessibility checks, and cross-system verification plans.
- Use `skills/testing/load-testing/SKILL.md` for load, stress, spike, soak, capacity, or hybrid browser/protocol testing.
- Use `skills/testing/regression-testing/SKILL.md` for recurrence prevention and release quality gates.
- Use `skills/solidity-audit/SKILL.md` for authorized smart-contract audits.

Read the selected `SKILL.md` in full before acting, then load only its relevant linked references.

## Command guardrails

Applies to every agent, whether or not its tool can enforce it (enforcement lives in [README](README.md#command-guardrails)):

- `main` and `develop` are protected: never commit, merge, rebase, cherry-pick, revert, `am`, move with `reset`, or `pull` (except `--ff-only`) on them, and never push to them. Do all of these freely on any other branch, including creating and switching branches, then open a PR (`skills/reviews/pull-requests/SKILL.md`).
- Delete, move, and write files freely inside the project folder, `/tmp` and `/private/tmp` (Claude's temp folders live there), `$TMPDIR`, and the agents' own working folders (`~/.claude/projects`, `~/.claude/plans`, `~/.claude/todos`, `~/.codex/sessions`, `~/.codex/log`) — housekeeping there is not a write outside the project — but not the project folder itself or its `.git`. Delete with `rm` or `mv`, not inline code (`python -c`, `node -e`), so the guard can check the paths.
- Never delete, move, or write over `/`, a root-level or system folder, the home folder itself, `~/.ssh`, `~/.aws`, `~/.gnupg`, `~/.config/gh`, or a Keychains folder. These are blocked outright, not offered for approval; name a path inside the project or a temp folder instead.
- Ask the user before force pushes, deleting a remote branch, pushing tags, `gh pr merge`, `gh api` writes, and git writes that can lose work or change shared refs or config (deleting, renaming, or force-moving a branch, discarding uncommitted changes with `reset --hard`, `restore <path>`, or `checkout -- <path>`, `clean`, `config` and `remote` except in a scratch repository inside a temp folder, `stash`, `worktree` except adding or removing one inside the project or a temp folder, submodule changes, `gc`, `prune`), and before deleting, moving, or writing files anywhere else, `sudo`, or `curl`/`wget` that send data or write files. Creating and deleting local tags passes; pushing them asks.
- Never read secrets or env files such as `.env`, `.env.local`, or `prod.env`, or a file inside `~/.ssh`, `~/.aws`, `~/.gnupg`, `~/.config/gh`, or a Keychains folder (`skills/coding/skills/secrets.md`). Examples (`.env.example`, `.sample`, `.template`, `.dist`) hold only key names and stay readable.

## TypeScript

- Enable strict mode.
- Prefer `type` over `interface` for object shapes unless extension is required.
- Use `const` by default and `let` only for necessary mutation.
- Avoid `any`; use `unknown` and narrow it with type guards.
- Validate untrusted boundaries with Zod where practical.
- Export public types alongside their implementations.

## React and Next.js

- Use the App Router for new Next.js projects.
- Prefer React Server Components; add `"use client"` only for browser APIs, hooks, or event handlers.
- Prefer Server Actions for form mutations when they fit the security and API requirements.
- Keep shared UI in `components/` and route-specific UI beside its route.
- Use `next/image` and `next/font`.
- Prefer static rendering or ISR for public/read-heavy pages. Start with a revalidation interval of at least 60 seconds unless freshness requirements prove otherwise.
- Cache eligible endpoints and server computations, but assign one clear cache owner. Do not stack framework, CDN, and Redis caches without a measured reason and an explicit invalidation model.
- Include Redis in the design discussion when shared, dynamic, expensive, or cross-instance data benefits from it. Skip Redis when static/ISR output already satisfies freshness and traffic requirements.

## Data and performance

For every read path, explicitly decide whether the value should be fetched live, cached, precomputed, or stored as derived data.

- Start with access patterns, cardinality, freshness, write frequency, and expected traffic.
- Avoid joins that scan or multiply large relations when the answer can be aggregated directly from the owning table.
- Select only required columns; use bounded pagination; remove N+1 queries; add indexes that match filters, joins, and sort order.
- Minimize polling. Prefer event-driven invalidation or a shared realtime subscription; when polling is necessary, use an explicit freshness-based interval, deduplicate it, pause it when inactive, back off after failures, and stop it when no longer needed.
- Avoid many endpoint calls merely to assemble small related values for one view. Prefer one bounded, purpose-built aggregate endpoint or server-side data function when authorization, freshness, cache behavior, and ownership align; retain separate calls when those concerns genuinely differ.
- For WebSocket and other realtime streams, share logical subscriptions, accumulate and deduplicate compatible events, and update UI state at an intentional bounded cadence. Apply urgent events immediately, and define ordering, reconnect, backpressure, stale-state, and resynchronization behavior.
- Use `EXPLAIN (ANALYZE, BUFFERS)` or the database equivalent for material query changes, and record before/after evidence where practical.
- Compute derived values at ingestion boundaries such as webhooks, RPC/event consumers, or writes when synchronous consistency and write cost are acceptable.
- Use cron jobs or queues for expensive, retryable, or eventually consistent aggregation.
- Every new derived field or table needs an idempotent, resumable, observable, and throttled backfill plus a reconciliation plan.
- Treat cache invalidation, TTL, ownership, stampede control, and failure behavior as part of the design.

## Testing and quality gates

- Add unit tests for logic and boundary conditions.
- Add integration tests for database, queue, RPC, Server Action, and HTTP boundaries.
- Write `httpyac` tests for HTTP endpoints where relevant.
- Cover every user journey with an E2E spec (accessibility checks inside) and a load scenario, written with the feature. The daily runs a scored `@daily` subset that signs in only with fixed test accounts (no sign-ups or payments); the manual suite runs everything.
- Add a regression test at the lowest reliable layer for every bug fix.
- Use the load-testing skill for capacity work: protocol-level traffic provides volume; a deliberately small Playwright cohort validates full-browser behavior.
- Compare latency percentiles, throughput, error rate, saturation, and query behavior against explicit thresholds and baselines.
- Run linting, formatting, type-checking, and relevant tests before committing.

## APIs, errors, and observability

- Document endpoints in `README.md` and/or OpenAPI. For OpenAPI, generate `docs/openapi.json` and provide a local HTML viewer script.
- Sanitize endpoint errors. Never expose raw stack traces, SQL details, connection strings, credentials, provider responses, or implementation internals.
- Add useful debug logs at important boundaries and failure paths without logging secrets, tokens, connection strings, raw PII, or sensitive payloads.

## Git

Use Conventional Commits such as `feat:`, `fix:`, `test:`, `perf:`, `docs:`, and `chore:`.
