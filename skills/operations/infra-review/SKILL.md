---
name: infra-review
description: Review a system's infrastructure for availability, resilience, and scalability — multi-AZ redundancy, single points of failure, what the internet can reach around the edge (an open origin, a public database or admin tool), backups and tested restores, RTO/RPO, failover, autoscaling, quotas, and data-tier limits — reading infrastructure-as-code first and the live cloud account read-only second. AWS in depth; the method applies to other clouds and managed platforms. Use for an architecture or production-readiness review, before a launch or traffic increase, after an availability incident, or when a change touches IaC; use load-testing to prove capacity numbers and deploy-rollback for release mechanics.
---

# Infrastructure Review

Read the project's stack profile (`docs/stack.md`) before choosing tools. When it is missing or does not cover hosting, regions, or the IaC tool, run `project-setup` for that area rather than guessing. For AWS, load `references/aws.md` for the per-service checks and read-only commands.

## Goal

Find what takes the service down or loses data before it happens, and say what each fix costs. A review is done when every tier has a named failure domain, every data store has a stated and evidenced RPO/RTO, and every scaling path has a named ceiling compared against expected peak.

## Non-Negotiable Review Rules

1. **Read-only.** A review never changes infrastructure. Use describe/list/get calls and plans only. Fixes are proposed as IaC changes and ship through a normal PR and `../deploy-rollback`. A drill or game day that breaks something on purpose is a separate, approved activity in a non-production environment.
2. **Confirm the account and region first.** Name back the account, profile, and regions the read-only identity check reports (see `project-setup` Connect Accounts). Reviewing the wrong account produces a confident, wrong report.
3. **Evidence on every finding:** an IaC `file:line`, or the read-only command and the field it returned. A claim without evidence goes under Unknowns with the check that resolves it.
4. **Targets come from the owner.** Ask for the availability target and the RPO/RTO per data store. When none exist, propose figures from the business impact, label them proposals, and judge against them. Never present an invented target as the owner's.
5. **Select only the fields a check needs.** Several describe calls return environment variables and connection settings (Lambda, ECS task definitions, launch templates). Use `--query` or `jq` so secret values never reach the transcript, and never call secret-reading APIs (see `../../coding/skills/secrets.md`).

## Inputs

