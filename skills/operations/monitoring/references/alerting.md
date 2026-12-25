# Alerting

Loaded by `monitoring` once a monitoring plan exists: provision its alarms, route them to page, ticket, or chat, and verify an alert actually arrives.

Read the project's stack profile (`docs/stack.md`) before choosing tools. When it is missing or does not cover this area, run `project-setup` for that area rather than guessing.

## Goal

Make the alarms a `..` plan defined fire in a real backend and reach a human who can act. Monitoring decides the signal, threshold, severity, and owner; this skill provisions and delivers them, and proves delivery works.

## Input

A monitoring plan (or its equivalent): for each alarm, the signal, comparison, threshold, evaluation window, consecutive periods, severity, owner, and first diagnostic step. If any are missing, resolve them against the monitoring skill before provisioning — do not invent a round-number threshold.

## Provisioning

Use the accounts `project-setup` connected (for example `vercel login` or `aws sso login`) to create the alarms, routes, webhooks, and drains directly, after the user approves the exact change. Do the same for the environment variables an alert path needs. Fall back to prepared files or console steps only when no account is connected or the platform has no API.

- Create each alarm in the telemetry backend against the exact signal `telemetry.md` emits, using the plan's threshold, window, and consecutive-period count. Keep the alarm definition in code/IaC where the backend supports it, so it is reviewed and versioned.
- Before creating an alarm, run its query against production over the last week, grouped by each dimension it filters on, and check the filter matches real values. Read how much data the query reports reading (for example `bytesRead`) and estimate the rule's monthly cost (`..`, Alarm Cost). Show the user that cost with the exact change. Create a rule on the platform's request or invocation data only when no log line and no metric of the project's own can see the failure.
- Give every alarm a recovery condition so it resolves itself, and a minimum sample count so low-traffic paths do not flap.
- Add the alarms the monitoring plan requires that are easy to forget: a staleness alarm ("no successful run in N") for every job and derived value, and a pre-exhaustion alarm for every quota- or credit-limited provider.
- Create an alarm on a custom metric's tag only after the first production run has emitted it: some backends (Vercel) refuse a filter on a tag they have not seen yet.
- On Vercel, alert rules are created from a JSON body file: `vercel alerts rules add --body <file>` (with `ls` and `update`), or `vercel monitors` in newer CLI versions, which can also link a rule to its webhook (`vercel monitors notifications link`); otherwise link it in the dashboard. Read the installed CLI's `--help` before writing the commands into the project's docs.
- A route latency alarm needs no code where the platform records duration per route (Vercel's function duration metric): alarm on its p95 against the route's budget, leaving out scheduled jobs and webhooks, which have their own alarms.
- Turn on the platform's built-in alarms (anomaly detection on traffic, errors, and duration; the default 5xx alarm) and read which severity they notify at. A built-in rule that notifies only from "high" drops every medium alert, so its channel stays quiet while alerts fire in the console. Choose the severity on purpose and record it.
- Every dashboard panel needs an alert (`..`, Dashboard = Alert): an alarm, or an error line the code logs that the forwarder sends. Before reporting the alerts done, list the panels and name each one's; a panel with none is a gap.

## Routing and Delivery

- Channels and owners come from the stack profile (Team chat, Channels, Owners). When the channel for a kind of message is `later` or `none`, those alerts are not delivered yet: say so in the output, never pick a channel.
- Severity decides the channel: **page** (PagerDuty/Opsgenie or equivalent) for user-visible or irreversible failure, including money movement and data loss; **chat** for degradation and for a new alarm still proving itself. If a condition should never wake someone, give it no paging route; it still goes to chat.
- **Attach the destination to every rule.** A webhook, topic, or integration that exists but is not attached to an alert rule delivers nothing. After creating it, read back from the platform that each rule names it: for example `vercel monitors notifications ls` lists each monitor's destinations, and an AWS alarm's actions name the SNS topic, whose subscription must be confirmed.
- Every delivered alert carries the symptom in user terms, the severity, the owner, the first diagnostic step, and a link to the dashboard and runbook. An alert that says only "threshold exceeded" wastes the responder's first five minutes.
- Group and de-duplicate related alarms so one incident is one notification, not fifty. Configure escalation for an unacknowledged page.
- Provide a maintenance/silence window for planned work, time-boxed, never an open-ended mute.

## Scheduled-Job Notifications

A notification that says only that a job failed ("daily checks failed") is useless and is never sent. A scheduled job (a daily test run, a scan, a sweep) reports what happened, from its own results, to the job-reports channel the stack profile names.

- **Each job writes its result before the notifier runs,** even when it failed, and a separate reporting step collects them. The reporter reads results; it does not guess from pass or fail.
- **A failure carries the findings:** the failing test names with the first line of each error, the new advisory with its package, severity, and link, the secret finding as rule, file, line and commit, the load threshold that was missed with the value measured. Then the first step, and the run link.
- **A pass is one short line with real numbers** (tests passed, accepted advisories and their next expiry, p95 and failure rate). It is also the heartbeat: a job that stopped running sends nothing, so a day with no message is itself the signal.
- **A job that stopped before it wrote results** is reported as having produced nothing, with its job result, never as a pass.
- **Build the message from results only.** Never read or forward a scanner's matched secret. Mask credentials and long opaque strings, disable chat mentions, and send failures first.
- Keep the reporter in the repository and test it on real output from each tool, not only on invented samples.

## Alarm Details

- Every threshold is a variable with a per-environment value, not a literal in the alarm.
- Decide the missing-data treatment per alarm. A rate or error counter treats missing data as not breaching, because the "service not running" alarm covers it. A silence alarm ("no webhook events in N minutes", "keeper has not run") treats missing data as breaching. A slow gauge keeps its state.
- Add a silence alarm for anything that must keep happening, and make it opt-in per environment where the environment is legitimately quiet at times (staging, night hours).
- Where one task refreshes a shared reading and every task repeats it, alarm on the minimum across tasks so only a real, consistent breach fires.
- Alarm on the symptom and put the cause on the dashboard. A queue backlog alarms; the pool-waiting gauge that bursts for milliseconds stays on the dashboard only.

## Server Error Alerts

Cover server-side failures, not only 5xx rate and frontend errors (see `..`, Server-Side Failures).

- **Error logs:** forward error-level server logs to the channel through the platform's log forwarding (a log drain or a log shipper) into a small receiver, or let the backend alert on the log query. Choose by what the stack offers.
- **Database state:** a scheduled check that alerts on stuck, failed, or manual-resolution records is more reliable than matching log text.
- **Forwarder rules:** verify the sender's signature and fail closed; send only a sanitized tag and a short truncated message, never the full log payload, personal data, or secrets; deduplicate and rate-limit repeats; disable chat mentions; and exclude the forwarder's own logs so it cannot alert on itself in a loop.
- Never let the forwarder's failure break the request path or retry without bound.
- **The cheapest alert path.** The forwarder is billed by log volume, once per line, while an alarm is billed on every check. Where the code knows the failure, log it at error level and let the forwarder carry it instead of adding an alarm (`..`, Alarm Cost). Pin with a test that the platform's own error lines (a function killed at its time limit) pass the forwarder's filter, since nothing else reports them once their alarm is gone.

## Receivers Behind A Firewall

Every route a platform or provider calls into the app (alert webhooks, log drains, payment, auth, and chain-indexer webhooks, scheduled-job triggers) passes the host's firewall first. A managed bot rule or WAF rule cannot tell a provider's server-to-server call from a bot: it answers with a challenge (usually 403 or 429), the receiver's code never runs, and its logs stay empty. Nothing looks broken until the alert that never arrived was needed.

- **List the receivers:** every route a third party calls, with the caller and how the route verifies it.
- **Add one bypass per receiver,** scoped to the exact path and method (`POST /api/webhooks/alerts`), never a wildcard or a whole prefix. Bypass only a receiver that verifies the sender's signature or token and fails closed; one that does not needs that check first.
- **Automate where the firewall has an API, on approval:**
  - Vercel: a custom rule with the bypass action (`vercel firewall rules`, then `vercel firewall publish`).
  - AWS WAF: an allow rule for the path and method, ordered before the bot-control group, or a scope-down statement on that group, in the repository's IaC.
  - Cloudflare: a WAF skip rule for the path.
  - Azure Front Door or Application Gateway: a custom allow rule or an exclusion on the managed rule set.
- **When it cannot be automated,** give the user the exact console steps (where to click, the condition, the action) and confirm it from the request log afterwards.
- **In code:** a PR that adds a receiver adds its bypass in the same change (`coding`, Operational Readiness).
- **Verify:** send the provider's test delivery, then read the platform's request log or metrics for that path. A challenge, 403, or 429 from the firewall means the call never reached the code; only a 2xx from the receiver counts.

## Verify Delivery

Configuration is not delivery. Before relying on an alarm:

- Trigger it against real or replayed data and confirm it both fires and is received in the target channel by the owner.
- Test the whole path the real alert takes: the platform's own test notification, through the firewall, the receiver, and the chat. Calling the receiver directly skips the parts that break (an unattached destination, a firewall challenge, a wrong secret). Read the receiver's request log for a 2xx, then see the message in the channel.
- Confirm it recovers and sends a resolution.
- Introduce a new alarm as non-paging until it has stayed quiet through one normal traffic cycle, then promote it.

## Trigger And Cadence

- **When:** in the same PR as the feature and its monitoring plan.
- **Setup as code:** define alarms, routes, escalation, and silence windows in whatever the repository already uses — Terraform, CDK, Pulumi, a provider's config, or platform configuration. Do not provision by hand in a console; an alarm nobody can review or reproduce drifts silently. When the repository has no such tooling, say so and propose the smallest option rather than inventing infrastructure.
- **Runs on:** the deploy. Test-fire each new alarm as part of the deploy verification and confirm delivery to the owner.
- **Keep current:** run a daily scheduled check that each paging route still resolves to a person on the rotation and that a synthetic test alert is delivered; the job notifies someone when it fails. Review noisy and never-firing alarms when the daily check or an incident points at them; an alarm that has not fired in a long time may be broken rather than quiet.

## Anti-Patterns

- An alarm that is configured but never test-fired, so it is discovered broken during the incident.
- A destination created but attached to no rule, or a receiver the host's firewall challenges, so the alert never leaves the console.
- A noisy channel — an alarm per error type, or paging on a cause ("CPU high") when a symptom alarm ("checkout failing") exists — which trains everyone to ignore it.
- A page with no owner, no first step, and no runbook link.
- A scheduled-job notification that says only that the job failed, with no findings, no first step, and no numbers.
- Alerting only on failure, so a workflow that silently stopped running looks the same as one that is healthy.
- Silencing or widening an alarm to make a deploy pass instead of fixing the cause.
- An alarm whose monthly cost nobody estimated, or one on the platform's largest dataset for a failure the code already logs.
- An open-ended mute left on after the maintenance window.

## Output

```markdown
### Alerts provisioned
| Alarm | Signal | Threshold / window | Severity | Channel | Owner | Runbook |

### Receivers
| Route | Caller | Verified by | Firewall bypass |

### Delivery verification
[Which alarms were test-fired through the platform's own path, the receiver's status code, the channel they reached, recovery confirmed]

### Provisional
[Alarms running on a starting threshold, and when each is re-set]
```
