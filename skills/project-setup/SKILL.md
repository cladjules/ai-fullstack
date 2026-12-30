---
name: project-setup
description: Set up a project's engineering stack from a description of what the user wants to build, and re-check it later. Derives what the project needs, offers key metrics to track (such as payment processing, settlement, and job durations) and asks which to keep, asks a few optional questions (team chat and channels, release announcements, providers, environments, owners, and test accounts, which it can create, wallets included), presents a plan with recommended tools (CI, tests, scanners, dependency updates, secrets store, telemetry, the dashboard and its alarms, the firewall baseline (managed rules, rate limits, the origin locked to the edge, bypasses for webhook receivers), alerting, release, branch protection, cost tracking, data privacy, issue tracker, docs, SEO), records the choices in a stack profile, connects to the user's cloud and platform accounts so it can automate the setup, scaffolds the config, and on a re-run reports what is missing, asks again what was skipped, and updates any value the user changes. Use to start a project, onboard a repository to these skills, when another skill finds no stack profile, or to audit or update the setup.
---

# Project Setup

## Goal

Turn "here is what I want to build" into a working, written-down engineering setup, and make it cheap to check later what is still missing. The output is a stack profile in the repository, the minimum config that makes the choices real, and a gap report each time the skill runs. The skill can be run again at any time: to see what is missing, to answer what was skipped, or to change a recorded value.

Two modes, chosen automatically:

- **Plan** (no profile, or new needs): the user describes what they want to build, and the skill presents a plan to approve.
- **Check** (a profile exists): the skill re-detects, verifies every recorded choice against the repository and platform, reports what is missing, drifted, or unverifiable, then asks the questions still open and takes any changes to recorded values.

## The Stack Profile

A plain markdown file in the repository, `docs/stack.md` unless the project already has a convention. People and agents edit it directly.

- Every row holds one of three answers:
  - **A choice.**
  - **`none`:** decided against. No skill asks about it again.
  - **`later`:** skipped for now. Other skills work without it and say in one line what it would have enabled; the next run of this skill asks again. A question the user skips or leaves blank is recorded as `later`.
- It never contains secrets, tokens, sensitive account IDs, or connection strings. Name where a secret lives, never its value.
- Every other skill reads it first. When it is missing or does not cover an area, that skill runs this one for that area rather than guessing.

```markdown
# Stack Profile

Last checked: YYYY-MM-DD

| Area | Choice | Notes |
| --- | --- | --- |
| Base branch | main | PRs target this branch |
| Branch naming | type/short-slug | e.g. feat/add-export |
| Commit convention | Conventional Commits | |
| Issue tracker | GitHub Issues | system of record; PRs link with "Closes #n"; autopilot columns: Ready = `ready`, Plan review = `plan-review`, Approved = `approved`, Needs info = `needs-info` (labels) |
| Docs | repo: docs/features/ | single source of truth, indexed in docs/README.md |
| Package manager | npm | |
| Hosting | Vercel | team: acme, project: web |
| Cloud | AWS, eu-west-1 | SSO profile: acme-dev; Google Cloud, Azure: none |
| Database host | Supabase, eu-west-1 | |
| Environments | production: https://example.com; staging: https://staging.example.com; previews: per PR | daily runs and deploy checks target staging |
| Outside services | auth: Privy; payments: Stripe test mode; email: Resend; chain: Base Sepolia, explorer sepolia.basescan.org | |
| Owners | alerts: @alice; reviews: CODEOWNERS; rollback call: @alice | solo project |
| Team chat | Slack | |
| Channels | alerts: #alerts; job reports: #ci; releases: #releases; autopilot reports: #devops; deploys: later | webhooks: SLACK_WEBHOOK_ALERTS, SLACK_WEBHOOK_CI, SLACK_WEBHOOK_RELEASES in GitHub Actions secrets; autopilot reports through Hermes |
| Release announcements | #releases, posted by the release workflow | version, main changes, link to the GitHub Release |
| Test accounts | user A, user B (wallets), staging | addresses 0xA…, 0xB…; user A (unfunded) signs in on the daily; user B pays in the manual suite, keep at least 0.05 test ETH; keys: E2E_USER_A_KEY, E2E_USER_B_KEY in GitHub Actions secrets, .e2e-wallet-a.key and .e2e-wallet-b.key locally (gitignored) |
| Unit tests | Vitest | |
| Test trust | fail-first on `fix:` PRs, `tests-changed` flag; StrykerJS on changed files: later | CI jobs per PR; results go in the PR's Proof table |
| E2E tests | Playwright | written with each journey, accessibility checks inside; daily runs the `@daily` subset; manual suite runs all, locally (`npm run test:e2e:manual`, keys in a gitignored `.env.e2e.local`); a new spec is run against staging before merge; daily sign-ups and payments: no (fixed accounts only; both run in the manual suite) |
| Load tests | k6 | a scenario per journey; daily: `@daily` scenarios at smoke, p95 under 800 ms; manual: all at a chosen profile |
| Accessibility | axe-core inside the E2E specs | WCAG 2.2 AA; manual audit on demand |
| Code scanner | Semgrep | PR gate: high severity |
| Secret scanning | Gitleaks + GitHub push protection | pre-commit and PR |
| Dependency updates | Dependabot | grouped minor and patch |
| Dependency scan | Dependabot alerts; PR gate: dependency-review-action | the daily job reads the alerts and starts triage; accepted risks in docs/security/accepted-risks.json |
| CI | GitHub Actions | per PR and daily schedule |
| Scheduled jobs | daily checks: GitHub Actions; dependency triage, review eval, maintenance, error triage: autopilot routines | GitHub Actions runs only what needs no agent; without an autopilot, the agent jobs are run by hand |
| Secrets store | Vercel env (app), GitHub Actions secrets (CI) | rotation: manual, reminder |
| Error tracking | Sentry | project: web |
| Telemetry | Vercel OTel + Custom Metrics | |
| Alerting | Datadog -> Slack | paging: none yet |
| Dashboard | Vercel Observability notebook `Production`, built from docs/ops/dashboard.md | every built-in and own metric; each panel names its alert |
| Firewall | Vercel Firewall; managed bot rules: on; rate limits: POST /api/auth/*, POST /api/rpc; bypass: POST /api/webhooks/alerts, POST /api/webhooks/stripe; attack mode: Attack Challenge Mode, turned on by @alice | rules written in docs/ops/firewall.md, applied with `vercel firewall`; origin: none (the host is the edge); one scoped rule per receiver; each receiver verifies its sender |
| Maintenance | monthly, guided | no database access yet; log in docs/maintenance.md |
| MCP servers | github, sentry, atlassian (Jira): connected; linear: later | the agent's everyday access; CLIs cover setup and CI |
| AI agents | claude (Opus 5.5, Sonnet 5.5, Fable 5.1), codex; build: claude | may read this code; multi-pass reviews and audits spread their passes across them; `build:` names the autopilot's worker (any listed agent, or `hermes` for the profile's own model), else the first listed |
| Autopilot | Hermes profile `shop`, every 15 min | watches: daily run, agent PRs, GitHub Issues board through `gh`; set up and managed with `autopilot-setup` |
| Review posting | auto on agent PRs; ask otherwise | agent reviews post as COMMENT, never approve; agents pick up comments from the Owners row only |
| Auto-merge | docs-only, tests-only, deps-patch: shadow | the autopilot marks what each rule would merge (`would-merge:<rule>`); review-eval scores them; a rule turned on is offered as one daily batch the person merges; nothing merges by itself |
| Review eval | weekly, scorecard to #ci | agent PRs carry the `agent` label; decision log in docs/evals/review-eval.md |
| Skills repo | none | skills come from the plugin; the review eval lists general skill changes in its decision log instead of opening them |
| Key metrics | payment processing time, settlement time, cron run duration | each on the dashboard with an alert; settlement p95 > 2 min pages, the rest go to chat |
| IaC | none | alarms in provider config |
| Release | release-please | |
| Branch protection | GitHub ruleset on main | PR required, 1 review, checks: test, scan |
| Cost tracking | Vercel spend limit + AWS Budgets | monthly budget: $X, alert at 80% |
| Data privacy | docs/data.md | PII: email, wallet address; retention: 24 months |
| SEO | production indexed; previews noindex | metadata defaults, robots.ts, sitemap.ts, llms.txt, OG image, JSON-LD; private: /account, /admin; Search Console and Bing: verified, sitemap submitted |
```

## Plan Mode

