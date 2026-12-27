---
name: maintenance
description: Run a project's periodic health pass — database performance and indexes (slow queries, N+1 query counts, index evals, unused, duplicate and missing indexes, table health, SQL budgets against real numbers) plus the other skills' recurring checks. Checks first for database access it can use (a stats-only connection or a signed-in provider CLI) and runs the read-only checks itself; otherwise offers to set access up, or guides the user step by step with exact queries to run and paste back. Treats the database its access reaches as the one to check, and fixes what it can prove (index drops and replacements, with their migrations) in a pull request instead of only proposing them. Use monthly, after a big release or traffic change, before adding an index, when the daily report flags a slow query, or when the user asks for maintenance or a database health check.
---

# Maintenance

Read the project's stack profile (`docs/stack.md`) before choosing tools, and the maintenance log (`docs/maintenance.md`) before choosing checks. When the profile does not say where the database runs, ask, and record the answer through `project-setup`.

## Goal

Keep a running system healthy between features: find slow queries, N+1 patterns, missing and wasted indexes, and decisions that quietly expired, before they become incidents. A pass ends with dated findings, each backed by the query output that shows it; a pull request with the fixes the evidence proves; and a log the next pass starts from.

## Access: Check First, Then Run It Or Guide

Start every pass by finding the access that already exists, for each environment, without asking. Run every check you can, and give the user steps only for what you cannot. Never ask for a password, a token, or a connection string in the chat (see `../../coding/skills/secrets.md`).

1. **Check, without reading any secret:**
   - **A connection the project already has:** run `scripts/runDbChecks.sh` without `--execute`. It looks in the environment, then in the project's env files (`.env.agent.local` first, then `.env.local`, `.env.development.local`, `.env.development`, `.env`), for `DB_STATS_URL` first (a stats-only role), then `DB_URL`, `DATABASE_URL`, `POSTGRES_URL`, `POSTGRES_URL_NON_POOLING`, `SUPABASE_DB_URL`, and `DIRECT_URL`, and prints only the variable, where it was found, and the host and database. `--var` takes the name the stack profile's Maintenance row gives, and `--env-file` another file such as `.env.production`. Never open the env files yourself (the guardrails deny it); the script reads them, prints no value, and hands the password to `psql` through `PGPASSWORD` rather than the command line (see `../../coding/skills/secrets.md`, Agents And Credentials). Also list `~/.pg_service.conf` entries by name only (`grep '^\[' ~/.pg_service.conf`).
   - **The database:** the one the access reaches is the one to check. The user chose it by setting up that access, so never hold findings back, or ask for another environment, because it is not production; record which one it is in the log. Only a local database is the exception: the script flags it, since its statistics show local use only, and then ask once for access to a shared one.
   - **A provider CLI signed in and linked to the project:** for Supabase, `supabase inspect db outliers` and `supabase inspect db calls` cover checks 1 and 2, and its other `inspect db` reports cover indexes and table health (`supabase inspect db --help` lists them for the installed version). They use the CLI's own sign-in, with no connection string. Use another provider's equivalent when it has one.
   - **A client to run the file:** `psql`, or the Postgres driver the project already uses. The file has no `psql`-only commands.
2. **Automated (access found).** Run the checks yourself: `scripts/runDbChecks.sh --execute --out <file>`, `psql "service=<name>" -X -v ON_ERROR_ROLLBACK=on -c 'BEGIN READ ONLY' -f references/postgres-checks.sql -c 'ROLLBACK'`, or the provider CLI's reports. The checks run inside a read-only transaction, so even the app's own read-write connection cannot write. That connection can still read rows, so offer the stats-only role below once, and record the answer in the stack profile's Maintenance row. When the user keeps the app's own connection (for example `DATABASE_URL`), that is settled: never recommend the role again, in the log, the report, or a follow-up. Read the output yourself. Fall back to guided only for what that access cannot run, for example `EXPLAIN` under a stats-only role. Never print, echo, or log the connection.
3. **No access found: offer it once.** The user sets it up, never in the chat:
   - **A stats-only role** (below), stored where you can use it without seeing it: an entry in `~/.pg_service.conf` and a line in `~/.pgpass` (`chmod 600`) that the user writes, then `psql "service=<name>"`. Outside the project, it can never be committed or loaded by the app. An exported variable works only when it is set before the agent session starts, because each command may run in a fresh shell.
   - **Or `.env.agent.local`** in the project, when the user prefers a file there: it holds only `DB_STATS_URL` for the stats-only role, never the app's own connection, and its `.local` suffix keeps it out of git under the usual `.env*.local` ignore rule (check the project's `.gitignore` covers it). `runDbChecks.sh` reads it first.
   - **Or the provider CLI:** the user signs in and links it (`supabase login`, then `supabase link`).
   - **No client:** offer to install `psql` (for example `brew install libpq`), and install it only on approval.

   Record the answer in the stack profile's Maintenance row: automated, with the service or variable name, or guided.