- **IaC:** Terraform/OpenTofu, CDK, CloudFormation/SAM, Pulumi, Serverless, Kubernetes manifests and Helm charts. IaC states what was intended; it is read first.
- **Live state:** read-only CLI calls with the user's named profile. Live state shows what actually runs.
- **Drift:** a resource that is live but not in code, or a setting that differs between them, is a finding in itself. Console-only resources cannot be reviewed in a PR, reproduced, or restored by redeploying.
- **Settings the code does not own:** values the IaC ignores after creation (for example Terraform `ignore_changes` on a service's task count or task definition), values autoscaling sets, and values changed by hand with the CLI. Code cannot show them, so read them live.
- **Stale notes:** rollout docs, READMEs, and TODO lists drift from both code and account. When they disagree, live state wins; record the disagreement so the doc gets fixed.
- **Operational evidence:** the monitoring plan, the latest load-test results, recent postmortems, backup and restore job history, and the provider's own assessments when already enabled (for example AWS Resilience Hub, Trusted Advisor, or the Well-Architected Tool). Read them; do not enable new services during a review.

## Workflow

1. **Set the targets.** Availability target, RPO/RTO per data store, expected peak and 12-month growth, and the cost constraint. As a reference, 99.9% allows about 43 minutes of downtime a month, 99.95% about 22, and 99.99% about 4.
2. **Map the paths.** Every hop of the request path from DNS to the data store, the async path (queues, jobs, crons, webhooks), and every external dependency. Write it as the tier table in the output.
3. **Name each tier's failure domain.** Ask, for every component, what happens when one instance, one AZ, the region, or the provider fails. A component that runs in one place is a single point of failure until proven otherwise.
4. **Check what the internet can reach** (Edge and Exposure, below).
5. **Check data protection and recovery** (below).
6. **Check scaling and ceilings** (below).
7. **Check dependency handling:** timeouts, retries, degradation.
8. **Check operations:** health checks, deploys across AZs, and whether monitoring sees each failure mode.
9. **Report** findings ranked by severity, each with an IaC fix, its cost, and how to verify it.

## Availability

- In production, every stateless tier runs at least two instances spread across at least two AZs, and the minimum stays at two or more after scale-in.
- Non-production may run one of each to save cost. Record it as a decision, and keep the redundant shape one setting away, so a failover drill can bring it back before the test and drop it after.
- **Check that a service can run twice before recommending a second instance.** Schedulers and periodic jobs, anything that assigns sequence numbers, and consumers that assume ordering need a lock or leader election first. Until then, the availability answer is fast replacement, and the deploy stops the old task before starting the new one. State the downtime this causes.
- **Survive losing one AZ without scaling up.** The remaining AZs carry peak load with the capacity already running, because during a zonal event the scaling control plane, instance supply, or quota may not deliver. With three AZs, that means each AZ runs at most about two-thirds of its capacity at peak.
- Load balancers span every AZ that has targets, and their health checks catch a broken instance without failing every instance when one shared dependency is down. Keep liveness shallow and put dependency checks in readiness.
- The health-check interval and thresholds decide how fast new capacity takes traffic and how fast a broken target leaves. The deregistration delay covers the longest in-flight request.
- **Production shares nothing with non-production.** Environments in one cloud account share every account quota and limit: a non-production load test can use up production's function concurrency or vCPU quota. Separate accounts fix this; until then, report it as a finding.
- **Provider incidents reach on-call.** AZ and service problems the provider announces (AWS Health, a platform status feed) go to the alert channel. Filter them to real issues, so scheduled notices don't train people to ignore the channel.
- The primary database has a synchronous standby in another AZ with automatic failover. Caches with failover have replicas in another AZ. Queues, object storage, and serverless functions are regional when the service offers it.
- **Hidden single-AZ components:** one NAT gateway serving private subnets in every AZ, block volumes and instance storage, a single-node cache, a one-zone file system, a database or Redis self-hosted on one instance, a cron or scheduler on one machine, a function attached to subnets in one AZ, a bastion everything depends on, and a single third-party provider such as one RPC endpoint, one email sender, or one payment gateway.
- **DNS and certificates:** certificates renew automatically (imported certificates usually do not), domain registration has auto-renew on, and DNS TTLs allow a failover to take effect within the RTO.
- **Region strategy is a stated decision.** Most services meet their target with a single region, multiple AZs, and backups copied to another region. Recommend multi-region active/passive or active/active only when the availability target or a regulation requires it, and state its cost and its data-consistency trade-off.

## Edge and Exposure

The edge (a CDN, a WAF, the host's firewall) absorbs floods and scanners only for traffic that has to pass through it. Whatever answers around it takes the flood, and the probes, directly. Automated scanners sweep whole address ranges for open databases, cluster APIs, secret stores, and state files, so a public address is found within hours whether or not anyone links to it.

- **The origin accepts traffic only from the edge.** When a CDN or WAF sits in front of a server the team runs (a load balancer, instances, containers, a Fly or Render app), a request sent straight to the origin is refused. An allowlist of the CDN's addresses alone lets in every other customer of that CDN, so pair it with something only this edge has: CloudFront's origin-facing prefix list plus a secret header the origin checks, or a VPC origin with no public address; Cloudflare's Authenticated Origin Pulls or a Tunnel. A CDN put in front of a managed host leaves the host's own URL open (for example a `*.vercel.app` address behind Cloudflare): block it, or record it as a decision. An origin that answers directly is High: a flood skips every edge rule.
- **No admin surface on a public address.** Databases, caches, the Kubernetes API, Vault, Grafana, message-broker consoles, SSH, and buckets holding IaC state or backups answer only on a private network or behind single sign-on. A security group open to the internet on any port other than 80 and 443, a publicly accessible database, a public cluster endpoint with no address limit, or a bucket with no public access block is a finding: High for a data store, a state bucket, or a secret store. The app's firewall does not protect these, because scanners reach them by address.
- **Edge rules live in code.** WAF rules, rate-limit rules, and bypasses are defined in the IaC or the platform config the repository holds. A rule set in the console is drift (Inputs), and the next apply can drop it.
- **The routes people abuse have a rate limit** (sign-in, sign-up, one-time codes, password reset, an RPC or paid-API proxy, AI and export endpoints), at the edge or in the app (`coding`, Implementation). A flood on one of them holds database connections and spends provider quota like any traffic spike. Name each route without one.
- **On a managed host that is its own edge** (Vercel, Netlify), there is no origin to lock. Check that the host's managed bot and WAF rules are on, the rate limits above exist, and the stack profile's Firewall row matches what is live.

## Data Protection and Recovery

- Each data store's backup frequency meets its RPO. Point-in-time recovery is on where the store supports it, and retention covers the longest time a corruption could go unnoticed.
- **A backup nobody has restored is not a backup.** Look for a restore within the last quarter, timed against the RTO, in the backup history or a restore drill record. If there is none, the finding is "restore untested", and the fix is a scheduled restore drill that alerts when it fails.
- At least one copy sits outside the blast radius of an account compromise or a bad deploy: another region, another account, or a locked backup vault.
- Stateful resources cannot be deleted by accident: deletion protection is on, IaC marks them retain or prevent-destroy, a final snapshot is taken on destroy, and object storage has versioning (plus object lock where data must be immutable).
- Failover has been exercised in a non-production environment under load, and its measured time is recorded against the RTO.
- **A failover drill watches the clients, not only the provider's event:** reconnects, per-request retry limits that fail calls during the switch, writes still reaching the demoted node (read-only errors), jobs enqueued versus processed versus lost, and subscriptions re-established. Record the date, the load, and each result in a table. A drill that was planned but whose results table is still empty means failover is untested.
- Replica lag, failover events, backup failures, and "no successful backup in N hours" each have an alarm (hand these to `../monitoring`).
- **An alarm with no data can never fire.** Look for resilience alarms stuck in insufficient-data: a metric published per node while the alarm watches the group, a wrong dimension, or a metric that stopped when an optional feature was turned off.

## Scalability

For every tier, record how it scales, what metric drives scaling, its minimum and maximum, how long new capacity takes to serve traffic, and its hard ceiling.

- **The scaling metric tracks load.** Use requests per target, queue depth, or age of the oldest message. CPU alone misses I/O-bound and connection-bound services.
- **Scaling has to beat the lead time.** Measure the time from a breach to new capacity serving traffic; it is often minutes. Target tracking acts only after several breaching periods, so add a step policy that reacts after one period, and set the target low enough that headroom covers the lead time.
- **Late metrics delay scaling and alarms.** Some services publish metrics minutes late. An alarm that evaluates only the latest period treats the missing point as OK and fires late. Evaluate over a window, and treat missing data as missing.
- **Spread load evenly.** Round-robin routing with uneven request cost leaves one target saturated while the others idle. Routing to the target with the fewest outstanding requests spreads it.
- **Maximums are deliberate.** A maximum equal to the minimum is fixed capacity. A maximum the account quota cannot satisfy is fiction.
- **Connection math at the maximum:** every service at its autoscaling maximum, times its pool size, stays under the database connection limit, with the margin stated. Connection alarms follow from the instance class's limit and are re-derived when the class changes; a threshold set for the old class either fires constantly or never.
- **Poolers cost memory.** Each idle backend a pooler or proxy keeps open holds memory on the database. On a small instance, a high idle share can push the database into swap; cap the idle share.
- **Burstable classes run out of credits.** A sustained-load database or service on a burstable class (credit-based CPU) slows down when its credits run out. Move it to a non-burstable class, or alarm on the credit balance.
- **Ceilings to check:** account and service quotas (concurrent functions, vCPUs, network interfaces, API throttles, email sending), database connections (serverless compute needs a connection pooler or proxy), single-writer database instance size, storage throughput against its baseline, hot partitions and partition keys, cache memory and eviction policy, NAT gateway bandwidth and ports, and third-party rate limits.
- **Size from measured use.** An oversized node is a cost finding. A resize uses the measured peak over a normal cycle and states the headroom left.
- **Flag one-way changes.** Storage cannot shrink, and some storage changes block further changes for hours. Grow storage when measured use approaches the limit, not ahead of need.
- **Scale-to-zero adds a resume delay.** Callers retry on the resume error, and their timeout is longer than the resume time.
- **State that blocks horizontal scale:** sessions in memory, files on local disk, in-process schedulers or locks, and websocket affinity without a shared pub/sub.
- **Queue spiky writes.** Writes that arrive in bursts go through a queue with a dead-letter queue, an idempotent consumer, and a bounded retry.
- **Name the first ceiling.** The headline is the ceiling closest to expected peak with growth: "the database connection limit is reached at about N concurrent requests". It comes from load-test evidence or is labeled an estimate.
- A scalability claim without a load test is an estimate. Hand each ceiling to `../../testing/load-testing` with the profile that would prove or refute it.

## Dependency Handling

- Every network call has a timeout shorter than its caller's. A call without a timeout turns a slow dependency into an outage.
- Retries are bounded, use exponential backoff with jitter, and apply only to idempotent operations or carry an idempotency key.
- A failing dependency is isolated: a circuit breaker or fallback stops one slow provider from holding every worker or connection.
- The service has a stated degraded mode for when the cache, a read replica, or an external provider is down, and serves it rather than failing the whole request.
- **A blockchain RPC is a provider with two extra traps.** A public endpoint rate-limits by source address, and serverless functions share their outgoing addresses with other tenants, so other people's traffic can get the app throttled. Use a keyed endpoint with a second provider as fallback, and a fixed outgoing address when a provider allowlists by address. Monitoring tells a throttle (429) apart from an outage and from the app's own indexer falling behind (`monitoring`, Alarm Design).

## Proposing Fixes

- **Each fix has its own rollout risk.** State the order (non-production first), the disruption it causes, and whether it can be reversed. For example, moving an AZ's route to a new NAT gateway drops that AZ's open outbound connections once, and a new NAT address breaks any partner allowlist on the old one.
- **Check platform constraints before proposing.** A managed service can refuse a combination the design assumes. For example, RDS does not create a read replica when the primary's master password is managed by Secrets Manager, except for SQL Server and Db2 (see `references/aws.md`). An unmet prerequisite is part of the fix.
- **A fix that adds cost updates the budget alert in the same change,** with the expected monthly cost.
- **The fix is not done when it merges.** Done means applied, verified live, and the drill or measurement that proves it recorded.

## Managed Platforms

On a managed platform such as Vercel, Netlify, Cloud Run, Supabase, or Neon, the provider owns compute redundancy. Review what remains with the team:

- **Region placement:** compute in the same region as the database. A function far from its database adds latency to every query and fails with the link between them.
- **The database plan:** whether it has an automatic-failover standby, point-in-time recovery, backup retention, and read replicas. Read the provider's current plan documentation; these differ by tier and change over time.
- **Connections:** serverless functions reach the database through the provider's pooler, and pool size times concurrency stays under the connection limit.
- **Platform limits:** function duration, concurrency, payload size, and plan quotas, compared against peak.
- **Provider dependency:** the plan when the provider or its region is down, at minimum a status-page subscription, an exportable backup in another location, and DNS you control.

## IaC Change Rules

When a diff touches infrastructure code, `code-review` applies these rules:

- **Replacement of a stateful resource destroys its data.** Read the plan or diff, not only the code: `terraform plan` (`-/+` or "forces replacement"), `cdk diff` ("requires replacement", or a changed logical ID), or a CloudFormation change set. Creating a change set is itself an API write, so ask first.
- Deletion protection, retain or prevent-destroy policies, final snapshots, and backup retention are never turned off or shortened without a stated reason.
- Multi-AZ, replica count, automatic failover, and minimum capacity are never reduced without a stated reason and its availability cost.
- New subnets, node groups, and services span at least two AZs.
- A new data store arrives with backups, point-in-time recovery, deletion protection, and alarms in the same change.
- A new scaling setting states its metric, minimum, maximum, and the quota that bounds it.
- **An apply only knows what is in code.** Anything set by hand on a live resource (a task definition's settings, a parameter, a count) is dropped or reverted when the apply re-creates it. Before every apply, compare the plan with live state, and automate the comparison as a plan check that fails on a dropped or changed setting.
- An alarm threshold derived from an instance class changes in the same diff as the class.

## Severity

| Level | Meaning |
| --- | --- |
| Critical | A single failure or mistake can permanently lose data, or there is no restorable backup. |
| High | One instance or one AZ failing takes the service down, recovery exceeds the RTO, or the origin, a data store, or an admin tool answers from the internet around the edge. |
| Medium | Service degrades when an AZ is lost, a ceiling sits below twice the expected peak, or a restore or failover is untested. |
| Low | Hardening, cost or efficiency, or a missing alarm on a failure mode that is already redundant. |

## Trigger and Cadence

- **When:** before a launch or an expected traffic increase, when adding a data store, queue, region, or provider, when putting a CDN or firewall in front of the app, after an availability incident (see `../monitoring`, When Something Breaks), and as a full review once a quarter.
- **Runs on:** a PR that touches IaC, when its code review runs (`code-review` applies the IaC change rules above). A full review is on demand. Neither runs by itself: a person or agent starts it.
- **Keep current:** a scheduled restore drill and a failover drill in non-production, each alerting when it fails, and a re-check of ceilings after every load test that moves them.

## Anti-Patterns

- Treating "it runs on a managed service" as a resilience answer without checking the plan's failover, backups, and limits.
- Multi-AZ compute in front of a single-AZ database.
- Relying on autoscaling to recover from an AZ loss.
- Backups with no restore history.
- A health check that marks every instance unhealthy when one shared dependency is down.
- Retries without backoff or limits, which turn a blip into a self-inflicted overload.
- Fixes applied in the console, so the IaC drifts and the next deploy reverts them.
- Settings changed by hand on a live resource, which the next apply silently drops.
- A redundancy fix merged but never applied, or applied but never drilled.
- Resilience alarms that have never received data.
- Recommending multi-region without stating its cost and consistency trade-off.
- A CDN or WAF in front of an origin that still answers on its own address.
- Hand-written path or user-agent block lists in place of the provider's managed rules: a host that serves only its build output has no `.env` or `.git` to protect, and scanners fake their user agent.

## Output Format

```markdown
### Scope
[Account, profile, regions, IaC sources read, what was not reachable]

### Targets
| Target | Value | Source (owner / proposed) |

### Architecture
| Tier | Component | Failure domain | Redundancy | Evidence |

### Exposure
| Surface (origin, data store, admin tool, bucket) | Reachable from (internet / edge only / private) | Rate limit or edge rule | Evidence |

### Findings
| Severity | Finding | Blast radius | Evidence | Fix (IaC) | Cost | Verify |

### Recovery
| Data store | RPO target / actual | RTO target / actual | PITR | Last restore test | Off-account copy |

### Scaling ceilings
| Tier | Scales on | Min / max | First ceiling | Headroom vs peak | Evidence (load test / estimate) |

### Hand-offs
[Alarms for monitoring, load tests to run, drills to schedule]

### Unknowns
[What could not be checked, and the read-only check that resolves it]
```