1. **Start from the description.** Ask the user to describe what they want to build, in their own words. Do not open with a tool questionnaire.
2. **Detect the existing repository** if there is one: CI files, lockfiles, test configs, scanner and update-bot config, hosting and cloud config (`vercel.json`, `netlify.toml`, `wrangler.toml`, `fly.toml`, Terraform providers), IaC, `.env.example`, the auth, payment, email, and chain packages the app uses, chat webhook secret names the workflows already reference, the coding-agent CLIs installed on the machine, the MCP servers the agent has, docs, the project's `AGENTS.md`, and the GitHub repository settings. Fill the profile with what is already in place. Then check which provider accounts the plan will touch are connected (see Connect Accounts), and ask the user to log in to the ones that are not.
3. **Derive the needs** from the description with the table below. Say which needs you inferred and why.
4. **Offer key metrics.** From the description, propose three to eight metrics the project should track, such as payment processing time, settlement time, cron run duration, or sign-ups per day, each with the question it answers (see `monitoring`, Metrics To Offer). Ask which to track and each one's target; each gets a dashboard panel and an alert, and each alarm in the plan shows its estimated monthly cost (`monitoring`, Alarm Cost). Always ask, even when the list seems obvious; which numbers matter is the user's call. Ask in the same message as the plan below, so the user answers everything at once.
5. **Ask the optional questions** in the same message: one short numbered block the user can answer in a line each or skip. Fill in each answer you detected and ask the user to confirm or correct it, rather than asking from scratch. Leave out a question the repository already answers. Each area is described under Areas Beyond The Basics.

   ```markdown
   ### A few optional questions (skip any; a skipped one is asked again next run)
   1. Team chat: which one (Slack, Discord, Telegram, WhatsApp, Microsoft Teams, any other), or none? Set it up now or later?
   2. Channels: where should alerts, job reports, release notes, and deploy notices go? One channel can take several.
   3. Release announcements: posted to a channel automatically, drafted for you to send, or none?
   4. Providers (detected: Vercel, Supabase): also AWS, Google Cloud, Azure, Cloudflare, or another? Which regions? Error tracking?
   5. Environments: the production, staging, and preview URLs?
   6. Owners: who gets alerts, who reviews code, who decides a rollback?
   7. Outside services (detected: Privy, Stripe): anything else for auth, payments, email, or a blockchain?
   8. Test accounts: create them now (user A, user B, an admin), use ones you have, later, or none? May the daily sign up new users or make payments? Default no: they sign in as user A, and sign-ups and payments run in the manual suite (each sign-up is a new user your auth provider may bill for).
   9. AI agents (detected: claude, codex): which may read this code? Multi-pass reviews and audits spread their passes across these agents and their models. Which one builds for the autopilot (`build:`, any of them, or `hermes` for the profile's own model; default: the first listed)?
   10. MCP servers (connected: github; none yet for Jira, Sentry): add the missing ones?
   11. Search: should production be indexed by search engines, and which areas stay private (for example account, admin, checkout)?
   ```

