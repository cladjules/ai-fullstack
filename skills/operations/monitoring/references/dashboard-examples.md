# Dashboard Examples

Worked examples of what to put on a dashboard and why. Copy the shape and the reasoning, not the names. Example A comes from a production dashboard defined as code; Example B is a proposed layout for a serverless web app.

## Principles

- **One dashboard per environment, with every metric in it:** the platform's built-in metrics and the project's own, side by side, never split across two consoles. Defined as code where the platform allows it, and never edited by hand in the console. Where a platform has no API for dashboards, keep a written spec of the panels in the repository (metric, aggregation, grouping, filter, alarm) and build the console copy from it.
- **Every panel names what alerts on it** (Dashboard = Alert in `..`): the platform's built-in alarm where one covers it, an error line the code logs where the code knows the failure, otherwise a custom alarm chosen by its cost (`..`, Alarm Cost). A cause panel names the symptom alert it helps diagnose.
- **Sections, each with a header,** ordered from "is it broken right now" down to detail: at a glance, then the request path, compute, background work, database, cache, external providers, and last a list of every alarm.
- **An at-a-glance row first:** five or six single numbers with a sparkline that answer one question, "is it broken right now". Error rate, latency p95, saturation of the busiest component, the worst queue or lag, the database, the cache.
- **Color carries meaning.** Cool colors (blue, teal, violet, green) for normal readings and good outcomes. Warm colors (red, amber, plum) for errors and failures, anything that should stay at zero. Alarm thresholds are red lines. Percentiles are one hue, darker toward p99. Check every color in the light and the dark theme, and for color-blind readers; the first four lines of a chart must be told apart by anyone.
- **Draw the threshold on the chart it guards,** so a reader sees how close a reading is to alarming, not only that it did.
- **Pair what only makes sense together:** running vs desired tasks, requests vs rate-limited responses, cache hits vs misses, queued vs processed.
- **Drop a panel whose inputs are not provisioned.** No empty charts, and no section left with only an empty header.
- **Show latency per customer-facing route** from a bounded list, kept in step with the metric catalog in code. A route missing from the catalog has no data; one added to the catalog needs adding to the dashboard.
- **End with an alarm panel,** every alarm with its state, latest change first.
- **Estimate the cost** of a dashboard: custom metric series times their price, alarms, log ingestion for the metric lines, and the dashboard itself. Series are what grow.

## Example A: containers, managed database, cache

| Section | Panels | Question it answers |
| --- | --- | --- |
| At a glance | 5xx per minute (app and load balancer), API p95, busiest container CPU per service, processing lag p95, database CPU, cache memory per node | Is it broken right now? |
| API | response time p50/p95/p99 across endpoints; 5xx per minute (app, load balancer, connection errors); requests per minute; 4xx including firewall blocks; healthy vs unhealthy targets; open connections; firewall allowed vs blocked, blocked per rule; p95 per customer-facing route in groups by page | Are users getting answers, and fast? |
| Compute | CPU and memory per service (average and busiest task, with the alarm threshold); tasks running vs desired; pending tasks and deployments in progress | Is there headroom, and is a deploy mid-flight? |
| Background work | processing lag p50/p95/p99; oldest waiting job per queue; dead letters; inbound webhook events (silence is a failure); job failures vs overruns; keeper and worker health; wallet balances against their floors; external call errors per provider; provider requests vs rate-limited responses | Is work getting done, and is a dependency failing? |
| Database | CPU (and burst credits), active sessions, connections for instance and proxy, IOPS and latency, free memory and disk queue, proxy borrow latency, the app's pool queue and wait, deadlocks | Is the database the bottleneck? |
| Cache | memory per node with its threshold, engine CPU, connections and evictions, hits vs misses | Is the cache healthy, and is a backlog filling it? |
| Alarms | every alarm, latest change first | What is firing, and what changed last? |

## Example B: serverless web app with money paths (proposed)

The platform's built-in metrics (requests, functions, scheduled jobs, outbound provider calls, page speed) sit beside the project's own outcome and duration metrics, and every row names what alerts on it, with the starting thresholds from `..`, Starting Thresholds.

| Section | Panels | Question it answers | Alert |
| --- | --- | --- | --- |
| At a glance | function error rate; p95 of the critical operations (for example checkout, purchase, refund); handled failures on money paths in the last hour; freshness of each scheduled job; database pool wait; paid-API credits left; spend this month against budget | Is it broken right now? | each number's alarm in its own section |
| Money paths (own metrics) | per operation: outcome mix (success, handled_error, unhandled_error), duration p50/p95/p99, failures by result code; records stuck or awaiting manual resolution (from the database) | Is every payment and payout completing? | any money-path failure in 5 min (page); error rate above 5% over 10 min; p95 over budget; any stuck record |
| Platform (built-in) | requests and 5xx by route; function duration and timeouts; calls per Server Action; queue deliveries, retries and dead letters; runs per scheduled job | Is the platform doing its work? | the platform's 5xx and usage anomaly alarms; timeouts and failed runs through the log forwarder (the platform's and the job's own error lines); per job: duration above 80% of its limit, logged by the job, and no success in 2× its interval (an alarm); any dead letter |
| Edge (built-in firewall) | requests allowed, challenged, and blocked per rule; 429s per rate-limited route; 404s | Is a flood or a scan hitting us, and is the firewall stopping it? | blocked above 10 times the 7-day baseline (chat); any challenge on a receiver route |
| Providers (built-in outbound calls) | calls, errors and p95 per provider host; remaining credits or quota; for a chain RPC, calls by failure class (429, 5xx, timeout) per provider, and the indexer's lag | Is a third party failing, throttling us, or running out? | error rate above 10% per provider; credits below 20%; RPC 429s apart from 5xx and timeouts; indexer lag above its freshness target |
| Database | pool wait, slowest queries by total time, connections | Is a query regressing? | the money-path latency alarm (cause panel); connections above 80% of the pool |
| Page speed (built-in) | LCP, INP and CLS p75 by route | Are pages fast for real users? | p75 over Google's "good" limits for a day |
| Cost | spend against budget, usage anomalies | Is something about to cost too much? | budget at 50%, 80% and 100%; the usage anomaly alarm |
| Alarms | every alert rule with its state | What is firing? | none: this is the list of alarms |

## Adding a panel

Add a panel only when it has a question it answers, a metric behind it, and its alert. A PR that adds a metric adds its panel and its alert in the same change, with a new alarm's monthly cost. A metric that no panel and no alert reads should not be emitted.
