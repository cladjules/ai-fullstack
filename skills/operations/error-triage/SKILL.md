---
name: error-triage
description: Read the latest production errors (Vercel runtime errors and logs, AWS CloudWatch logs and alarms, Sentry issues, and the failure states the monitoring plan lists), group them by cause, judge each against the monitoring plan and the alarms that exist, and act on it - a fix pull request with a test that fails first for a bug in the code, exact steps for a configuration or provider problem, a pull request or a dated acceptance for noise, and a monitoring follow-up for any error no alarm caught. Reports a P1 at once with a rollback or pause proposal for the person to decide; never deploys, rolls back, changes an alarm, or touches production data. Runs hourly as an autopilot routine, and when the user asks what is failing in production. Use to triage server errors or logs, after an alarm fires or a user reports a failure, or when asked what is breaking in production.
---

# Error Triage

Read the project's stack profile (`docs/stack.md`) first: its Hosting, Error tracking, Telemetry, Alerting, Owners, and Channels rows name the sources and where reports go. When it is missing or does not cover production, run `project-setup` for that area rather than guessing.

## Goal

Every error that reaches production users is seen within the hour and ends as a fix, a decision, or a missing alarm, instead of waiting for an alarm or a complaint. `monitoring` defines what matters and what to do once something is broken; `monitoring`'s alerting reference defines what is watched and where alerts go. This skill looks, judges, and closes the loop.

## What Starts It

- **Hourly:** the autopilot's `error-triage` routine (`autopilot-setup`). A pass covers the time since the last one. With nothing new, it reports nothing. There is no GitHub Actions version: it would start an agent every hour and keep production's read access in CI secrets, so without an autopilot it runs on demand.
- **On demand:** the person asks ("what's breaking in production?"), an alarm fired, or a user reported a failure. The window is the one the person names, or the last 24 hours.

## Read First