6. **Present a plan.** One table: each area, a recommended tool for this stack, why, what will be scaffolded, and what the user must do by hand. Use the catalog for options. Ask only about what cannot be inferred, where two options are close, or where what the repository does today differs from the recommendation: what is already in place is a fact, not a choice, so show both ("Releases: tagged by hand today; recommended: release-please") and ask once. Record the answer as chosen (`chosen` in the row's Notes), so it is not asked again. Offer "none for now" for any area.
7. **Wait for approval or edits.** Nothing is scaffolded before the user approves the plan.
8. **Write the profile**, including the chosen key metrics and the answers to the optional questions (`later` for each one skipped), then **scaffold** the approved items in the repository's existing tooling, then **verify** each one (run it once and report the result).
9. **Hand off:** the manual steps, the settings you offer to automate, which skills now apply, and the questions left `later`, which the next run asks again. For a repository that already had code, offer `project-audit`: this skill checks the setup, and the audit reads the code itself.
10. **Offer the autopilot** when the Autopilot row is `yes` and Hermes Agent is installed (`command -v hermes`): run `autopilot-setup` for this project. It installs a Hermes profile on this machine only and writes nothing else into the repository.

### From description to needs

| If the description mentions | Add to the plan |
| --- | --- |
| A web or mobile UI | An E2E spec with accessibility checks and a load scenario for each journey; a daily subset and a manual suite |
| Sign-in, accounts, roles | Three-pass `code-review` with a threat model, secrets store, data privacy, test accounts (user A, user B, and an admin when there are roles), sign-ups kept out of the daily |
| Payments, wallets, value transfer | The same, plus monitoring and alarms on the money path, payment processing and settlement time to offer as key metrics, funded test wallets or the payment provider's test mode, `solidity-audit` if contracts |
| Public pages (a website, marketing pages, a storefront, docs) | SEO and discoverability: metadata defaults, robots, sitemap, `llms.txt`, social image, structured data, the daily SEO site checks, Search Console |
| A database | Backward-compatible migrations (`deploy-rollback`), query budgets (`coding`), a monthly `maintenance` pass, guided by default or automated with a stats-only role |
| Smart contracts | Solidity toolchain, Slither, `solidity-audit` |
| Reading or writing a blockchain through an RPC provider | A keyed RPC endpoint with a fallback provider (`infra-review`, Dependency Handling); RPC errors split by cause and the indexer's lag on the dashboard (`monitoring`, Alarm Design); a method allowlist on any RPC proxy (`coding`, Implementation) |
| Background jobs, queues, schedules | Staleness alarms, run duration and start delay to offer as key metrics, scheduled pipeline runs |
| Code that catches errors and returns results (Server Actions, job handlers) | Server error alerts: forwarded error logs and database-state checks, not only 5xx and frontend errors |
| Routes a platform or provider calls (webhooks, log drains, alert receivers) | A scoped firewall bypass for each receiver, verified with the provider's test delivery (Firewall and bot protection) |
| Third-party APIs, AWS, Vercel | Cost tracking, quota alarms, secrets for each key |
| Personal data (emails, names, addresses, IDs) | Data privacy inventory and retention rules |
| More than one contributor | Branch protection, PR conventions, owners and CODEOWNERS, issue tracker, team chat |
| Production users | the dashboard with every metric and an alert per panel (Dashboard and alarms), the firewall baseline (Firewall and bot protection), `deploy-rollback`, `release`, telemetry, alerting, monitoring's follow-ups when something breaks, error triage (hourly with an autopilot, else on demand), owners, and channels for alerts and releases |
| Any project | Every scheduled job (Scheduled jobs): the daily checks in GitHub Actions; dependency triage, review eval, and maintenance as autopilot routines, or by hand without one |

## Connect Accounts

Automate as much of the setup as the user allows. That needs access to their accounts, so ask for it up front and use it, instead of handing over a list of console steps.

| Provider | The user runs | Read-only check | What it unlocks |
| --- | --- | --- | --- |
| GitHub | `gh auth login` | `gh auth status`, then read the repo settings | Rulesets, secrets, workflows, Dependabot settings |
| Vercel | `vercel login` | `vercel whoami`, `vercel project ls` | Env vars, log drains, webhooks, alert rules and their destinations (`vercel monitors`), firewall rules (`vercel firewall`), metrics |
| Netlify, Cloudflare, Fly | `netlify login`, `wrangler login`, `fly auth login` | `netlify status`, `wrangler whoami`, `fly auth whoami` | Env vars, deploy hooks, their alerts, Cloudflare WAF rules |
| AWS | `aws sso login --profile <name>` | `aws sts get-caller-identity --profile <name>` | Budgets, alarms, dashboards, WAF rules, Secrets Manager, Cognito test users, Terraform apply |
| Google Cloud, Azure | `gcloud auth login`, `az login` | `gcloud auth list`, `az account show` | Their budgets, alerts, dashboards, WAF rules, and secret stores |
| Supabase, Neon | `supabase login`, `neonctl auth` | `supabase projects list`, `neonctl projects list` | Database settings, Supabase Auth test users |
| Auth provider (Auth0, Firebase, Clerk) | `auth0 login`, `firebase login`; for Clerk, its secret key exported in the user's own shell | `auth0 tenants list`, `firebase projects:list` | Test users |
| Sentry | `sentry-cli login` | `sentry-cli info` | Alert rules and integrations |
| Team chat (any) | Create what the chat offers for posting from CI (an incoming webhook in the channel settings, or a bot token and chat id), then enter it at the `gh secret set` prompt | none; the URL or token is a secret | Alerts, job reports, release and deploy posts |

Connect only the providers the profile lists; the Providers answer decides which rows apply.

How to connect:

- **The user runs the login.** Browser and SSO flows cannot be done by the agent. In Claude Code the user can run it in the session by prefixing the command with `!`, or in their own terminal.
- **Never ask for a token, key, or password in the chat.** Use the CLI's own session, SSO, or short-lived credentials, and let the user type any secret value at the CLI prompt or in the platform's console.
- **Confirm what you are connected to** before changing anything: the account, team or organization, project, and region the read-only check reports. Name them back to the user. A wrong account is the worst mistake here.
- **Prefer a named profile with the narrowest role that does the job,** and start with read-only discovery.
- **If a provider is not connected, offer to connect it,** and fall back to exact manual steps only when the user declines or the platform has no API.

Automation levels, stated per item in the plan so the user knows what will happen:

- **Automatic:** connected, approved, applied by the agent, then verified.
- **Assisted:** the agent prepares the exact command, file, or JSON body, and the user applies it.
- **Manual:** steps for the user, because the platform offers no API and the agent has no browser it can drive. A dashboard that can only be built in a console is built through the browser when one is connected, on approval; otherwise the user gets the panel spec as numbered steps.

Record which providers were connected, and the account or project names, in the profile. Never record credentials.

### MCP servers

A CLI covers what setup does once and what CI runs. An MCP server lets the agent work with a service during everyday tasks: read the ticket a branch names, look up the error behind an alert, check a deploy. Check for both.

- **Detect** the servers the agent already has: its own list command (for example `claude mcp list`, which also shows whether each one is connected, or `codex mcp list`), the tools it can see in the session, and a project `.mcp.json` or the agent's equivalent. Report each one as connected, needs sign-in, or failing.
- **Match them to the profile:** for each service it lists (the issue tracker, such as Jira, Linear, or Trello; GitHub; error tracking such as Sentry; the host; the database; team chat; docs), say whether a CLI, an MCP server, both, or neither is connected.
- **Offer the missing ones** once, in the plan. Prefer the vendor's official server; several publish one, among them GitHub, Atlassian (Jira), Sentry, Linear, Vercel, and Supabase. Suggest a community server only after the user has looked at it. Prefer OAuth sign-in to a token, and read-only scopes unless a skill needs to write. A token goes in at the agent's prompt or in an env var, never in the chat.
- **Install only on approval:** adding a server changes the agent's config, so show the exact command (for example `claude mcp add --transport http <name> <the vendor's URL>`) and run it only when the user agrees. The user signs in (in Claude Code, `/mcp`).
- **Share with the team without secrets:** when everyone should get the same servers, commit a project `.mcp.json` (or the agent's equivalent) with URLs and env var names only, never a token.

## Check Mode

Run when a profile exists, as often as the user likes. It reads and reports first. The only thing it writes without a separate approval is the user's own answers into the profile; it fixes nothing until the user says so.

1. Re-detect the repository and settings, and read `docs/stack.md`.
2. For every row, verify the choice with evidence, using read-only checks:
   - **Files:** the workflow, update-bot config, scanner config, `.env.example` entries, `CODEOWNERS`, and docs index exist and parse.
   - **GitHub settings:** read branch protection or rulesets (`gh api repos/{owner}/{repo}/rulesets`, `gh api repos/{owner}/{repo}/branches/<base>/protection`), security features (`gh api repos/{owner}/{repo}`, `security_and_analysis`), whether Dependabot alerts are on (`gh api repos/{owner}/{repo}/vulnerability-alerts` answers 204 when they are), and the latest workflow runs (`gh run list`).
   - **Key metrics:** each metric the profile lists appears in the telemetry backend, checked with a read-only query through the connected account. When the backend is not connected, mark it unverifiable.
   - **Cloud and platform:** list budgets, alarms, webhooks, drains, and env var names with read-only CLI calls through the connected accounts. When an account is not connected, mark those rows unverifiable and offer to connect it. Where a setting can only be seen in a dashboard, mark it unverifiable and ask the user to confirm.
   - **Dashboard and alarms:** the dashboard holds every built-in metric the platform offers for this stack and every metric in the catalog, and each panel names its alert; a missing panel, or a panel with no alert, is Missing. The alarms' line on the bill (scanned data or alarm metrics) is within the plan's estimate; alarms that cost more than the compute they watch are Drifted, with the rules that read the most. Each alert rule lists the alerts destination, read back through the CLI (for example `vercel monitors notifications ls`). Each receiver route answered 2xx to its last delivery, read from the platform's request metrics for that path: a firewall challenge, 403, or 429 is Drifted. A console-only dashboard is checked through a browser the agent can drive, or marked Unverifiable and confirmed by the user.
   - **Custom metrics:** each one can be filtered to production (it carries the environment); one that cannot is Drifted.
   - **Firewall:** read the live rules through the connected account (`vercel firewall`, `aws wafv2 get-web-acl`, Cloudflare's rulesets) and compare them with the Firewall row: the managed rules are on, each rate-limited route has its rule, and each receiver has its bypass. A rule the row lists that is not live is Missing; a live rule the row does not list is Drifted. When the row names an origin behind the edge, one GET sent straight to the origin's address is refused; an answer is Missing (`infra-review`, Edge and Exposure).
   - **Environments:** each recorded URL answers one GET, and its host matches the Hosting row.
   - **SEO:** on production, `robots.txt`, `sitemap.xml`, and `llms.txt` answer 200 and parse, and the home page has no `noindex`; a preview has `noindex`; the daily SEO site checks exist and their last run passed. Search Console and Bing verification are Unverifiable without those accounts: ask the user to confirm.
   - **MCP servers:** each listed server is still configured and connected (the agent's list command). One that needs sign-in is Missing, with the sign-in as the next step. Where the issue tracker is checked depends on the Autopilot row: with no autopilot, this agent reads the tracker, so its MCP server (or CLI) must be configured and connected here; with an autopilot, the Hermes profile reads the board, so the tracker is checked under Autopilot and a tracker server missing here is not a gap.
   - **AI agents:** each listed agent is still installed (`command -v`). A missing one is Drifted, and the next step is to reinstall it or remove it from the row.
   - **Channels:** each webhook secret exists by name (`gh secret list`). Sending a test message posts to the channel, so offer it and send only on approval.
   - **Test accounts:** each account's secret exists by name and its local file is present and readable only by the owner; each account still signs in (the E2E suite's sign-in step, or the provider's user lookup); each funded wallet holds at least the recorded minimum (a read-only balance call on the test network). A low balance is Missing, with a top-up as the next step. A funded account's key in the daily or E2E proof workflow is Drifted: that key belongs only to the manual workflow.
   - **Proof and test trust:** `pr-proof.yml`, `pr-body.yml` (and `pr-preview.yml` when chosen) exist and parse, and the per-PR check job runs the tests-changed steps and the PR-body step; `scripts/ci/failFirst.sh`, `testsChanged.sh`, `prBody.sh`, `prWalkthrough.sh`, `publishShots.sh`, and the two screenshot scripts match this skill's copies in `references/ci/` (a difference is Drifted); `PR_BODY_CHECK` still `warn` two weeks after it was set, with no wrong warning on recent PRs, is a question: offer `enforce` and the required check; fail-first is a required check; the last few PRs' runs passed or flagged something. A `fix:` PR merged with fail-first skipped and no `Tests: not needed` line is Drifted. With the preview workflow, recent PRs that change a page and have no preview comment are Drifted (check its variable and secrets). A PR template (`.github/pull_request_template.md`) without a `## Proof` section, or whose tests checkbox leaves out the load scenario, is Drifted, and so are recent PRs that change behavior with no Proof table, or add a user journey with no load scenario and no reason; the next step is to add the section to the template (on approval, in a PR).
   - **CI minutes:** when the Cost tracking row includes them, this month's use from the billing API against the recorded allowance. On pace to pass it before the month ends is Drifted, with the workflows and jobs that bill the most (CI minutes) and the next step from that section.
   - **Autopilot:** when the row names a Hermes profile, run `autopilot-setup`'s Check (the profile exists, its job's state and recent runs, the guard hook wired, its board connection: asked "what needs attention?", the profile lists the board's cards, and each routine the Scheduled jobs row turns on is active and pointed at the project). A missing profile, a board connection missing from the profile, or a routine the profile turns on that is paused or missing, is Missing; a board or columns that differ from the Issue tracker row are Drifted. Where the autopilot's messages go (its reports and its job failures) is asked again while the Autopilot row says `reports: later` or names none, and a job that delivers somewhere other than the row says is Drifted.
   - **Agent PR reviews:** when the Review posting row reviews agent pull requests automatically, the autopilot is set up and the last agent pull request carries a review. Without an autopilot, the row says reviews are run by hand.
   - **Skills repo:** when the row names a repository, `gh repo view <owner/name> --json viewerPermission` answers with push access (`WRITE`, `MAINTAIN`, or `ADMIN`). A repository that does not answer, or answers without push access, is Drifted: until it is fixed, the review eval only suggests skill changes.
   - **Newer defaults:** a choice the project made under an older default of these skills, where the skill now does it differently, is a Newer default: ask whether to adopt the new one, and change the project only on approval, in a PR. Never change a project's profile, `AGENTS.md`, or workflows from another project's session; a re-run here is how a new default reaches each project. Current cases:
     - **Ticket links:** with a private repository, a rule in the profile or `AGENTS.md` that keeps the ticket out of PR descriptions (`pull-requests`, Link The Ticket). Adopting it changes both: the PR links its ticket, and branch names, commits, and titles keep the project's ticket-key rule.
     - **PR preview:** a project with a UI and preview deploys without `pr-preview.yml`: none at all, or the older `pr-screenshots.yml` (whose publish adds a commit every time, so every image ever taken stays in git history and in every clone) or `pr-walkthrough.yml` (Proof and test trust). Adopting it replaces them with `pr-preview.yml` and its scripts, and the E2E setup's preview bypass for the preview's origin only, in a PR; its first publish replaces the branch's history with one commit and drops the folders of closed PRs.
     - **Detected, never chosen:** a row the first setup filled from what the repository already did, with no `chosen` note, that differs from this skill's recommendation for the stack. Show both, ask once, and record the answer as chosen. Current case, **release automation:** a Release row of manual tags on a project with production users; adopting it adds `.github/workflows/release.yml` from `references/ci/release.yml` and its token (Release), in a PR.
     - **Auto-merge rules:** a project with an autopilot and no Auto-merge row (Auto-merge rules). Adopting it adds the row with the three rules in shadow.
     - **PR-body check:** no PR-body check, or a `pr-body.yml` that runs as its own job on every PR event, a billed minute each (Proof and test trust). Adopting it adds the step to the per-PR check job, narrows `pr-body.yml` to description edits, and copies the script, in warn mode, in a PR.
     - **Per-PR E2E proof:** a project that still runs `e2e-proof.yml`. It is gone: a new spec runs against staging before merge, the screenshots show the change, and the daily runs it after. Offer to delete the workflow and its secrets.
     - **Fixed accounts in the daily:** the E2E tests row does not say whether the daily may sign up or pay, and it does: a test the daily runs signs up a fresh account, pays, or makes a one-time change to an account (the daily runs every spec without `--grep @daily`, or a `@daily` test makes a fresh key). Count the sign-ups one daily run makes, from the specs, and show the number. The new default: fixed accounts only, with sign-ups and payments in the manual suite. Adopting it changes the project's E2E rule in `AGENTS.md`, the daily workflow (`--grep @daily`, `E2E_SUITE=daily`, only user A's key), adds the manual workflow if it is missing, moves the tags, points the signed-in `@daily` tests that made a fresh account at user A, and makes the wallet or sign-in helper refuse a fresh account in the daily (`e2e-testing`, Signed-in journeys). Record the answer in the E2E tests row; a "yes" keeps the old behavior and is not asked again.
     - **One dashboard, an alert per panel:** no dashboard, a dashboard without the platform's built-in metrics, or panels with no alert. Adopting it builds the dashboard and the missing alerts, log lines first (Dashboard and alarms).
     - **Firewall bypass for receivers:** a route a platform or provider calls with no scoped bypass, or a challenge in its request log (Firewall and bot protection).
     - **Firewall baseline:** a Firewall row that records only bypasses, or none: the managed rules off, a route people abuse with no rate limit, an origin that answers around the edge, or no attack switch and owner recorded. Adopting it turns on the managed rules, adds the rate limits, locks the origin, and records the switch (Firewall and bot protection), on approval, with the rules in code.
     - **RPC split by cause:** a project that calls a blockchain RPC and counts its errors as one number, or runs an indexer with no lag panel (`monitoring`, Alarm Design). Adopting it adds the attribute and the panels with their alarms, in a PR.
     - **Environment on custom metrics:** custom metrics that cannot be filtered to production. Adopting it adds the attribute where the metrics are emitted, in a PR.
     - **CI minutes:** a workflow that runs a seconds-long check as a job of its own (tests-changed, a secret sweep, a dependency audit), builds the app when the host already builds every PR's preview, installs without the package manager's cache, or runs every slow step on a documentation-only PR (CI minutes). Show this month's minutes against the plan's allowance and what each change saves; adopting it changes the workflows, in a PR.
     - **A metric decision in every PR:** a PR template with no Monitoring section, or recent behavior PRs without one (`pull-requests`, Monitoring). Adopting it adds the section to the template, in a PR.
   - **Auto-merge:** with an autopilot, the row names its rules and their modes; a rule in shadow whose record in review-eval's latest scorecard meets the bar is a question: turn it on?
   - **Scheduled jobs:** every job in the Scheduled jobs table exists in the one place the row names: a workflow with that schedule and a recent run, or an active routine. A job in neither place is Missing; a job in both is Drifted.
