# Skill: Performance & Data Access

## Purpose

Make performance an architectural decision, especially for database reads, derived data, external ingestion, Next.js rendering, and caching. Load this skill with the relevant framework or database skill.

---

## 1. Start With the Read Path

Before implementing a data-backed feature, map the hot path and record:

- Expected request frequency, row counts, relationship cardinality, payload size, and external calls.
- The latency target and how stale the result may be.
- Whether the result is global, tenant-scoped, user-specific, or permission-sensitive.
- The system of record and the failure behavior when a dependency is slow or unavailable.

Choose the simplest strategy that meets correctness and freshness needs:

| Strategy | Prefer it when |
| --- | --- |
| Live query | The result needs current transactional state and an indexed, bounded query is inexpensive. |
| Stored aggregate/read model | The same expensive join or aggregation is read frequently and bounded staleness or write-time maintenance is acceptable. |
| Ingestion-time update | A webhook, RPC event, or provider response naturally contains the information needed to update derived state. |
| Scheduled aggregation | Computation is expensive, freshness is measured in minutes or longer, or periodic reconciliation is required. |
| Next.js static/ISR cache | Output is not request-specific and can be shared for at least 60 seconds. |
| Redis | Multiple processes need a shared low-latency value, lock, rate limit, or cache that the framework's static cache does not already cover. |

Do not denormalize or cache by reflex. Account for write amplification, invalidation, storage cost, consistency, and operational complexity.

---

## 2. Budget and Weight SQL Work

For every changed request, job, queue consumer, or event handler that touches the database, record a compact SQL budget before implementation:

| Field | Record |
| --- | --- |
| Workload | Expected operations per second, peak concurrency, burst behavior, and background-job overlap. |
| Query count | Calls per operation, including queries hidden by ORM relation loading; distinguish sequential from parallel calls. |
| Data work | Expected rows examined and returned, cardinality/fan-out, payload size, and growth over the planning horizon. |
| Time budget | Database execution and end-to-end p50/p95/p99 targets when the product SLO defines them. Otherwise mark the target unknown and add a baseline measurement task. |
| Contention | Transaction length, rows locked, hot rows, pool usage, replication impact, and competing readers/writers. |
| Evidence | Existing telemetry, representative `EXPLAIN (ANALYZE, BUFFERS)`, benchmark, load test, or the specific evidence still needed. |

Estimate database demand as well as request latency. A useful starting point is `operation rate × queries per operation`, adjusted for retries, scheduled jobs, and cache misses. Sequential query time contributes to request wall-clock time; parallel queries may reduce wall-clock time but still consume the sum of their database work and connections. Track pool wait, network time, ORM mapping, and serialization separately from database execution when they are material.

Assign the highest applicable risk weight; do not average away one dangerous characteristic:

| Weight | Typical conditions | Required planning and verification effort |
| --- | --- | --- |
| Low | Infrequent, bounded, indexed lookup on a small or slow-growing relation with low concurrency. | Inspect query shape, bounds, and matching indexes; add functional coverage. Measure only when an assumption remains uncertain. |
| Medium | Normal user-facing path, moderate concurrency or growth, pagination, joins/aggregates, or a background job sharing production capacity. | Capture query count and a representative plan/data distribution; compare measured timing with the path budget and check pool/concurrency impact. |
| High | Hot path, high concurrency, unbounded or rapidly growing data, N+1 risk, large join/aggregate/sort, write contention, migration/backfill, or a strict latency SLO. | Reserve implementation and review time for realistic plans and benchmarks, before/after evidence, and a bounded load or concurrency test with saturation signals. |

The weight controls review depth and evidence, not finding severity. A proven correctness or outage risk can still be severe on a low-frequency path. Do not use a universal millisecond threshold: derive budgets from the product SLO and the other work in the request. If a high-risk path cannot be measured safely, narrow the change or report the missing evidence and residual risk explicitly.

### Evidence handoff when database access is unavailable

Do not stop at “run an explain.” For every medium/high-risk query, and for any lower-risk query whose verdict depends on runtime evidence, give the user a self-contained evidence request containing:

- The request/job path, source file and line, reason for analysis, and whether the query is executed once, in a loop, or through an implicit ORM relation load.
- The exact parameterized SQL when it is present or can be generated reliably. If only ORM code is available, show that source and provide the project-specific method for capturing generated SQL; never present reconstructed pseudo-SQL as exact output.
- Sanitized representative parameter placeholders with types and selectivity guidance, such as a common tenant versus a large tenant. Never request secrets, raw PII, or copied production rows.
- A copy-paste command appropriate to the detected database and statement type. Prefer plain `EXPLAIN` when execution safety is unknown. Use `EXPLAIN (ANALYZE, BUFFERS, SETTINGS, FORMAT JSON)` for a read-only query only in an authorized representative environment where executing it is safe. Do not apply `ANALYZE` to a mutating statement or production database by default.
- The supporting outputs needed for interpretation, such as approximate table/index sizes, row counts, relevant index definitions, normalized query statistics, and the database version. Ask only for data that materially affects the verdict.
- A clear return request: which command outputs or artifact files the user should provide so the review can be completed.

Label the current result `unknown` or `plan-dependent` until the evidence is returned. Static issues such as an N+1 call site or an unbounded collection query can still be reported as confirmed without database access, but do not assign measured latency or claim a particular planner choice.

---

## 3. SQL and Query Shape

- Review the number of queries and the number of rows processed, not only the number of rows returned.
- Avoid N+1 queries, unbounded reads, over-fetching, and fetching child rows merely to count or aggregate them in application code.
- Do not add joins for data already present on the base table or available from a maintained aggregate/read model.
- Do not reject joins based on count alone. A selective indexed join can be cheaper and more correct than multiple application queries; inspect cardinality and the query plan.
- When a repeated join or aggregation dominates a hot read, compare a live query against a counter column, summary table, materialized view, or other purpose-built read model.
- Use `EXPLAIN` and, in a safe representative environment, `EXPLAIN ANALYZE` for non-trivial queries. Verify index use, estimated versus actual rows, join strategy, sorts, scans, and temporary data.
- Benchmark with realistic data volume and skew. Small development datasets hide fan-out and sequential-scan costs.

---

## 4. Derived Data at Ingestion Time

For data received from webhooks, RPC/event streams, queues, or provider syncs:

- Validate and deduplicate the input, persist the source event or durable cursor when replay is needed, then update derived state idempotently.
- Compute synchronously only when the work is small and the caller needs the result immediately. Otherwise acknowledge after durable acceptance and process it in a worker.
- Make duplicate delivery, out-of-order events, retries, partial failure, and chain/provider reorganization behavior explicit.
- Use a stable event identity or idempotency key. Keep source writes and derived updates atomic when they share a transactional boundary.
- Make every derived value rebuildable from a declared source of truth, and add reconciliation for drift where correctness matters.
- Watch for hot-row contention when many events update one counter or aggregate; shard, batch, or use a summary table when necessary.

---

## 5. Scheduled Aggregation and Backfills

Use a cron or worker when eventual consistency is acceptable or aggregation is too expensive for request/ingestion latency.

- Define the freshness SLA, schedule, ownership, retry policy, timeout, concurrency/locking, and alerting.
- Prefer incremental processing with a durable cursor or watermark over full rescans.
- Make jobs idempotent and safe to resume. Bound every batch and record progress without logging sensitive payloads.
- Avoid overlapping runs unless the work is deliberately partitioned.

Every new derived column, aggregate table, or changed formula needs a backfill plan:

1. Deploy the schema or read model without switching reads.
2. Start idempotent writes for new/changed data when safe.
3. Backfill historical rows in bounded, resumable batches with checkpoints and rate limits.
4. Reconcile counts/totals against the source of truth and expose progress or failures.
5. Switch reads only after coverage and correctness are verified; define rollback and cleanup.

For large datasets, account for locks, replication lag, index creation, provider rate limits, and production traffic.

---

## 6. Cache Deliberately

