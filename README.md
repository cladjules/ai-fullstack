<div align="center">

<img src="docs/assets/banner.svg" alt="ai-fullstack: your AI coding agent, working like a senior fullstack engineer" width="100%">

<br>

[![CI](https://github.com/cladjules/ai-fullstack/actions/workflows/ci.yml/badge.svg)](https://github.com/cladjules/ai-fullstack/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-3B82F6)](LICENSE)
[![Hermes autopilot](https://img.shields.io/badge/Hermes-autopilot-7C3AED)](#-on-autopilot-with-hermes-or-github-actions)
[![Claude Code plugin](https://img.shields.io/badge/Claude%20Code-plugin-D97757)](#-quick-start)
[![Codex plugin](https://img.shields.io/badge/Codex-plugin-10A37F)](#-quick-start)
[![Multi-model reviews](https://img.shields.io/badge/reviews-multi--model-F472B6)](#-the-work-that-gets-skipped-after-the-code)
[![Evals on real data](https://img.shields.io/badge/evals-real%20data-A78BFA)](#-evals)
[![18 skills](https://img.shields.io/badge/skills-18-22C55E)](#%EF%B8%8F-commands)

**Setup · Code · Review · Test · Load test · Monitor · Alert · Fix production**<br>
On autopilot with Hermes or GitHub Actions · checked by several models · evals that learn from every shipped bug

</div>

---

Your agent writes the feature in minutes. Then nobody adds the alarm, nobody load-tests it, nobody checks the query plan, and nobody reads the production logs until a user complains.

**ai-fullstack** gives Claude Code and Codex the rest of the job: 18 skills that work like a senior fullstack team, from project setup to production. Run them by hand, or put the whole loop **[on autopilot with Hermes or GitHub Actions](#-on-autopilot-with-hermes-or-github-actions)**. You approve, merge, and deploy; a [guard](#%EF%B8%8F-guardrails) checks every command the agent runs.

<table>
<tr>
<td width="33%" valign="top">

**🤖 On autopilot with Hermes or GitHub Actions**

An always-on Hermes profile runs everything an AI agent does: it turns the cards on your board into pull requests, reviews them with other models, answers your comments, and triages production errors every hour. GitHub Actions runs the checks that need no agent, on every PR and every day.

</td>
<td width="33%" valign="top">

**🧠 Checked by several models**

The model that wrote a pull request never reviews it: the review runs on your other models (Claude, Codex, and their families). A risky change, such as money, auth, or a migration, gets three independent passes, each on a different model, one of them an adversarial security pass.

</td>
<td width="33%" valign="top">

**📊 Evals that make it better**

Every shipped bug is traced to the pull request that caused it. A weekly [eval](#-evals) finds why the agent missed it, writes a better rule, and replays the original task with the old rule and the new one. You approve the change; the agent never edits its own rules.

</td>
</tr>
</table>

## 🤖 On autopilot with Hermes or GitHub Actions

GitHub Actions runs the checks that need no AI agent. Everything an agent does runs on Hermes, on your machine, or when you run the skill yourself, so no API key or production access ever sits in CI. Neither one merges or deploys: you do.

| What | Runs on | Without Hermes |
| --- | --- | --- |
| Tests and scans on every PR, fail-first proof, screenshots, recorded walkthroughs | ⚙️ GitHub Actions | the same |
| Browser and load tests on staging, the dependency audit, the secret sweep, every day | ⚙️ GitHub Actions | the same |
| Review of each agent PR by models other than the one that built it | 🤖 Hermes | `/ai-fullstack:code-review 42` |
| Production errors triaged every hour | 🤖 Hermes | `/ai-fullstack:error-triage` |
| Dependency alerts, daily | 🤖 Hermes | `/ai-fullstack:dependency-triage` |
| The eval, weekly | 🤖 Hermes | `/ai-fullstack:review-eval` |
| Database health, monthly | 🤖 Hermes | `/ai-fullstack:maintenance` |
| Cards on your board turned into pull requests, review comments answered, failing CI fixed | 🤖 Hermes | You ask your agent |

### Hermes autopilot

[Hermes Agent](https://github.com/NousResearch/hermes-agent) is an open-source, always-on agent runtime from Nous Research. ai-fullstack ships a ready-made Hermes profile: install it once per project and it runs the loop for you. Hermes keeps the schedule and talks to you; the coding agent you name does the work (Claude Code, Codex, Hermes's own model, or another), with these skills and the guard. No model is fixed.

<img src="docs/assets/autopilot-jobs.svg" alt="What the autopilot does. When you move a card to Approved, it builds it from the plan, writing the code, the browser test, the load scenario and the alarms together, and you get a pull request reviewed by other models. When you add a card with no plan, it writes a plan and comments it on the card, and waits for you to approve it. When you comment on its pull request, it changes the code and replies in each thread within about a minute. When CI fails on its pull request, it reads the failed checks, fixes the cause and pushes, never weakening a test. When it opens a pull request, several models that did not write it review it and one merged review is posted, and the findings wait for you. When last night's test run fails, it decides regression, flake or environment and opens a fix with a regression test. Every hour it groups production errors by cause and opens a fix pull request, a configuration step or a missing-alarm follow-up, reporting a P1 at once. Every day it triages new advisories into a fix or a dated acceptance, and triages a failing Dependabot pull request by whether the bump caused it. Every month it checks database health and proposes the indexes that are missing. Small green pull requests are only marked, or offered in one daily batch; nothing merges or deploys without you." width="100%">

- 📋 **Your board drives it.** A card in Ready that carries a plan (steps or acceptance criteria) is built into a pull request. A card without one gets a plan for you to approve. Trello, Jira, Linear, or any tracker it can connect to.
- 🧩 **It builds a journey in parallel.** One agent writes the code while others write the browser test, the load test, and the alarms from the same plan; then the queries, the docs, and the security of the change are checked against the code.
- 💬 **It answers your review.** Comment on its pull request: within about a minute it makes the change and replies in the thread. It listens to its pull requests for reviews, comments, failing CI, and conflicts instead of waiting for the next check.
- 🧺 **Small PRs in one batch.** Docs-only, tests-only, and patch-dependency PRs are first only marked, while the eval checks you'd have merged them unchanged; once a rule has earned it, they come as one daily "merge all?" list you run. Nothing merges by itself.
- 🔥 **It watches production.** Every hour: errors grouped by cause, fix PRs, and a rollback proposal for a P1.

```text
/ai-fullstack:autopilot-setup
```

It shows every command before running it, and the jobs stay paused until you start them. **Needs:** Hermes 1.0 or later, `gh` and the coding agent you name signed in (nothing extra when Hermes's own model builds), `npm run guardrails:link`, and a connection to your board. **Cost:** about 96 checks a day, most ending with nothing to do; you can slow it down.

### GitHub Actions

`/ai-fullstack:project-setup` scaffolds the workflows: the checks on every PR (tests, code and secret scans, the dependency check, fail-first proof, the PR-body check, screenshots and a recorded walkthrough of each changed journey from the preview) and the daily run on staging (browser tests with accessibility checks, the load smoke test, the dependency audit, the secret sweep). None of them runs an agent.

## 🧹 The work that gets skipped after the code

| | Usually forgotten | What the agent does | Skill |
| :-: | --- | --- | --- |
| 📈 | **Monitoring** | Every feature ships with its metrics and a dashboard, chosen while it is built | [monitoring](skills/operations/monitoring/SKILL.md) |
| 🚨 | **Alerting** | Alarms as code, routed to a page, a ticket, or chat, and test-fired after deploy | [monitoring](skills/operations/monitoring/SKILL.md) |
| 🔥 | **Reading production errors** | Errors grouped by cause every hour, each ending as a fix PR, a config step, or a missing alarm | [error-triage](skills/operations/error-triage/SKILL.md) |
| ⚡ | **Performance review** | A decision per read path (live, cached, precomputed), query plans, N+1 counts, and the right indexes | [coding](skills/coding/SKILL.md) · [code-review](skills/reviews/code-review/SKILL.md) |
| 🏋️ | **Load testing** | A load scenario for every journey; stress, spike, and soak before a launch; p95 checked daily | [load-testing](skills/testing/load-testing/SKILL.md) |
| 🏗️ | **Infrastructure review** | Single points of failure, what the internet can reach around the edge, restores that were actually tested, failover, and scaling limits, fixed as IaC | [infra-review](skills/operations/infra-review/SKILL.md) |
| ↩️ | **A rollback plan** | Migrations that add first and drop later, and a rollback written before the deploy | [deploy-rollback](skills/operations/deploy-rollback/SKILL.md) |
| 🗄️ | **Database upkeep** | Slow queries, missing, duplicate, and unused indexes, checked monthly | [maintenance](skills/operations/maintenance/SKILL.md) |
| 📦 | **Dependency updates** | Alerts judged by whether your code can reach them, then fix or acceptance PRs | [dependency-triage](skills/operations/dependency-triage/SKILL.md) |
| 🔐 | **Security** | Secret and code scanning on every PR, a firewall baseline with rate limits, a threat model for risky changes, smart-contract audits | [project-setup](skills/project-setup/SKILL.md) · [solidity-audit](skills/solidity-audit/SKILL.md) |
| 🔎 | **Auditing the code you already have** | One ranked report of what an existing project does wrong (access checks, injection, money handling, queries, tests) and what it is missing (dependency and secret scans, CI gates, alarms, backups), with evidence for each finding | [project-audit](skills/reviews/project-audit/SKILL.md) |
| 🧪 | **A test for every bug** | A regression test that fails before the fix, at the lowest layer that shows the bug | [regression-testing](skills/testing/regression-testing/SKILL.md) |
| ♿ | **Accessibility** | Accessibility checks inside every browser test, WCAG 2.2 AA | [e2e-testing](skills/testing/e2e-testing/SKILL.md) |
| 💸 | **Cost and privacy** | Cost and quota alerts, an inventory of personal data, no secrets or PII in logs | [project-setup](skills/project-setup/SKILL.md) |
| 📝 | **Release notes** | A version, a changelog, and a tag for every release | [release](skills/operations/release/SKILL.md) |
| 🧠 | **Learning from incidents** | Every shipped bug becomes an alarm, a test, and a better rule for the agent | [review-eval](skills/reviews/review-eval/SKILL.md) |

## 📈 Monitoring that catches things

Most AI-built apps ship without a single alarm. The [monitoring](skills/operations/monitoring/SKILL.md) skill gives every feature its signals and alarms before it merges, with these rules.

**What gets measured**

| Surface | Signals |
| --- | --- |
| Endpoints and Server Actions | Requests by outcome, error rate, p50/p95/p99 latency |
| Scheduled jobs | Duration, items processed and failed, time since the last success |
| Queues and webhooks | Age of the oldest waiting message, dead letters |
| Outside providers | Errors by kind, latency, credits or quota left |
| Payments and on-chain | Attempted, settled, rolled back, time to settle, reconciliation mismatches |
| Database | Query time per budgeted path, connections, lock waits, slow queries |

**What makes an alert** (starting points, re-set from real data after one normal cycle)

| Signal | Alert when |
| --- | --- |
| A money, auth, or data failure | any, in 5 minutes |
| Error rate | over 5% of at least 20 calls for 10 minutes; page above 20% |
| p95 latency | above that path's own budget (for example 800 ms for reads), never one number for every route |
| A job | it fails, runs past 80% of its time limit, or has no successful run in twice its interval |
| A queue | its oldest message waits twice the normal time, or a message lands in dead letters |
| A provider | over 10% errors, or under 20% of its credits left |
| Database | CPU over 80%, connections over 80%, a lock wait over 30 s, any deadlock, storage under 20% |
| Page speed | p75 LCP over 2.5 s, INP over 200 ms, CLS over 0.1 |

**Rules that keep alerts trustworthy**

- 🎯 **Alarm on what users feel:** errors, latency, staleness, stuck work. CPU only for the database, where it explains the rest.
- 🕳️ **Stuck work can't report itself.** A small job that only measures runs every few minutes: the oldest unfinished item, items waiting on a person, hung jobs, credits left. It has its own "stopped running" alarm.
- ⏳ **Time a flow from its own record** (created → settled), and pair it with "age of the oldest unfinished item": a payment that never settles never reports a settle time.
- 🔕 **No flapping:** a minimum sample count on quiet paths, and a gauge window at least three times its interval.
- 📟 **Severity decides the channel:** money and data loss page someone; a new alarm only posts to chat until it has stayed quiet through one normal cycle.
- 🧾 **Alarms are code, every dashboard panel has an alert, and every alarm has a price.** A log line the code already writes is the cheapest alert; an alarm's monthly cost is shown before it is created.
- 📉 **A daily report** compares p95 and error rate to last week and lists new slow queries. It only speaks up on a regression.
- 🔥 **Hourly error triage** catches what no alarm did, and adds the missing alarm.

## 🧱 Built for your stack

![TypeScript](https://img.shields.io/badge/TypeScript-3178C6?logo=typescript&logoColor=white)
![Node.js](https://img.shields.io/badge/Node.js-5FA04E?logo=nodedotjs&logoColor=white)
![Next.js](https://img.shields.io/badge/Next.js-000000?logo=nextdotjs&logoColor=white)
![React](https://img.shields.io/badge/React-087EA4?logo=react&logoColor=white)
![PostgreSQL](https://img.shields.io/badge/PostgreSQL-4169E1?logo=postgresql&logoColor=white)
![Drizzle](https://img.shields.io/badge/Drizzle-C5F74F?logo=drizzle&logoColor=black)
![Supabase](https://img.shields.io/badge/Supabase-3FCF8E?logo=supabase&logoColor=white)
![Redis](https://img.shields.io/badge/Redis-FF4438?logo=redis&logoColor=white)
![Solidity](https://img.shields.io/badge/Solidity-363636?logo=solidity&logoColor=white)
![EVM](https://img.shields.io/badge/EVM-3C3C3D?logo=ethereum&logoColor=white)
![Vercel](https://img.shields.io/badge/Vercel-000000?logo=vercel&logoColor=white)
![AWS](https://img.shields.io/badge/AWS-232F3E)
![Any cloud](https://img.shields.io/badge/%2B%20any%20cloud-64748B)
![Playwright](https://img.shields.io/badge/Playwright-2EAD33)
![k6](https://img.shields.io/badge/k6-7D64FF?logo=k6&logoColor=white)
![GitHub Actions](https://img.shields.io/badge/GitHub%20Actions-2088FF?logo=githubactions&logoColor=white)

| Stack | What the skills cover |
| --- | --- |
| **TypeScript and Node.js** | Strict types, Zod at every untrusted boundary, unit, integration, and HTTP tests (httpyac) for the API |
| **Next.js and React** | App Router, Server Components and Server Actions, static rendering and ISR, one clear owner for each cache |
| **SQL databases** (Postgres, Drizzle, Supabase) | Query plans, N+1 counts, indexes that match the filters, migrations that never break the running version |
| **Redis** | Shared caching with an invalidation plan, a TTL, and stampede control |
| **Solidity on EVM chains** | Threat models, Foundry and Hardhat tests, authorized security audits |
| **Vercel, AWS, or any cloud** | Safe deploys and rollbacks, production logs and alarms, availability and backup reviews: AWS in depth, the same method on any other cloud or managed platform |
| **Playwright and k6** | Browser tests with accessibility checks; load tests with real browsers in the mix |

## 🚀 Quick start

**1. Install** (Claude Code 2.1.275 or later):

```bash
/plugin install ai-fullstack --marketplace cladjules/ai-fullstack
```

Then merge the `permissions` block of [`guardrails/settings.snippet.json`](guardrails/settings.snippet.json) into `~/.claude/settings.json` once. Keep example env files such as `.env.example` readable: a broad `Read(**/.env*)` rule matches them too and stops headless runs from editing them.

<details>
<summary>Codex, older Claude Code versions, and the guard for Codex and Hermes</summary>

```bash
# Codex
codex plugin marketplace add cladjules/ai-fullstack && codex plugin add ai-fullstack@ai-fullstack

# Claude Code before 2.1.275
claude plugin marketplace add cladjules/ai-fullstack && claude plugin install ai-fullstack@ai-fullstack

# Once, from a checkout of this repository: the parts of the guard a plugin can't carry
npm run guardrails:link
```

</details>

**2. Set up your project:**

```text
/ai-fullstack:project-setup a Next.js shop with card payments, on Vercel, with Postgres
```

It asks a few questions, proposes a tool for each area, and once you approve, writes `docs/stack.md` (the profile every skill reads first) and sets up GitHub and CI: tests and scans on every PR, a daily run against staging, branch protection, secret scanning, and cost alerts.

Already have a project? Run `/ai-fullstack:project-audit` first: it reports what the code does wrong and what the project is missing, and fixes only what you pick.

**3. Build.** Run any skill from the [commands](#%EF%B8%8F-commands) below, or just say what you want. To hand the routine work to the autopilot: `/ai-fullstack:autopilot-setup`.

## 🔁 How it runs

<img src="docs/assets/how-it-runs.svg" alt="How it runs, all 18 skills: you set up the project (project-setup, autopilot-setup); Hermes plans each card every 15 minutes (coding); the agent builds it (coding, e2e-testing, load-testing, monitoring, deploy-rollback, regression-testing); CI checks the pull request and Hermes has other models review it (pull-requests, code-review); you release and deploy (release, deploy-rollback); CI tests staging every day (e2e-testing, load-testing, monitoring); Hermes watches production hourly and daily (error-triage, dependency-triage, regression-testing) and learns weekly and monthly (review-eval, maintenance); fixes and better rules feed the next build; project-audit, infra-review, and solidity-audit run any time, by you" width="100%">

## ⏱️ What runs when

<img src="docs/assets/what-runs-when.svg" alt="What runs when: every PR, tests, scans, fail-first, screenshots, and a review by another model; every 15 minutes, Hermes turns cards into pull requests (planning the ones without a plan), answers review comments, and fixes failing CI; every hour, production errors become fix PRs; every day, browser tests, a load smoke test, a dependency audit, a secret sweep, and dependency alerts; every week, the review eval; every month, database health; any time, any skill by hand" width="100%">

Without Hermes, the purple jobs are yours to run when you want: `/ai-fullstack:dependency-triage`, `/ai-fullstack:review-eval`, `/ai-fullstack:maintenance`, `/ai-fullstack:error-triage`. GitHub Actions never runs an agent.

## 📊 Evals

<img src="docs/assets/evals.svg" alt="Evals on real data: collect shipped bugs and review feedback, trace each bug to the pull request that introduced it, find the cause in the run's transcript, replay the task with the old rule and the new one, and you approve the change. A weekly scorecard tracks shipped bugs, reverts, fixes that did not hold, review rounds, approvals with no changes, misses by kind, and cost per merged PR" width="100%">

No benchmark of planted bugs: no real project has an answer key. The eval scores the agents on what actually happened in your repository, so a rule only changes when the numbers say it helps. Run it any time with `/ai-fullstack:review-eval`, or let Hermes run it weekly.

## ⌨️ Commands

| To | Run |
| --- | --- |
| Set up or re-check the project | `/ai-fullstack:project-setup` |
| Audit an existing project | `/ai-fullstack:project-audit` |
| Build a feature | `/ai-fullstack:coding add a refund endpoint` |
| Open a pull request for your changes | `/ai-fullstack:pull-requests` |
| Review a pull request | `/ai-fullstack:code-review 42` |
| Add browser tests for a journey | `/ai-fullstack:e2e-testing checkout` |
| Add a load test | `/ai-fullstack:load-testing checkout` |
| Add a regression test for a bug | `/ai-fullstack:regression-testing` |
| Add metrics and alerts to a feature | `/ai-fullstack:monitoring payment webhook` |
| See what is breaking in production | `/ai-fullstack:error-triage` |
| Plan a safe deploy and rollback | `/ai-fullstack:deploy-rollback` |
| Cut a release | `/ai-fullstack:release` |
| Triage dependency alerts | `/ai-fullstack:dependency-triage` |
| Check database health | `/ai-fullstack:maintenance` |
| Review availability, backups, and scaling | `/ai-fullstack:infra-review` |
| Audit a smart contract | `/ai-fullstack:solidity-audit` |
| See how the agents are doing | `/ai-fullstack:review-eval` |
| Set up the Hermes autopilot | `/ai-fullstack:autopilot-setup` |

In Codex, use `$` and the skill name: `$code-review 42`. Or just say it ("review PR 42", "what's breaking in production?"): skills load on their own when the task matches.

## 🛡️ Guardrails

A hook checks every command before it runs, in Claude Code, Codex, and Hermes:

- 🔒 `main` and `develop` are protected: no commits, merges, or pushes on them.
- 💣 `/`, system folders, the home folder, `~/.ssh`, and `~/.aws` are blocked outright, not asked about, and reading the files in `~/.ssh` and `~/.aws` is denied.
- ⚠️ Git commands that can lose work (force pushes, deleting branches, `reset --hard`) ask first.
- 📁 Writing or deleting files outside the project, the temp folders, and the agents' own folders asks first.
- 🙈 `.env` files are never read; programs can load them without the agent seeing the values.
- 🌐 `gh api` writes and `curl` uploads ask first.

Full rules: [guardrails/README.md](guardrails/README.md). How the skills chain from setup to production, with example tools: [docs/lifecycle.md](docs/lifecycle.md).

## 🤝 Contributing

- Link the skills while working on them: `npm run skills:link` (into Claude Code, Codex, Copilot, and `~/.agents`; `-- --only claude,codex` for some) and `npm run skills:unlink`. Use the links or the plugin for an agent, not both.
- Keep skills focused, with detail in reference files next to them. Every `SKILL.md` has `name` and `description` frontmatter.
- Follow Conventional Commits. Run `npm run skills:check`, `npm run guardrails:test`, and `npm run scripts:test` before a PR; CI runs all three.

## License

[MIT](LICENSE)