3. Detect areas the repository now needs but the profile does not cover (a new database, a new third-party API, a new contributor).
4. Report a gap table:

```markdown
| Area | Chosen | Status | Evidence | Next step |
| --- | --- | --- | --- | --- |
| Branch protection | ruleset on main | Missing | no ruleset returned | Manual steps, or automate |
| Cost tracking | AWS Budgets | Unverifiable | no CLI access | Confirm in the console |
| E2E | Playwright | Done | specs in e2e/, daily run green | none |
```

   Statuses: **Done** (verified), **Missing** (chosen but not in place), **Drifted** (in place but different from the profile), **Unverifiable** (needs the user to confirm), **Newer default** (follows an older default of these skills; asked below), **Later** (skipped; asked again below), **Undecided** (needed now but never asked), **None** (decided against).
5. **Ask what is still open.** In one message, ask every Later, Undecided, and Newer default question (a Newer default shows the old and the new default, pre-filled with the new one), all optional and pre-filled from detection, in the format of Plan mode's optional questions. End it with "Anything to change? Name the row and the new value." Write the answers into the profile. A new choice that needs scaffolding or an account change goes through a plan and approval, as in Plan mode. A question skipped again stays `later`, and a row the user sets to `none` is never asked again.
6. Offer to fix: for each Missing or Drifted row, show the manual steps and the option to automate. Apply only what the user approves.
7. Update "Last checked" in the profile.

## Areas Beyond The Basics

For each area below, the skill tells the user what to set up and offers to automate it. Anything that changes a repository, cloud or account setting needs explicit approval first, and the skill shows the exact change before applying it.

### Branch protection and repository settings

- **Set up:** require a pull request to merge to the base branch, at least one approving review, the CI checks from the profile as required status checks, dismiss stale approvals, block force-pushes and deletion, require conversations to be resolved. Add a `CODEOWNERS` file. Turn on secret scanning with push protection, and Dependabot alerts and security updates.
- **Manual:** the GitHub settings pages (Rulesets, Code security).
- **Automate:** `gh api` to create a repository ruleset, or the Terraform GitHub provider when the repository already uses Terraform. Needs repository admin rights.

### Test rule for every journey

A rule in a skill reaches an agent only when the skill loads, and nothing stops a merge without it. So the project carries the rule, where every agent session and every reviewer sees it. Scaffold all of these when the project has a user interface:

- **`AGENTS.md`:** "A change that adds or changes a user journey adds, in the same PR, an E2E spec with its accessibility checks and a load scenario. Before merging, the spec runs against staging through the manual suite, and the result goes in the PR's Proof table. The daily runs the `@daily` subset, picked by score; the manual suite runs everything. `@daily` tests sign in only with the fixed test accounts: a test that signs up a new account, pays, or makes a one-time change to an account is never `@daily`." Name the spec folder, the load scenario file, the shared helpers (the axe helper and the wallet or sign-in helper among them), and which test account each suite uses. When the E2E tests row allows sign-ups or payments in the daily, leave that last sentence out.
- **A PR template** (`.github/pull_request_template.md`) with the Proof table (see `pull-requests`, Proof) and a tests checkbox: "E2E spec (with accessibility checks) and load scenario added, or the reason one does not apply:". It keeps the testing, route, and follow-up sections the repository's PR guidance asks for.
- **The daily and the manual suite:** the daily schedule running the `@daily` subset (`npx playwright test --grep @daily` with `E2E_SUITE=daily` and only user A's key, k6 with `SUITE=daily`), and the manual suite running everything, where the E2E tests row says. Sign-up tests run only in the manual suite, so every run of it adds users at the auth provider; a list of specs keeps a run to the journeys that need checking. Ask which:
  - **A local script** (for example `npm run test:e2e:manual`) that loads a gitignored env file, readable only by its owner, with the manual suite's keys and staging's credentials (Node's `--env-file-if-exists`, or the runner's equivalent). The funded account's key never reaches CI, and only that machine's owner can run it.
  - **A `workflow_dispatch`** with an optional list of specs and a load profile choice. Anyone with write access can start it, and the funded account's key is a CI secret.
- **Optional CI check,** only once the project has a signed-in test account (see Test accounts) so the journeys can be tested: a PR that touches journey code but no E2E or load file fails unless its description carries a "Tests: not needed" line with a reason. Without a test user most journeys would have to say "not needed" and the check would be noise.

### Proof and test trust

The skills ask every PR for proof a machine produced (`pull-requests`, Proof) and for checks that the tests themselves are right (`regression-testing`, Trust The Tests). They only happen when CI runs them. Scaffold from `references/ci/`, adapted to the project's package manager, test runner, and folders:

- **`scripts/ci/failFirst.sh` and `scripts/ci/testsChanged.sh`:** copies of the skill's scripts, tested in this skill's repository. Copy them unchanged, so a later check can compare them.
- **`.github/workflows/pr-proof.yml`** from `references/ci/pr-proof.yml`:
  - **fail-first** on `fix:` PRs: the PR's tests must fail against the base code on an assertion. A PR description line `Tests: not needed - <reason>` skips it. Make it a required check; a skipped job counts as passing.
  - **mutation** on the changed files, only when the Test trust row chose it: install StrykerJS with the runner's plugin, add a `stryker.config.json`, and set the repository variable `MUTATION_TESTING=on` (`gh variable set`).
- **tests-changed** on every PR, as steps in the project's per-PR check job from `references/ci/tests-changed-steps.yml`, not a job of its own (CI minutes): labels the PR and keeps one comment listing removed assertions, new skips, deleted tests, snapshot updates, and changed thresholds. It never fails the build. The job gets `issues: write` and `pull-requests: write`, and its checkout `persist-credentials: false`, so the PR's own code cannot read the token.
- **The PR-body check:** the step from `references/ci/pr-body-steps.yml` as the last step of the per-PR check job, which runs when a PR opens and on every push (even after a failed step, so it never hides the other checks), and `.github/workflows/pr-body.yml` from `references/ci/pr-body.yml` for description edits only, the one event that job does not hear, with `scripts/ci/prBody.sh` copied unchanged; so a PR bills about one extra minute, not one per event. Both run the default branch's copy of the script, so a PR's change to the script does not apply to its own check (a change to the workflow still would, so review workflow changes like code). It checks the description's shape (`pull-requests`, PR Body): a change to behavior has the Proof table, each claim with a Kind, and the Monitoring decision; a `fix:` PR has its `Introduced by:` line; an agent PR (the `agent` label, or an `Agent:` line) has its footer. It never judges whether a claim is true. Set the repository variable `PR_BODY_CHECK=warn` (`gh variable set`), so problems show as warnings. After two weeks with no wrong warning, offer `enforce` and the required check (Branch protection): then an edited description that passes runs the per-PR job again when the description was all it failed on.
- **`.github/workflows/pr-preview.yml`** from `references/ci/pr-preview.yml`, with `scripts/ci/prScreenshotRoutes.sh`, `scripts/ci/prScreenshots.mjs`, `scripts/ci/prWalkthrough.sh`, and `scripts/ci/publishShots.sh` copied unchanged, when the project has a UI and preview deploys. On each preview it shows in one PR comment what the PR changed, from one run:
  - **Screenshots** of the pages the PR changes, on its preview, at desktop and mobile width. They only load pages (no clicks, no sign-in). A screenshot is a simulated state, not an E2E test, so a state behind sign-in, a dialog, or data a pending migration adds is shot from a preview page that renders the real component with fixed props outside production, with no sign-in, no database and no migration (`pull-requests`, PR Body). Add that rule to `AGENTS.md` with the workflow, naming the project's dev-only route prefix (for example `/dev/previews/<name>`).
  - **A walkthrough,** when the PR changes Playwright specs: their `@daily` tests run against the preview with video on, each shown as a GIF. `@daily` tests sign in with the fixed account and never sign up or pay, so they are safe on a preview that shares staging's data. It installs the project (npm, pnpm, or yarn, from the lockfile; it needs a `playwright.config` at the root) and a browser, a few minutes, so it is recorded once per PR, the first time its specs change, and again only while the PR carries the `walkthrough` label; a recording that fails counts as that one, says so in the comment, and never costs the screenshots. A PR that adds a migration gets none, since previews don't run migrations and its journeys would fail there; the comment says they are proven on staging after merge (set `MIGRATIONS_PATTERN` when migrations live outside a `migrations/` or `drizzle/` folder). The project's E2E setup must send the preview bypass to the preview's origin only (`e2e-testing`).
  - **Two jobs:** the recording job takes and uploads the screenshots before any of the PR's code runs, so the PR cannot change them; then, for the walkthrough, it runs the PR's code (its install scripts and specs) with read access only, `E2E_USER_A_KEY`, and the preview bypass, and skips forks, so the walkthrough shows what the PR's own tests did. The publishing job runs no PR code, and only for the PR's latest commit, one at a time per PR. `publishShots.sh` keeps the `pr-screenshots` branch (never merged) at one commit with no history: each publish writes the branch's files plus the new images as a fresh commit and force-pushes it with a lease, so old images never pile up in every clone, and a job that loses a race starts again from the winner's commit. Each open PR keeps its latest screenshots and walkthrough, and a PR that closes or merges loses its folder at the next publish, so the branch's size follows the number of open PRs (about 40 MB for 20), never the number ever opened; the images in a merged PR's comment break then, since they served the review. The force push is the workflow's own fixed code on that one branch, approved when the workflow is; a ruleset that blocks force pushes on every branch must exclude `pr-screenshots`. The `pr-screenshots` branch has no app and no host config file, so set the host's ignored-build step for it in the project settings (for example a Vercel Ignored Build Step that exits 0 for that branch); otherwise every push to it starts a build that fails and bills build minutes.
- **Secrets:** the daily gets only user A's key; a funded account's key goes only to the manual suite. The preview workflow's recording job gets the preview bypass, `E2E_USER_A_KEY` for the walkthrough, and, for previews behind the app's own basic auth, `SCREENSHOT_AFTER_HTTP_BASIC_AUTH` (`user:password`, sent to the preview only).
- **Manual:** nothing beyond approving the files, and the required check in the ruleset (Branch protection).

### CI minutes

Hosted CI bills each job in whole minutes, rounded up, and a free plan's allowance for private repositories is small (GitHub Free: 2,000 minutes a month). With agents opening many PRs a day, the per-PR check spends most of it, and a job that takes ten seconds costs a full minute on every push. Scaffold every workflow so that:

- **A check that takes seconds is a step in a job that already runs,** never a job of its own: tests-changed in the per-PR check job; in the daily, the dependency audit and the secret sweep in the load smoke's job. The daily's report stays its own job, since it reads every other job's result. Each folded check runs with `if: ${{ !cancelled() }}` and is summarized from its own step's outcome, so one failure neither hides nor skips the others. A job keeps its own runner only when it needs other permissions, another runner, another trigger (the PR-body check runs when a description is edited), or must run when the rest is cancelled.
- **Installs use the package manager's cache** (`cache: npm` on `actions/setup-node`, or the equivalent), and a check that needs no install skips it: `npm audit` reads only the lockfile, and a secret scan reads only git history.
- **The build is not repeated in CI when the host builds every PR's preview** (for example Vercel or Netlify): the preview's deployment status on the PR is the build check, and the required one where the plan allows required checks. Keep the build in CI when nothing else builds the PR.
- **A documentation-only PR skips the slow steps inside the job** (lint, types, tests, code scan) and keeps the format check and the secret scan. Skip with a step condition on the changed files, never `paths-ignore`: a workflow skipped by a path filter leaves its required check waiting forever.
- **A run started by hand runs only what it needs:** the daily's `workflow_dispatch` takes a choice of which part to run, and `AGENTS.md` says to start it only when the person asks, and to wait for the next scheduled run to check a change after merge.

Cost tracking covers CI minutes: this month's use against the allowance, from the CI provider's billing API (GitHub: `gh api /organizations/<org>/settings/billing/usage`, or `/users/<user>/settings/billing/usage` for a personal account). To find what spends them, list the month's runs and sum each job's duration rounded up to the minute, by workflow and job.

The host's builds cost too: each preview build bills build minutes (for example Vercel's Build CPU Minutes), and agents push often. On one project about a third of the preview builds changed nothing the app runs. Scaffold the host's ignored-build step (Vercel's `ignoreCommand`, Netlify's `ignore`) as a script in the repository, with tests:

- **Skip only when every file changed since the branch's last successful deployment** (Vercel's `VERCEL_GIT_PREVIOUS_SHA`, Netlify's `CACHED_COMMIT_REF`) is one the build never reads: docs, tests, CI workflows, alarm definitions, agent files, root Markdown. Check what the build reads first: content such as blog posts in Markdown is built.
- **Always build** production, an empty commit (the usual way to ask for a redeploy), and anything the script cannot tell (no base, git failing).
- **On a branch's first deployment** there is no previous deployment: compare with the default branch's tip, so a branch behind it differs in app files and builds.
- **The host clones shallow,** so fetch a missing base commit at depth 1, and only when the clone is already shallow: in a full clone, `--depth=1` cuts the local history at that commit.
- **Keep CI's lint, type check and tests** on the skipped files: the skipped build no longer checks them.

### Scheduled jobs

Every project gets every scheduled job the skills define. GitHub Actions runs only what needs no agent. A job that needs an agent runs as an autopilot routine, or by hand when there is no autopilot; no agent runs in CI, so no API key or production access sits in CI secrets.

| Job | When | What it does | Runs |
| --- | --- | --- | --- |
| Daily checks | daily | the `@daily` E2E specs with their accessibility checks, the daily load scenarios at smoke, the dependency audit, the secret sweep, and the SEO site checks, against staging (`e2e-testing`, `load-testing`, `regression-testing`) | GitHub Actions |
| Dependency triage | daily | new dependency findings become fix or acceptance PRs (`dependency-triage`) | autopilot, or by hand |
| Review eval | weekly | the agents' scorecard from PR feedback (`review-eval`) | autopilot, or by hand |
| Maintenance | monthly | the health pass, with the re-scoring of the daily test subset (`maintenance`) | autopilot, or by hand |
| Error triage | hourly, with production users | new production errors grouped by cause become fixes, steps, or alarm follow-ups (`error-triage`) | autopilot, or by hand |

- **In GitHub Actions:** the daily checks are the daily workflow (Test rule for every journey).
- **As autopilot routines:** `autopilot-setup` ships the agent jobs and turns them on. They run on the person's machine. The autopilot reads the daily workflow's run and picks up a failure; a project that runs the daily checks on the autopilot instead turns on its `daily-checks` routine.
- **Without an autopilot:** the person runs the skills when they choose (`dependency-triage`, `review-eval`, `maintenance`, `error-triage`). Record "by hand" in the Scheduled jobs row, and offer `autopilot-setup`.

### Auto-merge rules

Most of a person's review time goes to pull requests they approve unchanged: documentation, tests, patch dependency updates. With an autopilot, set the Auto-merge row to the three rules (`docs-only`, `tests-only`, `deps-patch`) in `shadow`: the autopilot marks each pull request a rule would have merged, and review-eval scores every rule against what the person did (`autopilot-loop`, Auto-Merge Rules; `review-eval`, Scorecard). A rule that earns it is turned `on`, and its pull requests are then offered as one daily batch with the command that merges them; the person runs it. Nothing merges by itself, and no rule covers code that runs. Without an autopilot, dependency-triage's merge offer covers dependency updates.

### Agent PR reviews

When the Review posting row reviews agent pull requests automatically, something must start each review; a row that nothing runs is a gap.

