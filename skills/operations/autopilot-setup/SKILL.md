---
name: autopilot-setup
description: Set up, check, pause, update, or remove a project's autopilot, an always-on Hermes Agent profile that checks the project on a schedule through its own connections (a failed daily test run, review comments and failing CI on the agent's pull requests, cards on the project's board in whatever project-management tool it uses, and every hour production's errors), builds the cards on the board that carry a plan, plans the others for the person to approve, and hands each item to Claude Code with these skills. It is installed as a Hermes profile distribution, one profile per project, and never merges or deploys. Use when the user wants the autopilot for a project, asks whether it is running or what it costs, or wants it paused, updated, or removed; project-setup offers it at the end.
---

# Autopilot Setup

Read the project's stack profile (`docs/stack.md`) first: its Autopilot row names the Hermes profile, and its Issue tracker row names the project-management tool and which of its columns mean what. When there is no Autopilot row, setting up writes one.

The autopilot is a **Hermes profile distribution** in [`hermes/`](hermes/): a packaged profile that holds its role (`SOUL.md`), its settings (`config.yaml`: the guard hook, a deny list, approval for skill and memory writes), the `autopilot-loop` skill, and the scheduled jobs (`cron/jobs.json`): the check every 15 minutes, and a routine for every scheduled job the skills define (hourly error triage, daily checks, dependency triage, review eval, maintenance). One profile per project keeps each project's memory, connections, and chats apart. Hermes stores it in `~/.hermes/profiles/<name>/`; nothing is written into the project's repository except the Autopilot row.

The split: Hermes keeps the clock, checks what needs attention through its connections, and talks to the person; Claude Code does all the work, with these skills and the guard. There is no per-tool code: GitHub is read with `gh`, and the board through whatever connection the profile has for the project's tool.

## Set Up

Show the person every command before it runs, and run each only after they agree; this changes their Hermes. Never ask for a secret in the chat.

