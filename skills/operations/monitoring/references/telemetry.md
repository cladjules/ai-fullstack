# Telemetry

Loaded by `monitoring` (and by `coding` while it builds a feature) to put the emit layer in place: traces, metrics, and structured logs, so the monitoring plan has real signals to watch.

Read the project's stack profile (`docs/stack.md`) before choosing tools. When it is missing or does not cover this area, run `project-setup` for that area rather than guessing.

## Goal

Make the signals a `..` plan calls for actually exist and reach a backend. Monitoring decides *what* to watch and *when* to alarm; telemetry is the emit layer underneath it. Without it, every monitoring plan is theoretical.

## Detect Before You Add

Find what the target already uses, and extend it rather than introducing a second stack:

- Look for an existing tracer or SDK (`instrumentation.ts`, `@vercel/otel`, an OTel setup, a CloudWatch/Datadog agent), a logging library and its format, and any exporter configuration or `OTEL_*` / provider env vars.
- Adopt the conventions already in place — metric names, log shape, correlation id header — so signals stay queryable together.
- Only choose a backend from the examples below when nothing is wired yet.

## What To Emit

Instrument the money path, the auth path, and anything derived first; these fail quietly. For each, emit the three signal kinds as they apply:

- **Traces** — spans across request handlers, Server Actions, outbound calls, and jobs, so a slow or failed path can be followed end to end. Auto-instrumentation covers the framework; add a span around meaningful units of work.
- **Metrics** — counters for outcomes, histograms for latency, gauges for depth/lag/age, matching the signals in the monitoring plan.
- **Logs** — at boundaries, state transitions, and failure paths, carrying a correlation id that ties a line to the trace and the request or run.

## Portable Rules (every backend)

- Keep attribute/label cardinality low and bounded. Never put a user id, wallet address, email, token, free-text error message, or an id-bearing path into an attribute — it makes metrics expensive and traces un-queryable.
- Never log or tag a secret, credential, connection string, raw PII, or a provider payload.
- Give outcome signals a closed `outcome` set (`success`, `handled_error`, `unhandled_error`) and emit on every exit path, including early returns and caught errors.
- Log every caught server-side failure at error level with a stable tag for the feature (for example `[checkout]`). Errors returned as results never reach a frontend or exception tracker, so the tagged log line or the outcome metric is the only record, and it must reach the alerting backend (see `alerting.md`).
- Propagate trace context across service and queue boundaries so one request is one trace.
- Sample traces deliberately — head or tail — and keep error traces; do not silently drop the failures you most need.
- Record every custom metric through one helper that adds the environment tag, drops values that are not finite numbers, and never throws: a metric must never change or break the work it measures.
- Instrumentation is code: it ships, is reviewed, and is removed with the feature.

## Metric Contract

Write the metrics down once, in code, and treat that list as the source of truth for dashboards and alarms.

- Keep a metrics catalog in the repository: name, unit, tags, which service emits it. A dashboard panel or alarm that reads a metric not in the catalog is a bug, and a catalog entry nobody reads should be removed.
- Namespace per environment (for example `app/staging`, `app/production`) so environments never share a series. Where the backend has no namespaces and does not record the environment on custom metrics itself (Vercel custom metrics carry the deployment, not the environment), add an `environment` attribute from the platform's variable (`VERCEL_ENV`, the deploy stage) to every data point.
- Keep dimensions bounded: the emitting service, plus at most one of queue, provider, or wallet. Never a user or request id.
- Emit counters on a fixed interval, zeros included. Then a missing data point means the service is not running, which one "no running tasks" alarm covers. Slow gauges (a balance, a health check refreshed every few minutes) keep their last state on missing data instead.
- Per-route latency uses a bounded list of customer-facing routes plus an `other` bucket, kept in step between the catalog and the dashboard.
- Estimate the series count and the monthly cost when you add a metric.

## Backend Examples (pick to match the stack)

- **OpenTelemetry (portable default)** — an OTLP exporter to any compatible collector/backend; the vendor-neutral baseline the others specialize.
- **Vercel** — `@vercel/otel` via the framework instrumentation hook for traces; `metric()` from `@vercel/functions` for Custom Metrics; both viewed in Observability. Note metrics and trace search sit behind the Observability add-on, and custom metrics need their own `environment` attribute (Metric Contract).
- **AWS** — CloudWatch metrics (EMF or OTel), X-Ray or OTel traces, structured JSON logs to CloudWatch Logs.
- **Datadog / Grafana / Honeycomb** — their agent or an OTLP pipeline; often the right target when alerting needs are richer than the hosting platform offers.

## Verify It Flows

- Confirm in a non-production environment that spans, metrics, and logs arrive with the expected names and attributes and no high-cardinality or secret values — before any monitoring or alerting depends on them.
- Exercise at least one failure path and confirm it produces the failure signal, not only the success signal.

## Trigger And Cadence

- **When:** while implementing the feature, not afterward. Instrumentation ships in the same PR as the code it observes.
- **Runs on:** the PR, where the signals are confirmed in a non-production environment; and on every deploy, where the new signals are confirmed to be reporting.
- **Setup as code:** exporter, collector, sampling, and agent configuration live in the repository's existing config or IaC, so they are reviewed and reproducible rather than set by hand in a console.
- **Keep current:** audit for dead or high-cardinality signals when cost or query time grows, and when a monitoring plan changes a signal's name.

## Anti-Patterns

- Standing up a parallel telemetry stack beside one that already exists.
- High-cardinality attributes that blow up cost and make alarms useless.
- Instrumenting only success, then concluding the feature is healthy.
- Logs that cannot be correlated to a trace or request.
- Emitting the signal from one exit path and missing the early returns.

## Output

```markdown
### Instrumentation added
| Path | Signals (trace/metric/log) | Names + attributes | Backend/exporter |

### Verification
[Where signals were confirmed, which failure path was exercised]

### Hands off to
[The monitoring signals these feed, and any the plan still needs]
```
