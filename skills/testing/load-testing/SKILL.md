---
name: load-testing
description: Design and implement safe load, stress, spike, soak, and hybrid browser/protocol tests for web and API systems. Each user journey gets a load scenario written with the feature; the daily runs the scored `daily` scenarios at a small smoke profile (p95 under 800 ms by default) and the manual suite runs every scenario at a chosen profile. Use for concurrency, capacity, saturation, scalability, or performance-regression work; do not use for ordinary functional E2E coverage alone.
---

# Load Testing

Read the project's stack profile (`docs/stack.md`) before choosing tools. When it is missing or does not cover this area, run `project-setup` for that area rather than guessing.

## Goal

Create repeatable tests that explain how the complete system behaves under realistic concurrency. Measure user journeys, APIs, databases, caches, queues, workers, webhooks/RPC ingestion, and external dependencies without turning an uncontrolled traffic flood into a test plan.

## Test Architecture

Use two complementary traffic layers:

1. **Protocol load with k6** generates most HTTP, WebSocket, or gRPC traffic. Use scenarios and arrival-rate executors when request rate must remain controlled independently of response time.
2. **Browser load with Playwright** runs a smaller cohort of critical real-user journeys through the rendered UI. Each worker launches browser resources, so use it for end-to-end confidence and user-perceived behavior, not as the primary high-RPS generator.

Playwright workers and shards only parallelize the test cases or repetitions you schedule; they do not by themselves create a precise user-arrival model. Use a dedicated load project with an explicit bounded cohort/iteration count rather than turning the full functional suite into load traffic.

For a fully end-to-end load run, execute both layers against the same dedicated environment:

- Start backend traffic and reach the intended steady state.
- Run Playwright journeys during that load with a fixed worker count and isolated accounts/data.
- Assert UI results and durable backend effects while the system is pressured.
- Correlate both tools with the same run id in application logs, traces, metrics, and generated records.

The hybrid runner must wait for load-generator readiness, preserve both tools' exit codes, stop the background workload if either side fails, and still collect results and clean up.

Do not use Playwright's `APIRequestContext` as the main load generator. It is useful for setup, teardown, and functional API verification but does not replace k6 workload modeling and thresholds. Consider `k6/browser` only when unified protocol/browser metrics outweigh reuse of an established Playwright suite.

## Workload Model

Define the workload before writing scripts:

- Current and expected peak requests/second, concurrent users, request mix, payload sizes, and geographic distribution.
- Critical journeys and their frequency, think time, abandonment, retries, and background polling.
- Latency/error SLOs, data-freshness expectations, and capacity target.
- Stateful dependencies: authentication, rate limits, DB pool, Redis, queues, workers, RPC providers, webhooks, and third-party quotas.
- Environment differences from production, including instance count, autoscaling, dataset size, cache warmth, and observability.

Start endpoint selection from an endpoint inventory when one exists: the repository's routes, an OpenAPI spec, or recorded browser traffic. Reconcile it with production analytics/APM, critical journeys, changed hot paths, and query risk, then curate a reviewed project-local workload manifest such as `__tests__/load/endpoints.json`. Never convert the complete inventory directly into load traffic: discovery status is not proof that an operation is safe, representative, or suitable for concurrent execution.

Use production analytics when available. Model reads and writes together instead of hammering one easy endpoint unless the test deliberately isolates that endpoint.

Keep scenario logic separate from workload profiles so the same flow can run as:

- **Smoke:** small, bounded traffic on the daily scenarios, run every day as a regression signal.
- **Average load:** expected sustained traffic used as the comparison baseline.
- **Stress/breakpoint:** controlled ramp beyond expected capacity to find saturation and graceful-degradation behavior.
- **Spike:** abrupt traffic change that exercises scaling, queues, rate limits, and cache stampedes.
- **Soak:** sustained traffic that exposes leaks, pool exhaustion, queue drift, and storage growth.

## Safety Boundaries

