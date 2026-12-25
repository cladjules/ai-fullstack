---
name: monitoring
description: Define and implement the metrics, alarms, thresholds, dashboards, and ownership a feature must ship with, including the business and timing metrics (payment processing, settlement, job durations) offered to the user to choose from. Use when building or changing a feature, endpoint, job, queue consumer, or external integration that can fail in production, and when something breaks in production, to stop the damage and turn it into follow-ups (alarm, regression test, review rule); use load-testing for capacity execution and regression-testing for recurrence gates.
---

# Monitoring

Read the project's stack profile (`docs/stack.md`) before choosing tools. When it is missing or does not cover this area, run `project-setup` for that area rather than guessing.

## Goal

Make a feature's failure visible before a user reports it, and make every alarm actionable. When a failure gets through anyway, turn it into a better signal, a test, or a review rule. Monitoring is part of the definition of done, not a dashboard added after launch.

## Non-Negotiable Ship Rule

A feature that can fail silently does not ship. For every feature, endpoint, job, consumer, or external integration:

1. Name the user-visible failure it can cause.
2. Emit a signal that distinguishes success, handled failure, and unhandled failure.
3. Define one alert that fires while that failure is happening: an error line the code logs, which the log forwarder sends, or an alarm with a threshold and an evaluation window when the code cannot see the failure (Alarm Cost).
4. Give the alert an owner and a first diagnostic step. The owner defaults to the alerts owner in the stack profile's Owners row.
5. Confirm the signal actually arrives in a non-production environment before merge.

An alarm nobody owns, or that nobody can act on, is deleted rather than tuned. Do not accept instrumentation that proves code ran but not that it worked.

## What To Instrument

| Surface | Required signals |
| --- | --- |
| HTTP endpoint or Server Action | Requests by outcome, error rate, p50/p95/p99 latency, authorization failures |
| Background job or scheduled task | Run started/finished, duration, items processed, items failed, time since last success, lock contention |
| Queue consumer | Deliveries, retries, dead-letter depth, age of oldest unprocessed message |
| External provider call | Calls by failure class (timeout, 4xx, 5xx, quota), latency, remaining quota or credits |
| Database path | Duration for every budgeted query path, rows examined versus returned, pool saturation, lock waits |
| Payment or value transfer | Attempted, authorized, settled, rolled back, reconciliation mismatches |
| Chain or RPC submission | Submitted, confirmed, reverted, age of pending, nonce gaps, sponsorship failures |
| Chain RPC reads and indexer | Calls per provider by failure class (throttled 429, 5xx, timeout, JSON-RPC error), latency, switches to the fallback provider, indexer lag (chain head minus last indexed block) |
| Edge and firewall | Requests allowed, challenged, and blocked, per rule; 429s per rate-limited route; 404s apart from 5xx (usually built in) |
| Cache | Hit ratio, stale serves, revalidation failures |
| Auth | Sign-in success and failure, session creation, privilege-escalation denials |
| Derived data | Freshness age against its stated SLA, backfill progress, divergence from source |

Instrument the money path, the auth path, and anything derived first. These fail quietly and cost the most.

## Metrics To Offer

The signals above show whether something broke. The numbers a team watches day to day also show how long things take and how much is happening: how long a payment takes to settle, how long the nightly job runs, how many sign-ups came in. Which of those matter is a business decision, so offer them and let the user choose.

- **Always ask.** At project setup and when planning a feature, propose metrics and ask the user which to track. Do not pick silently, and do not skip the question because the answer seems obvious.
- **Derive the list from the work.** For each multi-step flow, job, queue, or external dependency the feature touches, offer how long it takes, how much happens, and how often it works. Use the table below for ideas; do not paste the whole table.
- **Keep it short.** Offer three to eight, most important first, each with the question it answers (for example, "settlement time: how long until the money actually lands").
- **Each metric the user picks gets a panel and an alert** (Dashboard = Alert): an error line the code logs where the code knows the failure, otherwise an alarm, with its monthly cost shown before it is created (Alarm Cost). Ask whether there is a target (for example, "95% settle within 2 minutes") and how urgent a breach is (page, or chat). With no target, start from Starting Thresholds and re-set it after one normal cycle.
- **Record the answer,** including "none" and "not now", in the feature doc's monitoring plan, and project-wide choices in the stack profile, so the question is not asked again.

