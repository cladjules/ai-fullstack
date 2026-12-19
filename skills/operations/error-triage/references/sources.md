# Error Sources

How to read each source for one window, production only. Use the connection the agent has: the service's MCP server first, its signed-in CLI second. Tool and flag names change between versions; when one is missing, check the tool's own list or `--help` before guessing. Every read here is read-only.

## Vercel

Project and team ids: `.vercel/project.json` (`projectId`, `orgId`), or the stack profile.

**Vercel MCP server** (the official one):

| Step | Tool | Arguments |
| --- | --- | --- |
| Error clusters | `get_runtime_errors` | `projectId`, `teamId`, `since` (`"1h"` for an hourly pass, `"24h"` on demand; at most 7 days). Returns clusters with the error name, count, routes, a sample message, and first and last seen. |
| Detail of one cluster | `get_runtime_logs` | `environment: "production"`, `level: ["error", "fatal"]`, `since`, `query` (a distinctive word from the cluster), `limit` (up to 100) |
| Spread | `get_runtime_logs` | the same, with `group_by: "requestPath"` (or `"deploymentId"`) for counts instead of lines |
| Deploys in the window | `list_deployments` | `projectId`, `target: "production"`, `since` (a timestamp in milliseconds) |

- Runtime-log retention depends on the plan (Hobby keeps one hour), so an hourly pass fits every plan; a longer window may come back short. Say so when it does.
- A caught failure that the code returns as a result is only in the logs if the code logs it (`monitoring`'s telemetry reference): no log, no error. When a monitoring plan names a failure state that the logs never show, count it in the database instead.

**CLI fallback:** `vercel logs` with the installed version's filters (`vercel logs --help`), signed in with `vercel login`.

## AWS

Read-only access, with the account `project-setup` connected (`aws sso login`): the managed policy `CloudWatchReadOnlyAccess` covers the queries and the alarm reads. AWS Labs' CloudWatch MCP server offers the same reads through MCP.

**Logs Insights**, over the app's log groups (the stack profile, or the IaC that creates them):

```bash
id="$(aws logs start-query --log-group-names <group> [<group> ...] \
  --start-time <epoch seconds> --end-time <epoch seconds> \
  --query-string '<query>' --query queryId --output text)"
aws logs get-query-results --query-id "$id"   # repeat until status is Complete
```

For structured JSON logs (`monitoring`'s telemetry reference), with the field names the logger emits:

```
fields @timestamp, @message
| filter level = "error" or level = "fatal"
| stats count(*) as n, min(@timestamp) as first, max(@timestamp) as last by tag, errorName
| sort n desc
| limit 50
```

For unstructured Lambda logs: `filter @message like /ERROR|Task timed out|Runtime\.ExitError/`, grouped by the first words of the message. Fetch a few sample lines for one group with the same filter and `| limit 5`, and keep them out of every report.

**Alarms:**

- Firing now: `aws cloudwatch describe-alarms --state-value ALARM`
- Changed in the window: `aws cloudwatch describe-alarm-history --history-item-type StateUpdate --start-date <ISO> --end-date <ISO>`

**Deploys:** the deploy workflow's runs (`gh run list --workflow <deploy workflow> --branch <base>`), or the pipeline the stack profile names.

## Sentry

**Sentry MCP server** (the official one, signed in through the browser). Search the project's issues with Sentry's query syntax:

- new: `is:unresolved firstSeen:-1h`
- regressed: `is:unresolved is:regressed lastSeen:-1h`
- escalating: `is:unresolved is:escalating`

Use the issue's title, culprit, count, user count, first and last seen, and release. Read an event's stack trace for the deepest frame in the project's code; leave its request data, user, and breadcrumbs out of every report.

## Database

The failure states each monitoring plan lists, counted with the read-only access `maintenance` uses (a `~/.pg_service.conf` entry or the variable its check found), inside a read-only transaction:

```bash
psql "service=<name>" -X -v ON_ERROR_STOP=1 \
  -c 'BEGIN READ ONLY' \
  -c "SELECT status, count(*) FROM payouts WHERE status = 'processing' AND updated_at < now() - interval '1 hour' GROUP BY status" \
  -c 'ROLLBACK'
```

Counts only, never rows. Never print the connection.

## Signatures

One cause, one signature, the same in every source and every pass:

```
<error type> | <message with ids, numbers, emails, addresses, and hashes replaced> | <route or feature tag>
```

For example `TypeError | Cannot read properties of undefined (reading 'price') | /api/checkout`, or `PayoutError | provider returned <n> for payout <id> | [payouts]`. Keep the replaced message, not the original: it is what goes into pull requests and cards.