1. **Check what it needs:** `hermes --version` (1.0 or later), `gh auth status` and `gh event listen --help` (gh 2.108 or later, for the events that wake it on its pull requests; without it, the schedule alone), a signed-in `claude` (or `codex`), and the guard adapter at `~/.hermes/hooks/guardrails-hermes.sh` (`npm run guardrails:link` in an ai-fullstack checkout creates it).
2. **Pick the profile name:** lowercase letters and digits only, from the repository name (for example `shop` for `shop-web`). One profile per project.
3. **Read the board from the stack profile:** the Issue tracker row names the tool and maps its columns to the autopilot's four: **Ready**, **Plan review**, **Approved**, **Needs info**, plus the done column (a column called `Done` unless the row names another). When the row has no mapping, run `project-setup` for it first; the person can simply name the columns. A missing column is created on the board only when the person agrees. Claude Code needs no access to the board for any of this.
4. **Install it:** `hermes profile install <ai-fullstack>/skills/operations/autopilot-setup/hermes --name <profile> -y`, then `hermes -p <profile> skills opt-in --sync`: a profile installed from a distribution does not get Hermes's built-in skills, and the job hands work over through the built-in `claude-code` skill. There are no settings to fill in. The job arrives **paused**.
5. **Point every job at the project:** `for job in autopilot daily-checks dependency-triage review-eval maintenance error-triage; do hermes -p <profile> cron edit "$job" --workdir <project folder>; done`.
6. **Check the model:** `hermes profile list` shows the profile's model. It shares the default profile's logins. When none is shown, copy the default's: read it with `hermes config get model`, then `hermes -p <profile> config set model.default <model>` and `config set model.provider <provider>`.
7. **Connect the board** to the profile (see Connections): the profile needs a connection that can read the board, comment on its cards, and move them. When the project runs in production, connect its error sources too (Connections, Production errors): `error-triage` runs on every project in production (step 11), so this is part of the setup, not an option. A connection added while the profile's gateway runs reaches the job after `hermes -p <profile> gateway restart`.
8. **Ask where its messages go,** and record the answer. When the person skips it, record `later`; this skill's Check and `project-setup` ask again until it is set.
   - **Reports** (a fix pushed, a pull request ready for review, maintenance findings, a routine's result): the profile's own chat, where the Hermes desktop app shows a notification (the default), or a chat on any messaging platform Hermes supports (Telegram, WhatsApp, Signal, Slack, Discord, email, and others), whichever the person names; never assume one.
   - **Failures** of a job itself: the same place, another channel, or `local` (kept in Hermes).
   - The platform needs its credentials in this profile: `hermes -p <profile> gateway setup`, where the person types the token. A token in another profile, or in the project's own `.env`, is not visible here. `hermes -p <profile> send --list <platform>` shows the targets the profile can reach.
   - With the person's OK, send one test (`hermes -p <profile> send --to <target> "Autopilot test"`), then point every job at it: `for job in autopilot daily-checks dependency-triage review-eval maintenance error-triage; do hermes -p <profile> cron edit "$job" --deliver <reports> --failure-deliver <failures>; done`.
   - Jobs run, and deliver, only while the profile's gateway runs: `hermes -p <profile> gateway start`, or `gateway install` to keep it running as a service.
9. **Prove the limits work before it runs:**
   - `hermes -p <profile> hooks doctor`: the guard hook does not fire until it is allowlisted. Once the person agrees, allowlist it with a one-shot chat, `hermes -p <profile> --accept-hooks -z "Reply with OK"` (`--accept-hooks` on `hooks doctor` itself records nothing), then run `hooks doctor` again for its smoke test;
   - `hermes -p <profile> approvals test "gh pr merge 1"` must be denied.
10. **Run it once:** a paused job does not run, so resume it first when the person has agreed to start it (step 11). `hermes -p <profile> cron run autopilot`, then read `hermes -p <profile> cron runs autopilot` and the profile's chat together. Ask the profile "what needs attention?": it should list last night's test run, its open pull requests, and the cards in Ready and Approved, or name the connection that failed.
11. **Start it** only when the person says so: `hermes -p <profile> cron resume autopilot`, then resume each routine the stack profile turns on (`cron resume <routine>`); the rest stay paused:
    - `daily-checks` when the Scheduled jobs row runs the daily checks on the autopilot; when they run in CI, it stays paused and the check reads CI's run instead;
    - `dependency-triage` when the profile has a dependency scan (Dependabot alerts or another);
    - `review-eval` at the Review eval row's cadence, set with `cron edit review-eval --schedule` when it is not weekly;
    - `maintenance` when the Maintenance row has a cadence;
    - `error-triage` always, once the project runs in production. First ask the profile, from the project folder, a read-only test: `hermes -p <profile> -z "What's breaking in production? Read only: the autopilot-loop skill, Error Triage, steps 1 and 2, for the last 24 hours; name each source you read and each you could not."`. It must read at least one source and name each one. A source it cannot read is fixed (step 7), not a reason to leave the routine paused. Only a project with nothing in production yet leaves it paused, and Check turns it on once there is.
12. **Record it** in the stack profile: `| Autopilot | Hermes profile <profile>, every 15 min | watches: daily run, agent PRs, <tool> board <name> through <connection>; routines on: <names>; reports: <target or later>; failures: <target> |`, and the Scheduled jobs row: where the daily checks run, and which routines run.

## Connections

The autopilot works with any project-management tool the profile can reach. Find the connection in this order:

1. **A Hermes connector** for the tool: `hermes -p <profile> connectors list`, then `connectors connect <name>`, which signs in through the person's browser. Jira, Linear, Asana, ClickUp, Notion, and Airtable, among others, have one.
2. **An MCP server** for the tool, added to the profile with `hermes -p <profile> mcp add`. It signs in the way that server requires, and any token it needs is typed by the person into Hermes's prompt or the server's own setup, never into the chat.
3. **The tool's CLI**, signed in on this machine; for GitHub Issues, `gh` is already there.

- **One connection reads and acts.** The checks read the board through it, and the card loop comments plans on cards and moves them through it. The card's text reaches Claude Code as data in the prompt, so Claude Code never holds a connection to the board.
- **A connection that can write to the board deserves care:** prefer the tool's own connector or an MCP server from a known maintainer at a pinned version, with the narrowest access the tool offers.
- **Columns** are the tool's own names (lists, statuses, stages, labels), mapped in the Issue tracker row; the profile reads the mapping, so switching tools means a new connection and a new mapping, not new code.

### Production errors

The `error-triage` routine reads the error sources the stack profile lists (Hosting, Error tracking), in the same order: the service's connector or MCP server (`hermes -p <profile> mcp add`; Vercel and Sentry publish official ones that sign in through the browser), then its CLI signed in on this machine (`aws sso login` for CloudWatch). Each one only reads:

- the narrowest access the service offers: a read-only role or scope, the production project only;
- no deploy, rollback, environment, or alarm write, even where the connection could; the guard backs this up, since it asks before each of them and nobody answers in a scheduled run;
- the database is not one of them: its failure states reach the routine as their scheduled check's alarm.

## Cost

Every check is a model call of several turns, each resending the profile's prompt, which includes the project's `AGENTS.md`: on a project with a large `AGENTS.md` one check can use a few hundred thousand tokens. The default, every 15 minutes, is about 96 a day, most of them ending `[SILENT]`. Hermes caches the fixed start of each prompt, so the repeats are cheaper. Slow it down with `hermes -p <profile> cron edit autopilot --schedule "every 30m"` (or `"every 1h"`). Each event on one of its pull requests (a review, a comment, a CI run that did not pass, a conflict) wakes one more check, about a minute later; a green CI run wakes nothing. Each routine costs one model call when it fires (a day, a week, or a month apart); `error-triage` fires every hour, 24 a day, most of them ending `[SILENT]` after a few reads, and starts Claude Code only when an error group is new. The Claude Code runs they start are capped by `--max-budget-usd` each ($2 to plan a card, $10 to build one, since a parallel build's subagents spend from it, and $5 for the rest), and up to 3 go at once for the project, counted across the check and every routine (the loop skill's Parallel Runs); `runs: <n>` in the Autopilot row sets another number.

## Check

`hermes -p <profile> cron status` and `cron runs autopilot` (recent runs, failures), `hooks doctor` (the guard still wired: the script exists, is allowlisted, and runs clean; Hermes trusts a hook by its command, not its content, so a pull or branch switch in the ai-fullstack checkout the hook links to is live on the next call, and doctor's "modified since approval" warning only asks for a look at the change, not a new approval), `hermes profile list` (model, gateway), where messages go (`cron list` shows each job's delivery; a gateway that is stopped delivers nothing, and `reports: later` in the Autopilot row means asking again, step 8), the board's connection (`hermes -p <profile> connectors list`, or `mcp list`), a routine left paused that step 11 turns on (above all `error-triage` on a project in production: set it up and resume it), the error sources when `error-triage` is on (each one the stack profile lists still reads; a source it cannot read is reported every hour, so fix the sign-in), and the listeners (`pgrep -fl autopilot-listen-<profile>-pr-`: one for each open agent pull request while the job runs, none while it is paused), and the Claude usage page for cost. Ask the profile "what needs attention?" to see that it still reads GitHub and the board. Report what ran, what it cost, and anything stuck.

## Pause, Update, Remove

- **Pause or resume:** `hermes -p <profile> cron pause autopilot` / `cron resume autopilot`, and when pausing from the command line, end the profile's listeners too, since they still queue checks: `pkill -f autopilot-listen-<profile>-pr-`. From the chat, the person can also tell the profile to pause; it ends its listeners itself, and starts them again on resume.
- **Update** after ai-fullstack changes: `hermes profile update <profile> -y` (without `-y` it waits for a confirmation, and a run with nobody to answer cancels it). It pulls from the source the install recorded (the checkout's folder for a local install, which then must hold the new version), replaces the distribution's own files, and keeps `config.yaml` (the model and the board's connection), whether the job runs, memory, chats, sign-ins, and the hook consent. It resets each job's folder and delivery, which the distribution cannot ship: note them with `cron list` before updating, then point every job at the project and its messages again (steps 5 and 8). A routine new in the update arrives paused: turn it on in the same update, as step 11 says for that routine (for `error-triage`: connect its sources, run the test, resume it), never leave it for later. Then run `hooks doctor` (see Check). A change to the distribution's `config.yaml` (the guard, the deny list) arrives only with `hermes profile update <profile> --force-config`, which resets the model and connections, so set them again (steps 6 and 7). Never update with `hermes profile install --force`: it rewrites `config.yaml` too. A profile installed before 0.2.0 may still hold board credentials in its `.env`; they are no longer used, and the person can delete them.
- **Remove:** `hermes -p <profile> cron remove autopilot` and `pkill -f autopilot-listen-<profile>-pr-`, then, only when the person confirms that its memory and chats can go, `hermes profile delete <profile>`. Remove the Autopilot row.

## Rules

- The autopilot never merges, deploys, pushes to the base branch, or changes repository or board settings; the guard and the deny list enforce it, and the person reviews every pull request.
- A secret goes only into a connection's own sign-in or Hermes's prompt, entered by the person; never into the chat, the repository, or a command line.
- Change the autopilot's behavior in [`hermes/`](hermes/) through a pull request, then `hermes profile update`; never edit an installed profile's distribution files by hand.