| Area | Metric to offer | What it answers |
| --- | --- | --- |
| Payments | Processing time (submitted → confirmed) | How long a user waits after paying |
| | Settlement time (confirmed → settled or paid out) | How long until the money actually lands |
| | Success and decline rate, by provider and reason | Are payments going through |
| | Age of the oldest unsettled payment | Is anything stuck |
| Scheduled jobs (cron) | Run duration | Is the job getting slower |
| | Start delay (scheduled time → actual start) | Is it starting on time |
| | Items processed and failed per run | Is it doing its work |
| Queues and webhooks | Time waiting (enqueued, or sent by the provider → processed) | Are we falling behind |
| On-chain | Time to confirmation (submitted → confirmed) | How long a transaction takes |
| | Gas or fees per transaction | What each one costs |
| External APIs | Latency and errors per provider, remaining quota or credits | Is a dependency slowing us down or about to cut us off |
| Derived data | Freshness (source change → derived value updated) | How stale is what users see |
| User journeys | Time to complete, and drop-off at each step (sign-up, checkout, onboarding) | Where users give up |
| Product | Sign-ups, active users, completed purchases per day | Is the product being used |
| Notifications | Time to send, delivery and bounce rate | Do messages arrive |

## Signal Design

- Use counters for outcomes, histograms for latency, gauges for depth, lag, and age. Do not use a gauge where a counter is correct.
- Give every outcome metric an `outcome` attribute from a closed set: `success`, `handled_error`, `unhandled_error`. Never derive an error rate by subtracting one metric from another.
- Keep attribute cardinality low and bounded. Never put a user id, wallet address, email, token, free-text error message, or a path containing ids into an attribute.
- Every custom metric can be read for one environment. When the backend does not record the environment on custom metrics by itself, add an `environment` attribute (`production`, `staging`, `preview`) from the platform's environment variable. Check, don't assume: Vercel custom metrics, for example, carry the deployment but not the environment, so staging's test runs land in the same series as production and an alarm fires on test traffic.
- Name metrics `<domain>.<object>.<event>` in lowercase, and prefer one metric with attributes over several near-duplicate names.
- Record the value that matters, not the fact that a code path executed.
- Time a flow from timestamps on its own record (`created_at` → `settled_at`), not from a timer in the process, which dies with the request or the worker. Emit it as a histogram when the end state is reached and report p50/p95/p99. Pair it with an "age of the oldest unfinished item" gauge: a payment that never settles never emits a settlement time, so the histogram alone looks healthy while work is stuck.
- **Gauges for work that stopped come from a job that only measures.** A stuck item never runs code again, so it cannot report itself. A small scheduled job, every few minutes, reads the age of the oldest unfinished item, the count waiting on a person, the jobs that hung, and the provider credits left, with cheap, bounded queries, and emits them as gauges. Keep it apart from the jobs that do the work, so a failure in one never hides the other; give it its own staleness alarm; and let a failed read fail the run instead of reporting 0.
- Leave states that wait on the user (an unsigned payment, an unanswered prompt) out of a stuck gauge, or it fires on every abandoned attempt.
- Read a provider's usage or credits endpoint at the provider's own refresh rate (often hourly), not on every run. Its failure never stops the other gauges.
- Emit the signal on every exit path, including early returns and caught errors. A metric that only fires on success cannot show failure.
- Log at boundaries, state transitions, external integrations, and failure paths, with a correlation id that ties a log line to the request or run. Never log secrets, credentials, tokens, connection strings, raw PII, or provider payloads.

## Alarm Design

- Alarm on symptoms users feel — error rate, latency, staleness, queue age, mismatch count — not on causes such as CPU, unless the cause has no user-visible symptom.
- Every alarm declares: signal, comparison, threshold, evaluation window, consecutive periods required, severity, owner, first diagnostic step, and monthly cost (Alarm Cost).
- Severity decides the channel. Page for user-visible or irreversible failure, including money movement and data loss. Open a ticket for degradation. Leave informational signals on a dashboard. If a condition should never page, do not give it a paging route.
- Derive thresholds from a hard limit, a stated budget, or a measurement, never a round number picked for the whole service. With no baseline, start from Starting Thresholds below, mark the alarm provisional, and re-set it after one normal cycle. A panel is never left without an alert: that breaks Dashboard = Alert.
- Require consecutive periods and a minimum sample count so low-traffic paths do not flap.
- Give a gauge emitted every N minutes an evaluation window of at least 3N (a 5-minute gauge, a 15-minute window): scheduled runs start late, and a shorter window can hold no sample.
- A count of items waiting on a person (a manual-resolution queue) alarms on any item, so create that alarm once the queue is empty. While a backlog is normal, alarm on its growth instead.
- Give every alarm a recovery condition so it resolves on its own.
- Add a staleness alarm for every job and every derived value: "no successful run in N" is the only alarm that catches work that stopped happening. An error-rate alarm cannot see a job that no longer runs.
- Pair every quota-limited or credit-limited provider with an alarm that fires before the hard failure, not at it.
- **Tell a throttle from an outage.** For a provider that rate-limits, a chain RPC above all, alarm on 429s apart from 5xx and timeouts, and on the project's own indexer lag apart from both. Each has a different first step: 429s mean the project, or another tenant on the same outgoing address, is over the limit (move to a keyed endpoint or the fallback); 5xx or timeouts mean the provider is down (check its status page, switch providers); lag while calls succeed means the indexer is stuck (restart it, check its cursor).
- Alarm on reconciliation mismatch wherever two systems must agree, such as a database row against on-chain or provider state.

