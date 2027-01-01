# Secrets Management

Loaded by `coding` whenever a change touches an API key, token, password, private key, connection string, or environment variable, by `code-review` for the secrets checks, and by `monitoring` when a secret may have been exposed. Where secrets are stored and how they are scanned is set up by `project-setup`.

Read the project's stack profile (`docs/stack.md`) first. It names where this project keeps its secrets. When it names none, run `project-setup` for the secrets store rather than guessing.

## Rules

1. **Never write a secret value into the repository.** That includes source, tests, fixtures, comments, docs, commit messages, and `.env.example`. `.env.example` lists the key names with empty or placeholder values and a one-line purpose.
2. **Never ask for a secret value in the chat, and never echo one.** When a task needs a new secret, tell the user the key name and the place to put it (the store in the profile), and let them enter the value there.
3. **Keep server-only secrets on the server.** Only a value that is meant to be public may carry a public prefix. Never import a server secret into client code or return it from an endpoint, a debug route, or an error message.
4. **Keep secrets out of logs, telemetry, URLs, and error responses.** Never use a secret, token, wallet key, or personal identifier as a metric or span attribute.
5. **Give each credential the least access it needs.** Prefer one key per service, a read-only key where writes are not needed, and a finite allowance over an unlimited one.
6. **Name the secret in the PR.** When a change adds a secret, say in the PR description which key it is and where it must be set before deploy.

## Agents And Credentials

For any agent: the one in the editor, one running in CI, or an always-on one.

- **The agent uses a secret, it never sees one.** The guardrails deny reading env files and the files in `~/.ssh`, `~/.aws`, `~/.gnupg`, and `~/.config/gh`. A program uses the value without printing it: a script that loads the file itself (`maintenance`'s `runDbChecks.sh`), `docker run --env-file`, or a provider CLI with its own sign-in. A value that reaches the agent's context is exposed (see below).
- **The agent gets its own weak credentials,** never the app's or a person's. Best first:
  1. A provider CLI the user signed in (`supabase inspect db ../../operations.`): no secret exists for the agent to hold.
  2. Short-lived tokens that expire within the hour: database IAM auth (`aws rds generate-db-auth-token`), a GitHub App installation token.
  3. A dedicated least-access login, such as a stats-only database role with a statement timeout and a connection limit (see `../../operations/maintenance`). Keep it outside the project (`~/.pg_service.conf` and `~/.pgpass`), or in `.env.agent.local`, a git-ignored file that holds only the agent's logins.

  Pick so that a leak is harmless: no rows, no writes, no admin.
- **Production data stays out of the agent's reach.** Work that needs table data, such as `EXPLAIN ANALYZE` or reproducing a bug, runs on a staging copy or a database branch with masked personal data at production volume.
- **Break the lethal trifecta.** An agent with private data, untrusted content (issues, PR comments, web pages, tool output), and a way to send data out (network, PR comments, chat posts) can be tricked into leaking. Every agent run must lack at least one. An agent that reads tickets or the web usually loses private data (no production secrets in its environment, CI secrets not exposed to its job) and open network access (only the hosts it needs: the git host, the package registry, the model API).
- **Approvals show the exact action.** When an agent asks a person to approve a deploy, a merge, a payment, or a message, show the command and its arguments, not a summary the agent wrote.

## If A Secret May Have Been Exposed

A secret that reached a commit, a log, a client bundle, or this chat is compromised, even after it is removed. Rewriting git history does not undo that.

1. Tell the user at once, and ask them to rotate and revoke it first. Cleaning up the source comes second.
2. Suggest they check the provider's access logs for use during the exposure window.
3. Remove the value from where it leaked.
4. Record it as a follow-up (see `../../operations/monitoring`, When Something Breaks).

## Not In This Skill

- **Where secrets live, secret scanning, and push protection:** set up and recorded by `project-setup`.
- **Rotation schedules:** not set up by default. Rotate when a secret is exposed, when someone with access leaves, or when the provider asks.