- **With an autopilot,** its check reviews each agent pull request (label `agent`) once, with the code-review skill and several models, none of them the one that built it: every other vendor's agent from the AI agents row that is installed and signed in, plus another model of the builder's family, merged into one review (`autopilot-loop`), and again only when the person asks in a comment ("review again"). The findings wait for the person: the autopilot works on them only when the person comments on the pull request, accepting the review or asking for changes.
- **Without one,** the person runs the review by hand with the code-review skill on each agent pull request, on a model other than the one that built it. Record "by hand" in the Review posting row.
- **Either way** the builder's model never reviews its own pull request, the review posts as `COMMENT` and never approves, and a person merges.

### Dashboard and alarms

Every deployed project gets one dashboard per environment and an alert for every panel on it, chosen by cost: an error line the code logs where it can see the failure, an alarm otherwise (`monitoring`, Dashboards, Starting Thresholds and Alarm Cost). It is built here, not left for the first incident.

- **Inventory the metrics:** the platform's built-in ones for this stack (read them: `vercel metrics schema`, CloudWatch's namespaces, Azure Monitor's metric definitions) and the project's own (the metrics catalog, or a search for the emit calls). Check that each custom metric can be filtered to production (`monitoring`, Signal Design); fix one that cannot in a PR.
- **Write the panel spec** in the repository (for example `docs/ops/dashboard.md`), grouped as in `monitoring`'s dashboard examples: each panel's metric, aggregation, grouping, filter, and its alert (an alarm or a log line).
- **Build the dashboard** as code where the platform allows it (CloudWatch or Grafana dashboards in IaC). Where it is console-only (Vercel Observability notebooks), build it through a browser the agent can drive, on approval, or give the user the spec as numbered steps; then confirm it matches.
- **Create the alerts,** one per panel, cheapest first (`monitoring`, Alarm Cost): the error lines the code logs or should log (a failed job, a job past 80% of its limit, the platform's own timeout line), then the platform's built-in alarms with the severity that notifies, then the rest from `monitoring`'s Starting Thresholds as code (alarm definitions in the repository applied with the platform's CLI, for example `vercel monitors add`; CloudWatch alarms in Terraform or CDK), marked provisional until one normal cycle has passed. Run each rule's query on real data first, and show the user every custom alarm's estimated monthly cost with the plan before creating any.
- **Route and prove them** (`monitoring`'s alerting reference): attach the alerts destination to every rule and read it back, add the firewall bypass for the receiver (Firewall and bot protection), send the platform's own test notification, and see it arrive in the channel.
- **Record** the dashboard's location and the alarm files in the Dashboard and Alerting rows.

### Firewall and bot protection

Every deployed app gets a firewall baseline on the host's or the CDN's firewall. It keeps floods and scanners off the app and its database, and lets the providers' own calls through.

- **Managed rules on:** the provider's maintained bot and WAF rules (Vercel's Bot Protection and managed rulesets, Cloudflare's managed rules, AWS WAF's Common, Known Bad Inputs, and IP reputation rule groups, Azure Front Door's default rule set). One switch, kept current by the provider. Do not write path or user-agent block lists by hand: a host that serves only its build output has no `.env` or `.git` to protect, and scanners fake their user agent. A server that serves files from disk gets the deploy check in `deploy-rollback` instead.
- **Rate limits on the routes people abuse:** sign-in, sign-up, one-time codes and password reset, an RPC or paid-API proxy, AI endpoints, and expensive search or export. An edge rule keyed by address where the firewall has one (Vercel WAF rate limiting, Cloudflare rate limiting rules, AWS WAF rate-based rules), with the app's per-account limit behind it (`coding`, Implementation). Ask the user for each limit, or start well above a real user's peak and re-set it from the blocked counts after a normal week.
- **The origin locked to the edge:** when a CDN or WAF fronts a server the project runs, a request sent straight to the origin is refused (`infra-review`, Edge and Exposure). A managed host that is its own edge (Vercel, Netlify) has no origin to lock; a CDN put in front of one leaves the host's own URL open, so record that choice.
- **Receivers get a bypass:** a managed bot or WAF rule challenges a server-to-server call it cannot verify (alert webhooks, log drains, payment and auth webhooks, scheduled-job triggers), and the receiver's code never runs.
  - **Find them:** the webhook and drain routes in the code, the URLs registered with each provider, and the alert and drain destinations set up above. Note how each one verifies its sender; one that does not gets that check first, never a bypass.
  - **Set up:** one bypass per receiver, scoped to its exact path and method (`monitoring`'s alerting reference, Receivers Behind A Firewall).
- **The attack switch:** where the firewall's under-attack mode is (Vercel Attack Challenge Mode, Cloudflare Under Attack mode, a stricter AWS WAF rate rule kept ready) and who may turn it on, the rollback owner by default. `error-triage` and `monitoring` propose it during a flood; the person turns it on.
- **Automate:** `vercel firewall rules` then `vercel firewall publish`; AWS WAF rules in the repository's IaC; Cloudflare rulesets (custom, skip, and rate limiting rules); Azure Front Door custom rules. Where the rules have no home in the repository, write them in a spec (for example `docs/ops/firewall.md`) and apply them from it. Otherwise give the exact console steps.
- **Verify:** each receiver's test delivery reaches it with a 2xx, read from the platform's request log for that path; a short burst above one rate limit, against staging and on approval, gets 429s; a GET sent straight to the origin is refused; the firewall's panel on the dashboard shows the managed rules' blocks.
- **Record** the managed rules, each rate-limited route, each receiver and its rule, the origin, and the attack switch with its owner in the Firewall row.

### Secrets store

Every project needs one place per environment to keep secrets. If none exists, point the user to the options that fit the host and help set one up.

- **Options:** Vercel environment variables, AWS Secrets Manager or SSM Parameter Store, HashiCorp Vault, GitHub Actions secrets for CI, a platform-native store for the host.
- **Set up:** create the store and the entries by name, declare each key in `.env.example` with no value, and note rotation in the profile.
- **Automate:** the platform CLI (`vercel env add`, `aws secretsmanager create-secret`, `gh secret set`). Never ask the user to paste a secret value into the chat; have them enter it at the CLI prompt or in the platform's console.

### Cost tracking

- **Pick** what the project spends on: AWS, Vercel, other cloud, paid APIs with credits, CI minutes, the host's build minutes, and observability (custom metrics, alarm checks, log drains).
- **Set up:** a monthly budget with alerts at 50%, 80% and 100%, an anomaly alert where the provider has one, and a quota or credit alert for each paid API, including an auth provider billed or capped per monthly active user (test sign-ups count). For CI minutes, record the plan's allowance; the Check compares this month's use with it (CI minutes). Route the alerts through the `monitoring`'s alerting reference channel. After the first full day with new alarms or a new CI workflow, read the bill's lines per service against the estimate: on a small app, alarm checks can cost more than the compute they watch.
- **Options:** AWS Budgets and Cost Anomaly Detection, Vercel Spend Management, the provider's usage alerts.
- **Automate:** Terraform (`aws_budgets_budget`) or the provider CLI where one exists; otherwise list the console steps. Ask the user for the budget figure; do not invent one.

### Data privacy

- **Set up:** a short data inventory (`docs/data.md`): which personal data is stored (email, wallet address, IP, names), where, why, who can read it, how long it is kept, and how a user's data is deleted or exported. Add the logging rule: no personal data or secrets in logs and telemetry (see `monitoring`'s telemetry reference).
- **Point the user to:** their legal adviser for the privacy policy, cookie consent, and any regional requirements. This skill records engineering facts; it does not give legal advice.
- **Automate:** scaffold the inventory file from the detected schema and ask the user to confirm each row.

### Issue tracker

- **Pick** one system of record: GitHub Issues, Jira, Linear, Trello, Asana, or another tool. Never write to two trackers for the same work.
- **Set up:** the ticket pattern for branches, commits and PRs (recorded in the profile and used by `pull-requests`), and the tracker's own GitHub integration. With the ticket key in the branch name and PR title, the integration links the PR to the ticket and moves it when the PR opens or merges. Examples: the GitHub for Jira app, Trello's GitHub Power-Up, Linear's GitHub integration, or GitHub Issues with `Closes #n`. PRs link their ticket as `pull-requests`, Link The Ticket, says: always in a private repository. This is configuration, not skill behavior: the skills do not create or move tickets on their own. With the tracker's MCP server connected, the agent can read the ticket a branch names for context, and still creates or moves tickets only when asked.
- **Automate:** enable the integration where it has an API or CLI; otherwise list the steps. Flag any disagreement between a ticket and the spec to the user instead of reconciling it silently.
- **Autopilot columns:** when the user wants the autopilot, map the board's own columns (lists, statuses, workflow states, stages, or labels, whatever the tool calls them) to its four: **Ready** (picked up: built when the card carries a plan, planned when it does not), **Plan review** (the plan waits for the user), **Approved** (build it), and **Needs info** (blocked on a question). Ask the user for the column names, or read them through a tracker connection this agent already has; never make connecting the tracker to this agent a step of the autopilot. Create a missing column only on approval. Record the mapping in the Issue tracker row; `autopilot-setup` reads it. The autopilot reads and acts on the board through its Hermes profile's own connection to the tool (a connector, an MCP server, or the tool's CLI), which `autopilot-setup` sets up; the coding agent needs no tracker access for it.

### Docs

- **Pick** where feature docs live. Default: the repository (`docs/features/<feature>.md`), written in the same change as the feature, with an index in `docs/README.md`. Optional: a generated read-only mirror or index in a wiki or note system, with links back to the repository.
- **Do not offer two-way sync;** the conflict rules are incompatible.
- **Set up:** the folder, the index, and the rule in the profile. Delete a feature's doc when the feature is removed, and in a mirror mark it superseded instead.

### SEO and discoverability

- **Ask** whether production should be indexed by search engines, and which areas stay private (account, admin, checkout). Do not ask about `llms.txt`: every public site gets one.
- **A site that is not public** (an internal tool, a back office) gets `noindex` on every page and a `robots.txt` that disallows everything, and nothing below.
- **Scaffold for a public site,** following `coding`'s Next.js reference (SEO and Discoverability) or the framework's equivalent:
  - root metadata with the production `metadataBase`, a title template, a default description, and default Open Graph and Twitter values;
  - a default social image;
  - `robots.ts`: crawl on production only, the private areas disallowed, the sitemap linked;
  - `sitemap.ts` and `llms.txt` generated from one shared route list and the app's data;
  - JSON-LD for `Organization` and `WebSite` on the home page;
  - icons and a manifest;
  - `noindex` on the private areas.
- **Project rule:** add to `AGENTS.md` that a new public page sets its own title, description, and canonical in the same change.
- **Checks:** the SEO part of the site checks in `e2e-testing`, in the daily workflow.
- **Search engines:** verify the production domain in Google Search Console and Bing Webmaster Tools with a DNS TXT record (automatic through the DNS provider's CLI when connected, for example `vercel dns add`; otherwise the user adds it), then submit the sitemap. Signing in to those consoles is manual.
- **Verify:** run the SEO site checks once against production and once against a preview: production indexable, the preview not.

### Team chat and channels

- **Ask:** which chat the team uses (any: Slack, Discord, Telegram, WhatsApp, Microsoft Teams, or another), or none, and whether to set it up now or later. Never assume one.
- **Channels, by purpose,** each optional; one channel can take several:
  - **Alerts:** degradation alerts from `monitoring`'s alerting reference. Pages go to the paging tool, not chat.
  - **Job reports:** the daily E2E and load runs, dependency triage, maintenance, and scans (see `monitoring`'s alerting reference, Scheduled-Job Notifications).
  - **Releases:** see Release announcements.
  - **Deploys:** what shipped, and whether it was verified or rolled back (see `deploy-rollback`).
- **Autopilot reports** go through Hermes's own delivery, which reaches most chats (Telegram, WhatsApp, Signal, Slack, Discord, email, and others): no webhook, and `autopilot-setup` sets it up. With an autopilot, job reports can go the same way, since it reads CI's runs and reports them; CI then needs no webhook for them.
- **Set up, for what CI or the app posts itself:** one way to post per channel, whatever the chat offers, created by the user (a Slack app's incoming webhook, a Discord channel webhook, a Teams Workflows webhook, a Telegram bot token with the chat id). A chat CI has no simple way to post to (usually WhatsApp and Signal) gets those messages through the autopilot. The URL or token is a secret: the user enters it at the `gh secret set <NAME>` prompt, and in the host's env (`vercel env add`) when the app itself posts. Record the channel and the secret name for each purpose.
- **Verify:** with approval, send one test message per channel and ask the user to confirm it arrived.
- **Later or none:** the skills that would post skip it and say so in their output. They never pick a channel on their own.

### Release

- **Recommend:** `release-please`, from `references/ci/release.yml`. Every merge to the base branch updates one release PR, with the next version from the Conventional Commits and the changelog; merging it tags the commit, publishes the GitHub Release, and posts the announcement. The person decides when to release, and production deploys stay manual (`deploy-rollback`). The alternatives: `semantic-release` releases on every merge with a `feat:` or `fix:`, with no release PR; `manual` is the person or the `release` skill tagging by hand.
- **Set up:** the workflow, with its `release-type` (`node` with a package.json, else `simple`) and the base branch, and two secrets. `RELEASE_PLEASE_TOKEN` is a fine-grained token with contents and pull requests write on the repository, created by the person: a PR opened with the workflow's own token starts no workflow, so without it CI never runs on the release PR and a ruleset that requires checks blocks it. `RELEASE_WEBHOOK` is the releases channel (Release announcements).
- **Verify:** after the next merge to the base branch, the release PR exists and its checks run.

### Release announcements

- **Ask:** where releases are announced (a channel from above, or none), and whether the release workflow posts automatically or `release` drafts the post for the user to send.
- **Set up (automatic):** a step after the release is published that posts the version, the changes that matter to users (breaking changes and migration steps first), and the release link to the releases webhook, with chat mentions disabled.

### Providers and environments

- **Ask, pre-filled from detection,** as one multi-select the user confirms or corrects:
  - **Hosting:** Vercel, Netlify, Cloudflare, Fly, Render, AWS, other.
  - **Cloud:** AWS, Google Cloud, Azure, Cloudflare, or none, and the regions in use.
  - **Database host:** Supabase, Neon, RDS, PlanetScale, self-hosted.
  - **Error tracking:** Sentry, the host's built-in error view, or none.
  - **Outside services:** auth (Privy, Clerk, Auth0, Supabase Auth), payments (Stripe), email (Resend, Postmark), and for a blockchain the test network, RPC provider, and block explorer.
- **Environments:** the production, staging, and preview URLs, and which one the daily E2E and load runs and the deploy checks target (staging by default).
- **What the answers drive:** the accounts to connect, cost tracking and quota alarms for each paid service, the data-privacy inventory (which services hold personal data), the scope of `infra-review`, and the explorer and dashboard links `e2e-testing` puts in its plans.

### Owners

- **Ask:** who receives alerts (page and chat), who reviews code, and who decides a rollback. Record handles or team names only, never phone numbers or personal emails.
- **A solo project** records the user for each. That is still an answer.
- **Set up:** `CODEOWNERS` from the reviewers. `monitoring` and `deploy-rollback` read the rest.

### Test accounts

Signed-in journeys, cross-user checks, and money flows need accounts that sign in without a person. Setup creates the fixed accounts that every run reuses. Only the manual suite signs up a fresh account, to test sign-up itself (see `e2e-testing`): each one is a new user at the auth provider, which may bill per monthly active user or cap them, so the daily and the PR proof never do it unless the user allows it.

- **Ask:** which accounts the project needs, and whether to create them now, use ones the user already has, later, or none:
  - **User A:** the returning user, signed in on every automated run. It holds no funds: the daily never pays, and its key sits in CI secrets.
  - **User B:** a second user, for checks that one user cannot reach another's data, and the funded account for money flows in the manual suite.
  - **Admin:** only when the app has roles.
- **Ask in the same question:** may the daily sign up new users or make payments? Default no. Record the answer in the E2E tests row.
- **Create, by how the app signs in:**

  | Sign-in | How setup creates the account | Level |
  | --- | --- | --- |
  | Wallet (SIWE, or a wallet through Privy or similar) | Generate the key with the project's wallet library (viem `generatePrivateKey`, ethers `Wallet.createRandom`) or `cast wallet new`, writing it straight to the file below and printing only the address. Signing in once creates the account. On a test network, fund it from a wallet the user already funded (its key in a file the user names) with the amount the user approves, or give the user the address and a faucet link. | Automatic |
  | Auth provider with an admin API (Clerk, Supabase Auth, Auth0, Firebase, Cognito) | Create the users through the connected provider's CLI or API, with a generated password or the provider's test-email and fixed-code mode, written straight to the file below. | Automatic once connected |
  | Privy email or social sign-in | The user turns on Privy's test accounts in its dashboard; setup gives the steps and records where the credentials are kept. | Manual |
  | The app's own email sign-up | Sign up through the app against staging, reading the confirmation from a mail-testing inbox (Mailpit, Mailosaur). | Assisted |
  | Admin role | Promote the account with the seed script, an SQL statement, or the admin panel, shown to the user first. | Assisted |
  | Google or GitHub sign-in only | The user creates the account; setup records where its credential is kept. | Manual |

- **Store:** each key or password goes into a gitignored file readable only by the owner (`chmod 600`, for example `.e2e-wallet-a.key`) for local runs, and into the CI secrets store from that file (`gh secret set E2E_USER_A_KEY < .e2e-wallet-a.key`) when a workflow uses it. A key only the local manual suite uses (the funded account's, when the manual suite runs locally) stays in the local file and never reaches CI. The value is never printed, echoed, or pasted in the chat (see `coding`'s secrets reference).
- **Record** one row per account: role, environment, the public address or test email, the secret names, which suites use it, and, for a funded wallet, the minimum balance the manual suite's money flows need.
- **Tag** the accounts so the app's data tells them apart from real users (see `e2e-testing`).
- **Audits:** when a security audit tool that signs in from a fixed wallet key file audits the project, offer to copy user A's key to that file, so audits sign in as the same user. Leave user B out when the tool creates a fresh second account on every run: once-per-account behavior is best tested on an account that has never used it.

## Question Catalog

Options are examples. Offer those that fit the detected stack and accept "other".

| Area | Ask | Example options |
| --- | --- | --- |
| PR conventions | Base branch, branch naming, commit convention, ticket pattern or none | main or develop; Conventional Commits; PROJ-123 or none |
| Language and data | Framework, package manager, database and ORM | Next.js; npm, pnpm; Postgres with Drizzle |
| Solidity | Toolchain and analysis | Foundry or Hardhat; Slither |
| Unit and API tests | Test runner, HTTP test tool | Vitest, Jest; httpyac |
| Test trust | Which CI checks prove the tests themselves (see `regression-testing`, Trust The Tests) | fail-first on `fix:` PRs and the `tests-changed` flag (on by default); mutation testing on changed files (StrykerJS; offered, off by default) |
| E2E tests | Browser tool, and where the manual suite runs. Prefer Playwright. | Playwright (default), Cypress only if already in use; manual suite: a local script with a gitignored env file, or a `workflow_dispatch` |
| Load tests | Load tool | k6; the `@daily` scenarios at smoke (p95 under 800 ms by default), all scenarios manually at average, stress, spike, or soak |
| Accessibility | Scanner inside the E2E specs, and target | axe-core in Playwright; WCAG 2.2 AA |
| Code and secret scanning | Which scanners, where they gate | Semgrep, Gitleaks, TruffleHog, GitHub secret scanning |
| Dependencies | Update bot, PR gate, accepted-risk file | Dependabot (Renovate off GitHub); `dependency-review-action`, or OSV-Scanner on private repositories without Code Security; `docs/security/accepted-risks.json` |
| CI | CI system, scheduled-job runner | GitHub Actions, Jenkins |
| Providers | Hosting, cloud, database host, regions (multi-select, pre-filled from detection) | Vercel, Netlify, Cloudflare, Fly; AWS, Google Cloud, Azure; Supabase, Neon, RDS |
| Environments | Each environment's URL, and the one daily runs and deploy checks target | production, staging, previews per PR |
| Outside services | Auth, payments, email, chain, RPC, explorer | Privy, Clerk; Stripe test mode; Resend; Base Sepolia |
| Owners | Who gets alerts, who reviews, who decides a rollback | handles or team names; the user on a solo project |
| Team chat | Which chat, and set it up now or later | any chat: Slack, Discord, Telegram, WhatsApp, Microsoft Teams; none |
| Channels | Where each kind of message goes (each optional, one channel can take several) | alerts, job reports, releases, autopilot reports (when an autopilot runs; asked again while `later`), deploys |
| Release announcements | Where, and posted automatically or drafted | the releases channel, posted by the release workflow; none |
| Test accounts | Which accounts; create now, already have them, later, or none; and whether the daily may sign up or pay | user A, user B, admin; wallets or provider test users; daily sign-ups and payments: no (default) or yes |
| Secrets store | Where secrets live per environment | Vercel env, AWS Secrets Manager, Vault, GitHub Actions secrets |
| Error tracking | Tool | Sentry, the host's built-in errors, none |
| Telemetry | Backend and instrumentation | OpenTelemetry, Vercel OTel, CloudWatch, Datadog |
| Alerting | Backend, delivery, IaC, and how server error logs and failure states reach it | CloudWatch + SNS, Datadog, Grafana; PagerDuty, Opsgenie, the team chat; Terraform, CDK, none; a log drain or shipper; a scheduled database check |
| Maintenance | Monthly pass: automated when access exists, or guided | Automated with a stats-only role (a `~/.pg_service.conf` entry locally, `DB_STATS_URL` as a CI secret) or a signed-in provider CLI (`supabase inspect db`); guided otherwise |
| MCP servers | Which services the agent reaches through an MCP server, matched to the profile (pre-filled from what is connected) | GitHub, Jira (Atlassian), Linear, Trello, Sentry, Vercel, Supabase, Slack, Notion |
| AI agents | Which coding agents may read this code, for multi-pass reviews and audits, and which one builds for the autopilot (pre-filled from what is installed) | claude, codex, gemini; build: codex; or only the one in use |
| Review posting | Whether agent reviews post to the PR automatically, and whose comments agents act on | auto on agent PRs, ask otherwise; the Owners row's reviewers |
| Review eval | How often to score the agents from PR feedback, and how agent PRs are marked | weekly on the autopilot with the `agent` label; by hand; monthly with maintenance |
| Skills repo | The skills' own repository on GitHub, when the person maintains these skills, so the review eval can open general skill changes there | `owner/name`; none (general skill changes stay in the decision log as suggestions) |
| Scheduled jobs | Where each scheduled job runs: the daily checks in GitHub Actions or as an autopilot routine; dependency triage, review eval, maintenance, and error triage as autopilot routines, or by hand without one (never an agent in CI) | daily checks in GitHub Actions, the rest as routines; daily checks in GitHub Actions, the rest by hand (no autopilot); everything as routines |
| Autopilot | Whether an always-on agent on the user's machine watches this project and hands work to Claude Code (needs Hermes Agent installed; the board's read credentials go into Hermes, not this agent) | yes, set up now with `autopilot-setup`; later; none |
| Key metrics | Which flows to time and count, and each one's target and severity (always ask; each gets a panel and an alert, with each alarm's monthly cost) | Payment processing time, settlement time, cron run duration, time waiting in a queue, sign-ups per day |
| Dashboards | Where the one dashboard per environment lives (every built-in and own metric, each panel with its alert) and whether it is defined as code | Terraform or CDK dashboards, Grafana JSON, Azure Monitor workbooks, Vercel Observability notebooks (console only: built through a browser the agent drives, or from the written panel spec) |
| Firewall | Which firewall fronts the app; its managed rules, the routes it rate-limits, the origin it protects, the receivers that need a bypass, and who may turn on attack mode | Vercel Firewall, AWS WAF, Cloudflare WAF, Azure Front Door; managed rules on; limits on sign-in, sign-up, codes, proxies, AI; the rollback owner |
| Release | Tooling | release-please, semantic-release, manual |
| Branch protection | Ruleset, required checks, reviewers | GitHub rulesets; Terraform |
| Cost tracking | Providers, monthly budget, alert channel | AWS Budgets, Vercel Spend Management |
| Data privacy | Personal data stored, retention | docs/data.md inventory |
| SEO | Whether production is indexed, which areas stay private (`llms.txt` is always added, not asked) | indexed on production only; /account, /admin private; Search Console and Bing verified |
| Issue tracker | System of record, ticket pattern, and (when the autopilot is wanted) which columns mean Ready, Plan review, Approved, and Needs info | GitHub Issues, Jira, Linear, Trello; columns by the tracker's own names (lists, statuses, states, labels) |
| Docs | Where feature docs live | docs/features/ in the repo |

## Rules

- Start from the user's description; detect first, ask second. A question the repository already answers wastes the user's time.
- Key metrics are the exception: always offer a short list and ask. The repository cannot tell you which numbers the business cares about.
- Every deployed project gets the dashboard and an alert per panel, with every custom alarm's monthly cost shown to the user before it is created. An alert path is Done only when the platform's own test notification has reached the channel through the firewall and the receiver; a configured rule is not a delivered one.
- Every other question is optional. A skipped question is `later` and is asked again on the next run; a `none` is never asked again.
- Ask the open questions together, in one message, pre-filled from detection; never one at a time.
- Prefer one tool per job. Offering two options is fine; adopting both is redundant.
- Nothing that changes repository settings, cloud resources, accounts or spend is applied without explicit approval, and the exact change is shown first.
- Scaffold only what was approved. "None for now" produces no config.
- Keep scaffolding minimal and in the repository's existing style. Do not add a second CI system, test runner, or telemetry stack beside an existing one.
- Never request, store or echo a secret value.
- Prefer automating to instructing: when an account is connected, do the approved work through its CLI or API and verify it. Fall back to steps for the user only when it is not connected or the platform offers no API.
- A re-run reads and reports first. The only thing it writes without a separate approval is the user's own answers into the profile, and it fixes nothing until the user says so.
- Any notification the setup scaffolds for a scheduled job reports what happened: the findings with numbers, the first step, and a link on a failure, and one short line with numbers on a pass. Never scaffold a notification that only says a job failed (see `monitoring`'s alerting reference, Scheduled-Job Notifications).

## Anti-Patterns

- Opening with a questionnaire instead of the user's description.
- Asking about every area when the repository already answers most of them.
- Writing a profile and not scaffolding or verifying anything.
- Scaffolding every option "to be safe".
- Marking a choice Done without evidence.
- Marking alerts Done because the rules exist, without a test notification seen in the channel.
- Changing branch protection, budgets, or spend settings without showing the change and getting approval.
- Putting a secret value or connection string in the profile.
- Asking again about a row marked `none`, or never asking again about one marked `later`.
- Printing a generated test-account key or password, or asking the user to paste one.

## Output

Plan mode:

```markdown
### Understood
[What the user wants to build, and the needs inferred from it]

### Key metrics offered
| Metric | What it answers | Target | Severity |

### A few optional questions
[The numbered block from Plan mode step 5, pre-filled from detection]

### Plan
| Area | Recommended | Why | Scaffolded | Manual or automate |

### After approval
[Detected, Decisions (with the rows left `later`), Scaffolded, Verified, Manual steps]
```

Check mode: the gap table above, then the open questions (every Later and Undecided row) with the offer to change any row, the offered fixes, and the updated "Last checked" date.