## Alarm Cost

Creating an alarm costs nothing; running it does. Backends bill alarms in one of two ways, and both grow with the number of rules, not with traffic:

- **By data read:** each check re-runs the rule's query over its window on a fixed schedule, often every minute, and is billed for the data it reads (for example Vercel's Observability Data Scanned). A check reads whole storage blocks of the dataset, not only the matching rows, so the window barely changes the cost and the dataset decides it: the platform's per-request and per-invocation records cost far more per check than the project's own low-volume metrics.
- **Per rule or per metric:** a fixed monthly price for each alarm or each metric it watches (for example CloudWatch's price per alarm metric), on top of the custom metrics behind it.

What happened when every panel got its own alarm: a small serverless app with 19 rules read about 160 GB a day, about $17 a month, while all of its functions together cost about $9 a month to run. Four rules on the platform's function-run data were two thirds of it (about 9 MB per check, against under 1 MB for a rule on the app's own metrics), and one of the four could never fire: its filter named an error code the platform never records.

Before creating an alarm:

1. **Prefer a log line when the code knows.** A failure the code can see (a caught error, a failed run, a job that came close to its time limit) is logged at error level and reaches chat through the log forwarder (alerting reference, Server Error Alerts), billed once per line by log volume. Check whether the platform logs it already: most platforms write a function killed at its time limit as an error line.
2. **Otherwise alarm on the project's own metric,** which is small and cheap to read.
3. **Alarm on the platform's request or invocation data only for what nothing else can see,** such as a job that stopped running.
4. **Run the rule's query against production first.** Group by each dimension it filters on and check the filter matches real values. A filter that matches nothing never fires and looks healthy.
5. **Estimate the monthly cost and show it to the user** with the plan, before creating anything: the data read per check (most backends report it with the query result, for example `bytesRead`) times the checks in a month times the price per GB, or the backend's price per rule. Record it in the monitoring plan and the PR.
6. **Read the bill after the first full day.** The alarms' line (scanned data, alarm metrics) should match the estimate. When the alarms cost more than the compute they watch, move rules to log lines or to the project's own metrics.

## Starting Thresholds

Where a threshold comes from matters more than the number. One latency number for every endpoint ("alert above 100 ms") pages all day on a route that waits for a payment provider or a chain, and never fires on a cached read that got ten times slower. Each signal is measured against its own limit, budget, or baseline:

| Signal | Starting alarm | Where the number comes from |
| --- | --- | --- |
| Money, auth, or data-integrity failure (handled or unhandled) | any (> 0) in 5 min | A single failed payout matters; no rate |
| Error rate of a critical operation or route | > 5% of at least 20 calls over 10 min, 2 periods in a row; page at > 20% | Low enough to catch a partial outage, a minimum count so a quiet hour does not flap |
| Latency p95 of a critical operation or route | above its budget for 10 min with at least 20 samples | The query budget or the load test's limit (for example p95 800 ms for reads); for a path that waits on a provider or a chain, twice its measured p95 after one week |
| Scheduled job: failed run | any failed run or timeout, from the job's own error line and the platform's timeout line, through the log forwarder | A job that fails once usually fails every run after; the code already knows, so it needs no alarm (Alarm Cost) |
| Scheduled job: duration | above 80% of its own time limit (a 30 s limit warns at 24 s), logged by the job itself: a wrapper times each run and logs an error past 80% | Warns before the platform kills it, without re-reading the platform's function data |
| Scheduled job: staleness | no successful run in 2× its interval; missing data breaches | The only alarm that sees a job that stopped running |
| Queue | oldest message older than 2× its normal processing time; any dead letter | Backlog, not depth, is what users feel |
| External provider | error rate above 10% over 10 min with a minimum count; credits or quota below 20% left, or under a week at the current burn | Fires before the hard failure, not at it |
| Chain RPC and indexer | 429s above 5% of calls over 10 min, apart from 5xx and timeouts above 10%; indexer lag above its freshness target for 10 min | A throttle, an outage, and a stuck indexer each need a different first step |
| Edge (firewall) | blocked or challenged requests above 10 times their 7-day baseline for 15 min, to chat; any challenge on a receiver route | A flood shows at the edge before the app's errors move; the first step is the attack switch in the Firewall row |
| Platform | any function timeout, from the platform's own timeout log line through the log forwarder; the platform's built-in 5xx and usage anomaly alarms | Built in: enable them and choose the severity that notifies |
| Page speed (Core Web Vitals) | p75 LCP > 2.5 s, INP > 200 ms, CLS > 0.1 over a day | Google's "good" limits |

- Write each threshold with its source (the limit, budget, or standard) in the monitoring plan, so the next person knows why it is that number.
- After one normal cycle of data, re-set each provisional threshold from the measurement (for example 1.5 to 2 times the normal p95) where that is tighter, never looser than the hard limit.
- A new alarm starts non-paging (chat only) until it has stayed quiet through one normal cycle (Change And Deploy Discipline).

## Thresholds From The Plan

Reuse the numbers the feature was planned with instead of inventing new ones:

- Latency thresholds come from the query budget's end-to-end and database latency targets.
- Freshness thresholds come from the staleness decision made for derived data.
- Saturation thresholds come from the most recent load test, and are re-checked after any load run that changes them.
- Where the plan marked a value unknown, the alarm is explicitly deferred with the measurement that will resolve it.

## Server-Side Failures

Alert on what the server did, not only on what the browser or the HTTP status shows.

- A failure the server catches and returns as a result (a Server Action, a job, a webhook handler) usually answers 200. A 5xx-rate alarm never sees it, and a frontend or exception tracker never sees it unless the code re-throws.
- So every plan covers three server-side sources in addition to 5xx and client errors: **error-level server logs** (tagged by feature), the **outcome metric** (`handled_error` and `unhandled_error`), and **failure states in the database** (stuck, failed, manual-resolution, or reconciliation mismatch).
- Money, auth and data-integrity paths get an alert on any handled failure, not only on a rate. A single failed payout matters.
- State in the plan which source each alarm reads, so a gap is visible.

## Database Alarms

The app's own latency shows that something is slow, not that the database is why. Wherever the database provider exposes the metrics, set these up with the other alarms (as code, routed by severity, as the alerting reference says), at project setup and when a feature adds a database path:

| Signal | Starting alarm | Where it comes from (AWS in depth) |
| --- | --- | --- |
| CPU | above 80% for 15 min; on a burstable instance, CPU credits running low | RDS and Aurora `CPUUtilization`, `CPUCreditBalance` |
| Database load | average active sessions above the instance's vCPU count for 15 min | `DBLoad` from Performance Insights or CloudWatch Database Insights |
| Connections | above 80% of `max_connections`, or of the proxy's limit | `DatabaseConnections`; RDS Proxy `ClientConnections` |
| Storage | under 20% free, or under a week left at the current growth | `FreeStorageSpace` |
| Memory | freeable memory under 10% of the instance's | `FreeableMemory` |
| Replica lag | above the staleness the app accepts for reads from a replica | `ReplicaLag`, `AuroraReplicaLag` |
| Slow queries | statements over their query budget, repeatedly within 10 min | the slow-query log (`log_min_duration_statement` on Postgres, `slow_query_log` on MySQL) exported to CloudWatch Logs, with a metric filter |
| Blocked queries and deadlocks | a session waiting on a lock longer than 30 s; any deadlock | Postgres: `log_lock_waits` (logs waits longer than `deadlock_timeout`) and "deadlock detected" in the exported log, with metric filters; Aurora's `Deadlocks`, and `BlockedTransactions` on Aurora MySQL |