- Default to a dedicated staging/performance environment (the stack profile's Environments row names it). Never run stress, spike, soak, or breakpoint tests against production without explicit approval in the current task.
- Add a base-URL allowlist, maximum VUs/arrival rate, maximum duration, and abort thresholds. Fail closed when required environment variables are absent.
- Use synthetic tenants, users, payment methods, wallets, and data. Make load records identifiable by run id and safe to delete.
- Use sandboxed or stubbed providers unless their load-test policy and quota explicitly allow the traffic. Do not accidentally load test an RPC, email, payment, analytics, or webhook vendor.
- Pre-create credentials and fixtures outside measured intervals. Never log access tokens, cookies, secrets, or raw PII.
- Define cleanup, cancellation, and emergency stop procedures before the run.
- Coordinate destructive writes, queue consumers, cron jobs, and webhook callbacks so retries remain idempotent and test data cannot escape the target environment.

## Backend and Data Coverage

Load tests must exercise and observe more than HTTP latency:

- Query count, slow queries, rows scanned, lock time, deadlocks, connection-pool wait, and replication lag.
- Cache hit/miss rate, evictions, hot keys, stampedes, Redis latency, and fallback behavior.
- Queue depth, oldest-message age, processing time, retries, poison messages, and worker saturation.
- Webhook/RPC deduplication, ordering, replay, rate limits, provider lag, and reconciliation.
- CPU, memory, event-loop lag, open connections, file descriptors, autoscaling, and downstream saturation.
- Correctness under concurrency: duplicate creation, lost updates, overselling, stale reads, permission leakage, and partial writes.

Do not bypass the application and load the database directly when the goal is system capacity. Direct DB benchmarks are diagnostic tests and must be labeled separately.

## Metrics and Quality Gates

Define both absolute SLO thresholds and regression comparisons:

- Request/journey p50, p95, and p99 latency.
- Error, timeout, retry, and dropped-iteration rates.
- Throughput achieved versus requested and time spent at steady state.
- Browser journey duration and relevant Web Vitals when they can be captured consistently.
- Saturation metrics for the database, cache, queues, workers, and compute.
- Business correctness metrics such as successful orders, unique events, final balances, and reconciliation totals.

Never invent universal latency numbers. Derive thresholds from product SLOs and a stable baseline. Compare identical workloads, data, environment, and cache state; repeat noisy runs before treating a small delta as a regression.

Start new performance gates as informational when the environment is noisy. Promote them to blocking only after the team understands normal variance. Use abort-on-failure thresholds for runaway errors or unsafe saturation.

## Test Data and Isolation

- Give each virtual user or Playwright worker unique identities and mutable records.
- Parameterize datasets without loading the full dataset independently in every virtual user.
- Separate setup, measured execution, validation, and teardown.
- Make write scenarios idempotent or uniquely keyed. Verify final persisted state after load stops; a `2xx` response alone is not proof of correctness.
- Control cache state explicitly: cold-cache and warm-cache runs answer different questions and must not share a baseline.
- Reset or version baselines after intentional workload, infrastructure, schema, or test-data changes.

## CI and Scheduling

Load tests run in two tiers, never per PR. Each feature with a user journey adds its load scenario in the same PR (see `coding`), and both tiers run the same scenarios; only the profile changes.

- **Daily (scheduled):** the scenarios marked `daily: true`, picked by score (see `regression-testing`, Daily And Manual Suites), at the smoke profile against staging, kept small: a few virtual users for a few minutes. It is a regression signal, not a capacity test. These thresholds are enforced by default from the first run:
  - p95 under 800 ms, overall and for each endpoint or action
  - failed requests under 1%, and checks over 99%

  A project may set a lower threshold from measured runs. A higher one needs a reason recorded in the stack profile. Compare each run's per-endpoint p95 with the median of the previous 7 runs, read from the stored run summaries, and flag a run more than 1.5 times slower, so a slowdown shows while it is still under the threshold. The run reports like the other daily checks (see `monitoring`'s alerting reference).
- **Manual (on demand):** every scenario, at a profile chosen when the run starts by hand, for example a `workflow_dispatch` with a profile choice (average, stress, spike, or soak), each with its own maximum virtual users and duration. Run it before a launch, a big change to a hot path, or an expected traffic event, against staging or a production-like environment, and state how that environment differs from production.
- **Production:** use only approved low-volume synthetic monitoring or controlled canary/green-environment tests; do not infer permission for destructive load.

Store machine-readable summaries and links to dashboards/traces as artifacts. Do not commit large raw result files. Add package scripts such as `test:load:smoke`, `test:load:average`, and `test:load:hybrid` when the project has package scripts.

Use TypeScript for k6 scripts when it fits the repository, but still run a separate type check: k6 transpiles TypeScript syntax and does not by itself provide complete type safety.

## Prove The Plan

A load test that passes proves the system met the plan. These checks show the plan itself is right:

- **The traffic shape comes from production.** Take the request mix, rates, payload sizes, and the hot keys (the busiest tenants, products, or accounts) from production logs or APM over a recent peak window. Before launch there is none: write each number as an assumption with its source (a product estimate, a comparable service), list them in the plan, and recheck them after the first month of real traffic.
- **Each scenario has been seen failing.** Run it once with a known slowdown on staging, such as a fault flag that adds 300 ms to one endpoint or a smaller database pool, and confirm its thresholds fail. A scenario that has never gone red proves nothing (see `../regression-testing/SKILL.md`, Prove the Test Can Fail).
- **It hit what it claims.** During the run, compare the server's own numbers (requests received per endpoint, database queries per second, cache hit rate, status codes) with what the generator says it sent. A gap means a CDN answered, auth failed fast and counted as success, or the generator saturated (see achieved versus requested throughput in Metrics and Quality Gates).
- **The data looks like production.** The database holds production-like volume and distribution: row counts, index sizes, and the skew toward hot keys. A load test against a nearly empty database says nothing about query cost.
- **Production grades the plan.** When production hits a limit the plan called safe, the plan was wrong. Record it like an escaped bug (see `../../operations/monitoring/SKILL.md`, When Something Breaks), and correct the workload model before the next run.

## Deliverables

For a load-testing task, provide:

- The capacity question and success/failure criteria.
- Scenario mix and workload profiles.
- Environment, seeded-data, and safety assumptions.
- k6 protocol scripts and any bounded Playwright load project, following the repository test layout.
- Commands/scripts for smoke, average, stress/spike/soak, and hybrid runs that actually apply the declared profile.
- Thresholds, run ids/tags, observability correlation, result artifacts, and cleanup.
- A baseline and regression policy, or an explicit note when no trustworthy baseline exists yet.
- The plan's proof (Prove The Plan): where each workload number came from or the assumption it rests on, the seen-failing run for each scenario, and the server-side comparison.