- **The monitoring plans** (each feature doc) and the stack profile: the money, auth, and data-integrity paths, each feature's signals and thresholds, and the failure states to count.
- **The alarms:** the alarms defined as code in the repository (`monitoring`'s alerting reference, Trigger And Cadence) and, through the sources, which ones fired in the window.
- **Known work:** open pull requests and cards that name an error signature (see Record), and the accepted errors in `docs/error-triage.md`.

## Where Errors Come From

Read every source the stack profile lists, production only, through the connection the agent already has: the service's MCP server first, its signed-in CLI second. Queries for each are in [references/sources.md](references/sources.md).

| Source | What to read |
| --- | --- |
| **Vercel** | Clustered runtime errors for the window, error-level logs for the detail of a cluster, and the production deployments in the window |
| **AWS** | Error-level records from the app's log groups through Logs Insights, counted by signature; alarms in `ALARM` or that changed state in the window |
| **Sentry** | Unresolved issues first seen, regressed, or escalating in the window, with their release |
| **Database** | Counts of the failure states the monitoring plan lists (stuck, failed, manual resolution), through the read-only access `maintenance` uses; counts only, never rows |

- **Name every source** used in the report, and every one that could not be read. "No errors" and "could not read" are different results: a source that fails is reported as a failure, never as all clear.
- **Read only error-level records and counts.** Never copy a raw log line, payload, header, token, or user identifier into a report, pull request, card, or chat. Describe an error by its type, its message with identifiers stripped, its route, and its counts.

## Triage

1. **Group by cause.** The signature is the error type, the message with ids, numbers, emails, and addresses replaced, and the route or feature tag (the deepest stack frame in the project's own code when there is no tag). The same cause seen in two sources is one group. For each group: count, users affected as a number, first and last seen, and the trend against the previous window.
2. **Compare with what is known:**
   - **Accepted** in `docs/error-triage.md` and not expired: skip it.
   - **Known:** an open pull request or card carries its signature. Report only a change (rising, or reaching a money path).
   - **Back:** a merged fix carries its signature and it is seen again after that fix was deployed.
   - **New** or **rising** (at least twice the previous window): triage it.
3. **Correlate:**
   - First seen within an hour after a production deploy: name the deploy, its commit, and the pull request among its changes that touched that path (`gh pr list --state merged --search <sha>`), and read what it changed there. A deploy that is the likely cause makes a rollback the first option (`deploy-rollback`).
   - A provider's status incident in the same window points at the provider.
   - Several groups that start together usually share one cause: triage them as one.
4. **Priority by path, then volume:**
   - **P1:** a money, auth, or data-integrity path failing, even once; or a user-facing route failing for most requests.
   - **P2:** a user-facing failure that is new, rising, or back.
   - **P3:** everything else, noise included.
5. **Cause:** the project's code; configuration (a missing or wrong environment variable, an expired key, a wrong URL); a provider or dependency; bad input or bot traffic; or noise (an expected condition logged at error level).
6. **Alarm coverage:** an alarm fired for it; one exists but stayed quiet (its threshold or wiring is wrong); or none exists (a gap).

## Act

| Found | Action |
| --- | --- |
| **P1** | Report it at once, before anything else, and propose stopping the damage as `monitoring`, When Something Breaks, says: a rollback to the previous production deploy with the exact command when a deploy is the likely cause, or pausing the flow. The person decides. Then act on its cause below. |
| **The project's code, reproducible** | A fix pull request: a test that fails on the error first, at the lowest layer that shows it (`regression-testing`), then the fix, opened with the `pull-requests` skill and labeled `agent`. Its Proof table names the error group: source, signature, count, and first seen. Its Summary names the pull request that introduced the error (`Introduced by: #N`, see `pull-requests`, PR Body): the deploy match, or `git blame` on the failing lines when no deploy matches. One pull request per cause. |
| **The project's code, not reproducible** | No guessed fix. Report the diagnosis and what would settle it; a pull request that adds a tagged error-level log at the failure path is fine. |
| **Configuration** | The exact step: which variable, in which environment, set where. Never read or print a secret's value. |
| **A provider** | One line with the status link. A pull request that adds a timeout or retries with backoff only when the code has none. For a chain RPC, a 429 is a throttle, not an outage: the step is a keyed endpoint or the fallback provider (`infra-review`, Dependency Handling). |
| **Bad input or bots** | A pull request that validates the input and answers with a 4xx, or adds the missing rate limit on the route (`coding`, Implementation). A flood that degrades a user-facing route gets the P1 proposal: turn on the attack switch the stack profile's Firewall row names, for its owner to decide. |
| **Noise** | A pull request that handles it as an expected outcome or logs it below error level, or an accepted entry in `docs/error-triage.md` with the reason and an expiry of at most 90 days. |
| **No alarm, or a quiet one** | A `monitoring` follow-up: the alarm or threshold change, which `monitoring`'s alerting reference makes as code once the person approves. |

- **Follow-ups:** every P1, and every P2 that touched users, money, or data, gets `monitoring`'s When Something Breaks follow-ups (alarm, regression test, review rule, resilience). Each becomes a card on the project's board (the Issue tracker row), through the connection the agent has, carrying the signature; without a board connection, list them in the report.
- **Back:** report it as "fixed but back" with the pull request that fixed it, and treat it as new. The new fix names that pull request too (`Fix that did not hold: #N`), so `review-eval` counts the fix that missed the cause.
- **Hands off production:** no data fix, deploy, rollback, pause, firewall change, alarm change, or environment change. Those are the person's, through `deploy-rollback`, `monitoring`'s alerting reference, and the provider.
- **Limits:** a cause that failed to get a fix twice is stuck: report it once, then wait for the person.

## Record

- **The signature** goes into every pull request body and card the pass opens (`Error: <signature>`), so the next pass, in any runner, finds the known work without other state.
- **`docs/error-triage.md`** holds only the accepted errors (signature, reason, expiry) and changes only through a pull request. An expired entry is triaged again.
- **The autopilot** also keeps the last pass's time and the groups it reported in its notepad, so an hourly pass reads only the new window.

## Report

Lead with P1s, then the rest in a few lines; one line per group at most:

> 🔴 **P1 checkout:** `TypeError … reading 'price'` on `/api/checkout`, 37 errors, 21 users since 14:06, 6 minutes after the 14:00 deploy. Roll back to the previous deploy (`<command>`)? Fix: PR #212.
> 🟠 **P2** `/api/profile` timeouts back since yesterday's fix (#198): reopened.
> ⚪ RPC timeouts: provider incident (<status link>), retries working.
> Sources: Vercel, Sentry. Not read: AWS (signed out).

When nothing is new and every source was read, the pass reports nothing (the autopilot answers `[SILENT]`). A source that could not be read is always reported.

## Anti-Patterns

- Reporting "no errors" when a source could not be read.
- Ranking by count alone: one failed payout outranks a thousand bot 404s.
- Pasting raw logs, payloads, or user identifiers into a pull request, card, or chat.
- Opening a fix without a test that fails first, or guessing a fix for an error that cannot be reproduced.
- Rolling back, deploying, pausing a flow, editing data, or changing an alarm from a triage pass.
- Opening a second pull request or card for a signature that already has one.
- Accepting an error with no reason or no expiry.
- Leaving an error that reached users with no alarm and no follow-up.

## Output

```markdown
### Window and sources
[From, to; each source read, and each that could not be read and why]

### Groups
| Priority | Signature | Source | Count / users | First seen | Correlation (deploy and pull request, provider) | Cause | Alarm (fired, quiet, none) | Action |

### Pull requests and cards
| Signature | Pull request or card | What it does |

### Accepted (new or renewed)
| Signature | Reason | Expires |
```