- **Severity:** connections, storage, and blocked queries page, since they stop every request; CPU, load, memory, replica lag, and slow queries open a ticket.
- **Other clouds:** the same signals exist under other names on Cloud SQL, Azure Database, and most managed Postgres and MySQL hosts.
- **A host with no alarms of its own:** read its metrics endpoint from the alerting backend the project already has. Failing that, a scheduled app job (no agent) can read `pg_stat_activity` for lock waits and long-running queries and emit them as metrics. When neither is possible, say so in the monitoring plan: the monthly `maintenance` pass is then the only database check.
- These are starting points, re-set after one normal cycle like every other threshold (Starting Thresholds).

## Trends And Slow Queries

Alarms catch breakage; a daily report catches slow degradation and missing indexes.

- **Daily scheduled report:** p95 latency and error rate per budgeted path against a trailing 7-day baseline, and the slowest database queries by total time (`pg_stat_statements` or the database provider's query insights). It notifies someone only when a path regresses beyond the plan's threshold or a new slow query appears.
- **Without database access:** the slow-query part needs a read-only statistics connection in CI. When there is none, slow queries and indexes are covered by the monthly `maintenance` pass, guided step by step.
- **Acting on it:** a regressing path is investigated like any performance finding, with the query plan and index guidance in `coding`'s performance reference. A new slow query gets a measured plan before any index is added, through the index eval in `maintenance`.
- Add this report to the monitoring plan for any feature with a budgeted read path, and keep its thresholds in the plan.

## Dashboards

Read `references/dashboard-examples.md` for the layout, the color rules, and worked examples of what to put on a dashboard.

Every project has a dashboard, built at setup (`project-setup`) and kept current by every PR that adds or changes a metric.

- **One place for every metric.** One dashboard per environment holds the platform's built-in metrics (requests, errors, function duration, scheduled jobs, queues, provider calls, page speed) and the project's own, grouped together: a Vercel Observability notebook, a CloudWatch dashboard, an Azure Monitor workbook, a Grafana board. Never leave the built-ins in one console and the project's metrics in another.
- **Dashboard = Alert.** Every panel names what alerts on it: the platform's built-in alarm (anomaly detection, the default 5xx alarm) where one covers it, the error line the code logs where the code knows the failure, otherwise a custom alarm from Starting Thresholds, chosen by Alarm Cost. A panel that shows a cause (pool wait, CPU) sits beside the symptom alert it helps diagnose and names it. A metric nobody is alerted on is not worth a panel, and a metric on no panel is not worth emitting. A panel costs nothing until someone opens it; an alarm costs on every check.
- **Built as code** where the platform allows it, never edited by hand in the console. When the platform has no API for dashboards, keep a written panel spec in the repository (each panel's metric, aggregation, grouping, filter, and alarm), build the console copy from it through a browser the agent can drive, on approval, or give the user the spec as numbered steps, and confirm it matches.
- Sections with a header each, ordered so the first row answers "is it broken right now": an at-a-glance row of single numbers, then the request path, compute, background work, database, cache, external providers, and last every alarm with its state.
- Color carries meaning: cool for normal readings, warm for errors and anything that should stay at zero, and alarm thresholds drawn as red lines on the chart they guard.
- Drop a panel whose inputs are not provisioned.
- Add a panel only with a question it answers, a metric behind it, and its alert.
- Link the dashboard from the feature doc so the next person finds it from the code.
- The dashboard does not replace the alarm. Nobody watches a screen at 03:00; the alarm is what reaches a person.

## Every Pull Request

Every PR that changes behavior decides what it needs measured, and says so in its description (`pull-requests`, Monitoring):

- **A new metric,** when the change adds a path that can fail or a flow worth timing that no metric covers yet.
- **An addition to an existing metric,** preferred where it fits: a new `operation` value on the shared outcome metric, a new attribute value, a new route in the latency list.
- **None,** with the reason (no new failure path, or an existing metric already covers it, named).

A new or changed metric ships with its dashboard panel and its alert in the same PR, and a new alarm states its monthly cost (Alarm Cost). Code review checks the decision (`code-review`).

## Change And Deploy Discipline

- Renaming or removing a metric breaks the alarms built on it. Change both in the same commit.
- Introduce a new alarm as non-paging until it has stayed quiet through one normal traffic cycle.
- Never silence or widen an alarm to make a deploy pass. Fix the cause, or state the risk and the follow-up.
- Remove instrumentation when the feature is removed, together with its alarms and dashboard panels.

## Before Merge

- The metric appears in a non-production environment, with the expected attributes (the environment among them) and no high-cardinality values.
- The metric has its panel on the dashboard and its alert (an alarm or a logged error line), routed to a channel.
- Each alarm has been evaluated against real or replayed data, so the threshold is known not to fire constantly.
- At least one failure path has been exercised and produced the failure signal, not just the success signal.
- The feature doc records the signals, the alarms, the dashboard link, and the owner.
- The plan states the cost of its signals: the number of custom metric series times their price, each alarm's monthly cost (Alarm Cost), log ingestion, and the dashboard. Series count and alarm count are what grow.

## When Something Breaks

Every production failure comes back as a better signal, a test, or a rule, so the same failure is caught earlier next time.

While it is happening:

- Stop the damage before looking for the cause: roll back the last deploy if the failure started near one (see `../deploy-rollback`), or pause the affected flow. During a flood (blocked, challenged, or rate-limited requests far above baseline, or spend jumping), the owner the stack profile's Firewall row names turns on the attack switch it records, then tightens the rate limit on the route being hit.
- Confirm the fix with the same signal that detected the failure, not just the alarm going quiet.
- Record every manual data fix (an edited row, a re-sent payout, a forced state): what changed and why. A manual fix means a guard is missing, so it becomes a follow-up.

Afterwards, for anything that touched users, money, or data, write the follow-ups, each with an owner and a due date:

- **Detection:** if a user noticed first, add the signal or alarm that would have caught it.
- **Regression test:** a test that fails on the broken code, at the lowest layer that shows it (see `../../testing/regression-testing`).
- **Review rule:** if code review should have caught it and the cause is a pattern, propose a general rule for the skill that owns it (`../../reviews/code-review`, the matching `../../coding/skills/` file, or the project's `AGENTS.md`). Check it both ways with code-review's Review Accuracy: it flags the PR that shipped the bug and no recent clean PRs. A person approves it before it lands.
- **Resilience:** if a failover, a restore, or a scaling ceiling failed, run `../infra-review` on that tier.

Cost and quota alerts are handled the same way: find what spiked, cap or pause the cause, check whether a key leaked (see `../../coding/skills/secrets.md`), then add the guard that would have caught it earlier.

```markdown
### Follow-ups
| Action | Owner | Due | Gap it closes (alarm, test, review rule, resilience) |
```

## Trigger And Cadence

- **When:** at project setup, when `project-setup` offers the project's key metrics; at design time for every feature that can fail in production, starting with the metrics offered to the user; and again whenever its behavior, dependencies, or traffic shape changes.
- **Runs on:** every PR that changes behavior (Every Pull Request). Code review checks the metric decision, and that the plan's signals, panels, and alarms ship in the same change (see `coding` Operational Readiness).
- **When something breaks:** the When Something Breaks rules apply automatically whenever the agent works on a production failure. Nobody starts them separately.
- **Keep current:** review thresholds after any load test that moves a saturation number, after an incident that a user reported first, and when a provider or quota changes. Remove the plan, signals, and alarms together when the feature is removed.

## Anti-Patterns

- An alarm per error type, which trains everyone to ignore the channel.
- Alarming on a cause when a symptom exists, so the page says "CPU high" instead of "checkout failing".
- A dashboard built instead of an alert, or a panel nobody is alerted on.
- An alarm on the platform's per-request or per-invocation data for a failure the code already logs, paying to re-read the largest dataset on every check.
- An alarm per panel by default, created without its monthly cost shown to the user.
- An alarm created without running its query on real data first, whose filter matches nothing, so it never fires and looks healthy.
- Platform metrics in one console and the project's own in another, so nobody sees both at once.
- One latency threshold for every endpoint, or thresholds copied from another service without its traffic shape.
- A custom metric that cannot be filtered to production, so test traffic fires the alarm.
- High-cardinality attributes, which make the metric expensive and the alarm useless.
- Instrumenting only the happy path, then concluding the feature is healthy.
- A paging alarm with no owner and no first step.

## Output Format

```markdown
### Metrics offered
| Metric | What it answers | User's choice (track / not now) | Target and severity |

### Monitoring plan
| Signal | Type | Attributes | Emitted from |

### Alerts
| Alert | Path (log line or alarm) | Signal | Threshold | Window | Severity | Monthly cost | Owner | First diagnostic step |

### Dashboard
| Section | Panel | Metric (built-in or own) | Alert |
[and where the dashboard lives]

### Provisional
[Thresholds started from Starting Thresholds, the measurement that will re-set each one, and when]

### Residual risk
[Failures this plan still cannot see]
```