- Inventory existing browser, CDN, Next.js route/data, process-memory, and Redis caches before adding another layer.
- Prefer one authoritative cache for a value. If static/ISR output already shields the database at the required freshness, do not add Redis for the same result by default.
- When Redis is available, explicitly evaluate it for dynamic shared reads, expensive cross-route computations, coordination, rate limiting, or multi-instance workloads that framework caching does not cover.
- If multiple cache layers are justified, document ownership, cache keys, TTL ordering, invalidation propagation, stale behavior, and the maximum total staleness. Avoid independent TTLs that multiply stale time.
- Include tenant, locale, permissions, and all other result-shaping inputs in cache keys. Never place private or user-specific data in a shared cache entry.
- Define behavior for misses, stampedes, Redis failure, partial invalidation, and deploys. Use request coalescing or a lock for expensive hot misses where needed.
- Invalidate or update the narrowest relevant key/tag after mutations. Prefer event-driven invalidation when changes are known over very short polling TTLs.

---

## 7. Polling, Request Fan-Out, and Realtime Updates

- Avoid polling by default. Prefer event-driven invalidation, subscriptions, webhooks, server-sent events, or WebSockets when the source can signal changes reliably.
- When polling is necessary, use the longest interval that satisfies the freshness requirement. Give it one clear owner, deduplicate concurrent requests, pause while the page is hidden or offline, add backoff and jitter after failures, cancel stale requests, and stop polling when the data is no longer visible or needed.
- Measure the total request fan-out for each page or workflow. Do not call many endpoints merely to assemble small pieces of data that are always rendered together.
- When related data shares authorization, freshness, and cache behavior, prefer one purpose-built aggregate endpoint, server-side data function, or read model that returns only the fields the view needs. Keep endpoints separate when they have meaningfully different permissions, ownership, reuse, failure isolation, or refresh cadence; parallelize independent calls when consolidation would create an oversized or tightly coupled contract.
- Bound aggregate responses and make partial-failure behavior explicit. Replacing many small calls with one endpoint must not introduce unbounded reads, excessive over-fetching, or a single opaque failure for unrelated data.
- For WebSocket or other high-frequency streams, centralize each logical subscription and treat messages as invalidations or state deltas rather than forcing a full refetch or render for every event.
- Accumulate, deduplicate, and coalesce compatible events, then update UI state at an intentional cadence such as one animation frame or a bounded flush interval. Apply urgent user-visible or correctness-critical events immediately when batching would violate the product requirement.
- Define snapshot-plus-delta initialization, ordering/version checks, reconnect and resume behavior, backpressure, maximum batch size, flush timeout, stale-state indicators, and a full resynchronization path. A live connection is not the durable source of truth.

---

## 8. Verification

For performance-sensitive changes, report evidence proportional to the risk:

- Query count and representative query plans.
- Planned versus measured database and end-to-end p50/p95/p99 latency, with pool wait and other material non-query time separated.
- Expected versus observed query rate, rows examined/returned, connection use, lock time, and saturation for medium/high-risk paths.
- Before/after latency, throughput, request count, polling frequency, rows scanned, payload size, UI update frequency, or cache-hit rate.
- Cache hit, miss, bypass, invalidation, and stale-serving behavior.
- Request fan-out and transferred bytes for important pages; for realtime paths, event rate, coalescing ratio, reconnect behavior, and render/update count under bursts.
- Correctness tests for duplicate/out-of-order ingestion, job retries, and backfill resume/reconciliation.
- The remaining bottleneck or uncertainty when production-scale measurement is unavailable.

Do not claim an optimization from code shape alone when it can be measured safely.

Production trends and slow queries arrive in the daily report defined in `../../operations/monitoring/SKILL.md`, or in the monthly pass in `../../operations/maintenance/SKILL.md` when there is no database access. When either flags a regressing path or a new slow query, start from the measured query plan, not from a guessed index.

When a change adds an index, run the index eval in `../../operations/maintenance/SKILL.md`: the plan before shows the problem, the planner uses the new index, and production scans it a week after deploy.