4. **Guided (no access, or the user declines).** Give the user one check at a time: the query from `references/postgres-checks.sql`, where to run it (the provider's SQL console or `psql`), what it shows, and what to paste back. Read each result and explain it before giving the next step. If the user prefers one batch, give them the `psql -f` command from the top of the file and ask for the output file.

**Offer a stats-only role once** (step 2), so automated mode cannot read data; the user may keep the app's own connection instead, and the recorded answer stands. The role reads statistics and query text, never a table's rows. If the provider refuses the grant, use its built-in read-only monitoring role, or stay guided.

```sql
CREATE ROLE maintenance_stats LOGIN CONNECTION LIMIT 2;
GRANT pg_read_all_stats TO maintenance_stats;
ALTER ROLE maintenance_stats SET default_transaction_read_only = on;
ALTER ROLE maintenance_stats SET statement_timeout = '5s';
-- Set the password in the console with \password maintenance_stats, never in the chat.
```

The limits make a leak harmless: the role reads no rows, writes nothing, holds at most two connections, and stops any query after 5 seconds.

This role cannot run `EXPLAIN`, which needs read access to the tables, so index evals on production stay guided.

Rules for every pass, in both modes:

- **Read-only.** Statistics, the system catalog, and plain `EXPLAIN`, which plans a query without running it. `EXPLAIN ANALYZE` runs the query, so it runs only on staging or a restored copy with realistic volume.
- **No changes in the console.** Never create, drop, or alter anything during a pass. Every change goes through a migration in a PR, with `CREATE INDEX CONCURRENTLY` or `DROP INDEX CONCURRENTLY` on large tables.
- **Fix in a pull request.** Act on findings, do not only propose them. Every fix the evidence proves goes into one pull request from the pass, together with the log entry: an unused or duplicate index dropped, an index replaced by one its query can use, a missing index the app filters on, an N+1 with its regression test. Generate the migration with the project's own tool, follow its migration rules (backward compatible with the deployed code), and never apply it yourself: the project's deploy does. Only a finding that needs a product decision or more evidence stays a proposal, and its log row says what would settle it.
- **Nothing sensitive is pasted.** The checks return statistics, table and index names, and query text with `$1` placeholders. An app that inlines values into its SQL can leave emails or addresses in that text, so ask the user to check before pasting. Never ask for table rows.

## Trigger And Cadence

- **Monthly,** as the autopilot's `maintenance` routine (`autopilot-setup`), posting its findings to the job-reports channel; without an autopilot, by hand. No agent runs in CI.
- **After** a big release, a migration on a large table, or a traffic change.
- **Before** an index is added: run the index eval.
- **When** the daily report (see `../monitoring`) flags a slow path or a new slow query.
- **When** the user asks for maintenance or a database health check.

## Database Checks

The numbered checks are in `references/postgres-checks.sql` (Postgres 13 or later). For another database, run the same checks with its own statistics views and say which ones have no equivalent.

### Trust the numbers first (check 0)

- Statistics count from `stats_since`. When it is empty, they were never reset: count from `server_started` to be safe.
- A verdict that an index is unused needs at least 30 days of statistics covering a full business cycle, so month-end jobs and monthly reports have run, and a search of the code: no query filters, joins, or sorts on its leading column, or the only query does so in a form the index cannot serve (for example `lower(column)` against a plain index on `column`).
- Statistics are kept per server. When the stack profile lists read replicas, an index unused on the primary may serve reads on one: run the index checks on each replica the access reaches before dropping it.
- Without `pg_stat_statements`, checks 1 and 2 cannot run. Say so, and propose enabling it in the provider's settings.

### Slow queries (check 1)

The queries with the most total time are where the database spends its effort. For each of the top five:

- Find the code path that sends it, and its SQL budget in the feature doc.
- Decide: within budget, needs an index (run the index eval), needs a query change, or needs a stored or derived value (see `../../coding/skills/performance.md`).
- A low `cache_hit_pct` with a high mean time means the query reads from disk.

### Query counts and N+1 (check 2)

A cheap query with a huge call count and about one row per call, looked up by id, is usually an N+1: one query per item in a loop.

- Compare its calls with how often the operation that sends it ran in the same window, from telemetry such as request counts or the operation's duration metric.
- More than one call per operation for a per-item lookup is a finding.
- The fix carries a query-count regression test (see `../../testing/regression-testing`), so the N+1 cannot come back unnoticed.

### Index eval

An index has to prove it works before it ships and after. Each step has a result that can fail:

1. **The problem exists.** Plain `EXPLAIN` of the query with representative parameters, on production (guided) or on staging with realistic volume. It must show the cost the index is meant to remove: a full scan on a large table, or far more rows read than returned. If the plan already uses a good index, the new one solves nothing: stop there.
2. **The planner would use it.** Where the `hypopg` extension is available, create a hypothetical index and run `EXPLAIN` again; the plan must switch to it. A hypothetical index builds nothing and lasts only for the session:

   ```sql
   SELECT * FROM hypopg_create_index('CREATE INDEX ON orders (user_id, created_at)');
   EXPLAIN SELECT id, total FROM orders WHERE user_id = 42 ORDER BY created_at DESC LIMIT 20;
   ```

   Without `hypopg`, check on staging with realistic volume once the migration is applied. On a small table the planner can rightly prefer a full scan; that is not a failure of the index.
3. **Production uses it.** About a week after deploy, run check 8 for that index. `idx_scan` must be above zero, and the query's mean time in check 1 must have dropped. An index still at zero costs every write for nothing: drop it in the next pass's pull request.

Record the three results with the index's rationale comment or in the feature doc.

### Index cleanup (checks 3 to 6)

- **Unused (check 3).** Drop it in the pass's pull request when the statistics are at least 30 days old, the code search confirms no query can use it, it is unused on every replica the profile lists, and its rationale comment does not name a rare job that needs it. When its query uses a form it cannot serve, replace it with an index that matches that form instead. Keep a foreign-key index when parent rows are deleted or their keys change, even with few scans: without it each such change scans the child table.
- **Duplicates and overlap (checks 4a, 4b).** Keep one of each exact duplicate. An index whose columns are the leading columns of another index on the same table is usually redundant. Keep unique indexes and anything that enforces a constraint.
- **Foreign keys with no index (check 5).** Add one when parent rows are deleted or updated, or when the app joins or filters on that column.
- **Large tables read by full scans (check 6).** Many rows per full scan on a big table means a query is missing an index. Find it in check 1, then run the index eval.

### Table health (checks 7 and 9)

- A high share of dead rows with an old `last_autovacuum` means autovacuum is falling behind on that table. Propose per-table autovacuum settings, or look for long-running transactions holding it back.
- Compare table and index sizes with the growth each SQL budget assumed. An index set larger than its table deserves a second look.

### Budget against reality

For each path with a SQL budget in its feature doc, compare the plan with what production does: the p95 from telemetry, and the query count and mean time from checks 1 and 2.

- Off by more than two times in either direction: update the budget, or fix the path when it is over.
- When estimates miss in the same direction across features, say so in the report. The planning guidance in `../../coding` needs the correction, proposed as a reviewed change.

## Other Recurring Checks

The pass also confirms the other skills' recurring work has not slipped. It reports; the owning skill does the work.

| Check | Look at | Owner |
| --- | --- | --- |
| Setup drift | `project-setup` in check mode | `project-setup` |
| Review eval | When it is not already weekly in CI: the scorecard from PR feedback, and proposals still open | `review-eval` |
| Daily test subset | Re-score every journey and move `@daily` tags in a PR when the subset changes | `regression-testing` |
| Expiring decisions | Accepted dependency advisories, quarantined flaky tests, and accepted accessibility violations expiring in the next 30 days | `dependency-triage`, `regression-testing`, `coding`'s accessibility reference |
| Provisional thresholds | Alarm and load-test thresholds still marked provisional or unset past their date | `monitoring`, `load-testing` |
| Outdated packages | `npm outdated` (or the ecosystem's equivalent): majors behind, and anything Dependabot skipped | `dependency-triage` |
| Alarms | Alarms that never fire or fire constantly; paging routes that still reach a person | `monitoring`'s alerting reference |
| Secrets | Rotation due | `coding`'s secrets reference |
| PR screenshots | Folders on the `pr-screenshots` branch for PRs closed more than 90 days ago: remove them in one commit on that branch, which is never merged | `project-setup`'s PR screenshots job |
| Restores | A restore drill within the last quarter | `infra-review` |
| Project audit | A full audit within the last quarter, and accepted audit findings expiring in the next 30 days | `project-audit` |
| Cost | Spend against budget, paid-API credits left | `project-setup` (cost tracking) |
| Docs | Feature docs for removed features | `coding` |
| Search indexing | Search Console and Bing Webmaster Tools: pages excluded from the index, crawl errors, sitemap read errors, a sudden drop in indexed pages | `coding` |

## The Maintenance Log

Keep `docs/maintenance.md`, one dated section per pass: the mode (guided or automated), the database checked, the checks run, the findings with their evidence, the decisions, and the pull request that carries the fixes. Record what was kept on purpose and why, for example "kept `idx_payouts_month`: used by the monthly payout job", so the next pass does not propose it again.

## Anti-Patterns

- Dropping an index on statistics younger than 30 days, without searching the code, or from the primary alone when the profile lists replicas that serve reads.
- Leaving a fix the evidence proves as a proposal, or holding findings back because the database the access reaches is not production.
- Adding an index because a query is slow, without the plan that shows what it fixes.
- Running `EXPLAIN ANALYZE`, a schema change, or any write on production during a pass.
- Asking for a connection string, a password, or table rows in the chat.
- Handing a user every query at once in guided mode and analyzing nothing until the end.
- Asking the user to run a check that the access you already have could run.
- A finding without the query output that shows it.

## Output

```markdown
### Maintenance pass, YYYY-MM-DD
Mode: guided or automated (access used: service, variable, or provider CLI). Database checked: ... Statistics since: ... Pull request: ...

### Findings
| # | Check | Finding | Evidence | Change (made in the pull request, or proposed with what would settle it) | Owner |

### Kept on purpose
| Item | Reason |

### Not checked
[What could not run, and why]
```
