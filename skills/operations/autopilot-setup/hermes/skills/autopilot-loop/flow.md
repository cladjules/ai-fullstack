# Autopilot flow

What wakes the autopilot, what each job looks at, and what it does about it. The rules live in
[`SKILL.md`](SKILL.md) and [`../autopilot-pr-event/SKILL.md`](../autopilot-pr-event/SKILL.md); this is the
same thing as a picture, for reading before changing either.

## What wakes what

```mermaid
flowchart LR
  CRON["cron, every 15 min"] --> AP["autopilot job"]
  ASK["the person asks"] --> AP
  LIS["gh event listener, one per open PR"] -->|"queue N, cron run pr-event"| PE["pr-event job"]
  SAFE["cron, daily 03:00 safety net"] --> PE
  ROUT["cron, hourly to monthly"] --> R["daily-checks, dependency-triage,<br/>review-eval, maintenance, error-triage"]
  AP --> W["worker run<br/>nohup, background, own worktree"]
  PE --> W
  R --> W
  W -.->|"process exits"| AP
```

A green CI suite wakes nothing — the listener filters it out. A burst of events wakes one run, because
`cron run` only marks the job due for the scheduler's next tick. `pr-event` starts work but never harvests
it: the worker's result is picked up by the next `autopilot` check.

## One autopilot check

```mermaid
flowchart TD
  S{"docs/stack.md present?"}
  S -->|no| STOP["report once, how to repoint the jobs, stop"]
  S -->|yes| SL["slots.sh --state --lock"]

  SL --> L1["live / held: nothing"]
  SL --> L2["stuck: report once, never kill"]
  SL --> L3["finish: harvest, see below"]
  SL --> L4["locked: another job is deciding, start nothing"]
  SL --> L5["free N: N slots open"]

  L5 --> GH["read GitHub with gh"]
  GH --> B["read the board through its connector"]
  B --> D["compare with the notepad:<br/>act only on what changed"]
  D --> LAUNCH{"a free slot, and no run<br/>on that PR, card or branch?"}
  LAUNCH -->|no| WAIT["wait for a later check,<br/>record nothing as seen"]
  LAUNCH -->|"yes, 2nd attempt on the same key"| STUCK["do not rerun:<br/>report stuck, wait for the person"]
  LAUNCH -->|yes| RUN["launch the worker, record run:item"]
  RUN --> REP["report each item in two lines,<br/>or exactly [SILENT]"]
```

## What it finds, and what it hands to the worker

```mermaid
flowchart LR
  subgraph GitHub
    N1["nightly run newly failed"] --> A1["worker: regression-testing,<br/>regression, flake or environment"]
    N2["its PR, no review yet"] --> A2["start the reviewers,<br/>never the builder's model"]
    N3["its PR, your comment"] --> A3["worker: address the threads,<br/>reply, push"]
    N4["its PR, CI red on the latest commit"] --> A4["worker: read failed checks,<br/>fix, push"]
    N5["its PR, review posted, no reply"] --> A5["nothing: findings wait<br/>for the person"]
    N6["its PR, approved"] --> A6["nothing: the person merges"]
    N7["green, reviewed, matches a rule"] --> A7["shadow: label it<br/>on: add to the day's batch"]
    N8["a PR naming a card, not linked"] --> A8["comment the link on the card"]
  end
  subgraph Board
    C1["card in Ready with a plan"] --> B1["move to Approved, build it"]
    C2["card in Ready with no plan"] --> B2["plan it"]
    C3["card in Approved"] --> B3["build it"]
    C4["comment on Plan review<br/>or Needs info"] --> B4["plan it again<br/>with the whole thread"]
  end
```

## What a finished run becomes

```mermaid
flowchart TD
  F["slots.sh prints: finish item pid"] --> K{"what was the run?"}
  K -->|built a card| H1["record card:key:pr,<br/>comment the link on the card"]
  K -->|"built, but failed or asked"| H2["comment it,<br/>move the card to Needs info"]
  K -->|planned a card| H3["comment the plan,<br/>move to Plan review"]
  K -->|"planned, blocking questions"| H4["comment them,<br/>move to Needs info"]
  K -->|a review| H5["every reviewer finished?<br/>merge the findings, post one review"]
  K -->|a fix| H6["the worker already pushed<br/>and replied: just report"]
  K -->|"empty or unreadable output"| H7["failure: report with<br/>the tail of its .err file"]
  H1 --> DEL["delete run:item, the slot returns"]
  H2 --> DEL
  H3 --> DEL
  H4 --> DEL
  H5 --> DEL
  H6 --> DEL
  H7 --> DEL
```

## The slots.sh contract

It reads `ps` and the lock directory and nothing else: it starts, kills, harvests and reports nothing.
Every line is one thing for the job to do.

| Line | The job does |
| --- | --- |
| `live <item> <pid>` | nothing; it is still going and keeps its slot |
| `held <item> <pid> <mins>` | nothing; already reported stuck, and it keeps its slot |
| `stuck <item> <pid> <mins>` | report once with the item and start time; never kill it |
| `finish <item> <pid>` | harvest it, then delete its key |
| `free <n>` | how many slots are open this run |
| `start <kind> <item>` | launch it, in the order printed |
| `skip <kind> <item> running` | nothing; that PR, card or branch already has a run |
| `skip <kind> <item> no-slot` | nothing; it waits for a later check |
| `locked <dir>` | another job is deciding right now: start nothing |

Counting is never gated by the lock — `live`, `held`, `stuck`, `finish` and `free` print either way — so a
job that loses the race still harvests and still reports.

## Where it can go wrong

- **Everything rests on the `seen:` keys.** Every "nothing new" path is a comparison against them, so a key
  recorded when the work did not actually happen means the item is never picked up again. Record them after
  the work, never before.
- **Only `autopilot` harvests.** A run `pr-event` starts is reported at the next 15-minute check, not by
  the job that started it.
- **A stuck run keeps its slot.** Three stuck runs and nothing starts until the person intervenes.
- **A listener that cannot start** (a `gh` older than 2.108, the account's subscription limit, a host other
  than github.com) silently puts pull requests back on the 15-minute clock, which is why it is reported.
