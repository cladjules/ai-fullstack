# How the skills fit together

Every skill reads the project's stack profile (`docs/stack.md`) first. `project-setup` writes it from a description of what you want to build. Re-running it reports what is missing, asks again what was skipped, and updates any value you change. Tools named below are examples; each project picks its own.

## Timeline

| When | Skill | Writes |
| --- | --- | --- |
| **Initial setup** | `project-setup` | Stack profile with the key metrics the user chose, CI workflows, update-bot and scanner config, secrets store, branch protection, cost alerts, data inventory |
| **While coding** | `coding` | Threat model (risky changes), code, unit and API tests, a regression test per bug fix; for a journey change, a contract in the plan and a parallel build (code, E2E spec, load scenario, and alarms at once, then SQL, docs, and security checked against the code) |
| | `e2e-testing` | Browser spec with accessibility checks, and manual plan, for each journey; `@daily` tag by score |
| | `monitoring` | Metrics offered to the user, then the monitoring plan, including the daily trend report |
| | `monitoring`'s references | Instrumentation (telemetry), alarms and routes as code (alerting) |
| | `coding` (secrets reference) | A rule: secrets named in `.env.example`, values only in the store |
| | `deploy-rollback` | Backward-compatible migrations |
| | `load-testing` | A load scenario for each journey; `daily` mark by score |
| | `coding` (accessibility reference) | WCAG rules applied while building UI |
| **Pull request open** | `pull-requests` | PR title and body |
| | `code-review` | Findings P0 to P3, three passes for risky changes |
| | CI (per PR) | Unit, integration and API tests, the test-trust checks (fail-first on fixes, weakened-test flag), secret scan, code scan, dependency check, the PR-body check (the Proof table, the metric decision, `Introduced by:` on fixes, the agent footer). No E2E suite: a new or changed spec is run against staging before merge (the manual suite). Before and after screenshots of the pages a PR changes, at desktop and mobile width, in one PR comment |
| **Merge** | `release` | Version, release notes, tag |
| **Deploy** | `deploy-rollback` | Deploy plan, verification, rollback decision |
| | `monitoring` (alerting, telemetry) | Test-fire the new alarms, confirm the new signals |
| **Live** | `monitoring` | When something breaks: stop the damage, record manual fixes, then follow-ups (alarm, regression test, review rule); cost and quota alerts the same way |
| **Hourly** | `error-triage` | New production errors grouped by cause: a fix PR, a configuration step, or a missing alarm; a P1 at once with a rollback proposal (autopilot routine; on demand without one) |
| **Daily** | CI (scheduled) | The `@daily` subset (E2E with accessibility checks; load smoke, p95 under 800 ms), dependency scan, secret sweep, alert-route check, rollback rehearsal |
| | `monitoring` | Trend and slow-query report, notifies only on a regression |
| | `regression-testing` | Triage of a failing daily run |
| | `dependency-triage` | New findings become one PR with fixes or dated acceptances (from the autopilot, or by hand) |
| **Weekly** | `review-eval` | Scorecard of what agent PRs shipped (errors, regressions, reverts) and their review feedback (approvals with no changes, review rounds, misses by kind, cost per merged PR), and proposed skill or rule changes, each replayed before and after |
| **Monthly** | `maintenance` | Database and index findings, expiring decisions, and the maintenance log; guided or automated |
| **On demand** | `project-setup` | Re-run to see what is missing, answer what was skipped, or change a value |
| | Manual suite | Every E2E spec and load scenario at full depth (load at average, stress, spike, or soak) |
| | `coding`'s accessibility reference, `solidity-audit` | Manual accessibility audit, smart-contract audit |
| | `infra-review` | Availability, recovery and scaling review before a launch, after an availability incident, or quarterly |
| | `project-audit` | One ranked report of an existing project: bad practices in the code, dependency and secret scans, and the setup it is missing; fixes in PRs only for the findings picked |

## Flow

```
 SETUP          project-setup ──► docs/stack.md ──────────────┐  (every skill reads it)
                                                              │
 WHILE CODING   coding ─┬─► threat model (risky changes)      │
                        ├─► e2e-testing (browser spec + plan) │
                        ├─► monitoring ─► telemetry ─► alerting
                        └─► secrets rule · migrations (deploy-rollback)
                                  │
 PR OPEN        pull-requests ─► code-review        CI per PR: tests · scans · deps
                                  │                  (no browser E2E)
 MERGE          release ──────────┤
                                  ▼
 DEPLOY         deploy-rollback ─► verify ─► (rollback if triggered)
                                  │
 LIVE           alarm fires ─► fix ─► follow-ups (monitoring) ──┐
 HOURLY         error-triage: errors ─► fix PR · follow-ups ────┤
                                                                │
 DAILY          CI schedule: E2E · dependency scan · secret sweep
                monitoring: trends + slow queries ──┐           │
                regression-testing: failed run ─────┤           │
                dependency-triage: findings ────────┘           │
                                                                ▼
                                          new signal or alarm ─► monitoring
```

## Example tools

| Skill | Examples |
| --- | --- |
| `monitoring` (telemetry) | OpenTelemetry, Vercel OTel and Custom Metrics, AWS CloudWatch/X-Ray, Datadog |
| `monitoring` (alerting) | IaC: Terraform, CDK, Pulumi. Backend: CloudWatch + SNS, Datadog, Grafana. Delivery: PagerDuty, Opsgenie, Slack, email |
| `deploy-rollback`, `release` | GitHub Actions, Jenkins, Vercel, AWS CodePipeline; release-please, semantic-release |
| `infra-review` | IaC: Terraform/OpenTofu, CDK, CloudFormation, Pulumi, Kubernetes manifests. Live state: read-only AWS CLI, `kubectl`. Assessments: Resilience Hub, Trusted Advisor. Drills: Fault Injection Service, AWS Backup restore testing |
| `dependency-triage` | Dependabot (Renovate off GitHub). PR gate: `dependency-review-action`, or OSV-Scanner on private repositories. Fallback scan: OSV-Scanner. Trivy for containers |
| `code-review`, `coding` (secrets) | Semgrep, Gitleaks, TruffleHog, GitHub secret scanning (set up by `project-setup`) |
| `maintenance` | Postgres statistics (`pg_stat_statements`, `pg_stat_user_indexes`), `hypopg` for hypothetical indexes, the provider's SQL console or `psql` |
| `project-audit` | Gitleaks or TruffleHog over the git history, OSV-Scanner or Dependabot alerts, Semgrep or GitHub code scanning, knip, the project's own type check and linter |

## Testing stack

Use the smallest suitable layer, then add broader coverage where risk warrants it:

1. Unit tests for isolated logic and boundary conditions.
2. Integration tests for databases, queues, RPCs, Server Actions, and API routes.
3. Functional E2E tests, with accessibility checks, for every user journey: a scored daily subset, the rest in the manual suite.
4. Regression suites for previously broken behavior, contracts, data, visuals, and query plans.
5. Load tests with high-volume protocol traffic plus a small bounded Playwright cohort for browser realism.

Load tests must target an authorized non-production environment unless production testing is explicitly approved with hard traffic and abort limits.
