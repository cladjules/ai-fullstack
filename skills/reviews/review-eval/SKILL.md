---
name: review-eval
description: Learn from what the agents' pull requests did, and turn the misses that keep coming back into permanent rules. Reads what shipped first — production errors, daily-run regressions, reverts, and fixes that did not hold, each traced to the pull request that introduced it — then reviewer comments on agent-written PRs, how authors answered review findings, and review rounds. Finds each miss's cause from the run's transcript, and when a kind of miss recurs, proposes a reviewed change to the skill or project rule that should have prevented it, replayed on the original task with the old text and the new and checked on clean PRs. Uses real data only, never an answer key, and never edits a skill on its own. Use weekly or monthly, after a shipped bug or a PR that draws many review comments, when the model changes, after a skill change to confirm it worked, or when the user asks how the agents are doing.
---

# Review Eval

Read the project's stack profile (`docs/stack.md`) first: it says which PRs are the agents' (a bot account or a label), which agents and models run, and where reports go. When it says none of that, run `project-setup` for those rows rather than guessing.

## Goal

The agents should improve the way a new engineer does: from what their changes did and from review comments. What reached users counts most: a production error, a regression, or a revert traced to an agent PR is a miss that both the agent and its review let through. A comment a reviewer leaves on an agent's PR is a miss caught before it shipped, and a finding an author rejects is noise the review should not have produced. A pass turns those into a scorecard, the misses that keep coming back with their evidence and cause, and proposed changes to the skills or the project's rules, each replayed before a person approves it.

For example, a reviewer writes "add a test for the empty cart" on three agent PRs in a month. The pass counts three missing-test misses, and the transcripts show the agent read `coding`'s testing section each time and tested only the happy path. It replays one of those tasks three times with today's `coding`: the test is missing every time. Then three times with one new line, "test the empty, single-item, and maximum cases of any list input": the test is there every time, and the line changes nothing on recent PRs that drew no such comment. It opens a PR with that line. Once that merges, the comment should stop coming back; if it does not, the change is revised or reverted.

## Signals

Use real data only: what broke after a merge, what reviewers wrote, and what changed after. Never score the agents against a hand-written list of known or planted bugs; no real project has one.

| Signal | Source | What it measures |
| --- | --- | --- |
| Shipped bugs | The `Introduced by: #N` line of fix PRs (see `pull-requests`, PR Body), which `error-triage` and daily-run regressions fill in; for a `fix:` commit without one, blame the lines where the bug lives | What reached users past both agents: see code-review's Review Accuracy, Escapes |
| Reverts and rollbacks | `Revert "…"` PRs and commits on the base branch; production deploys rolled back in the hosting's deploy history | Changes bad enough to undo |
| Fixes that did not hold | The `Fix that did not hold: #N` line `error-triage` writes when an error comes back after its fix | An agent fix that missed the cause |
| Reviewer comments on agent PRs | `gh api repos/{owner}/{repo}/pulls/{n}/comments`, `.../pulls/{n}/reviews`, `.../issues/{n}/comments` | What the agent writing the code missed before it shipped |
| Review findings and the replies | The reviewing agent's comments and the author's answers | The review's precision: see `../code-review/SKILL.md`, Review Accuracy, Noise |
| Effort | Review rounds before approval, PRs approved with no change requested, CI failures after the PR opened, time to approval, model cost per merged PR | How much human attention each merged PR costs |
| Outcome comments | The `Review outcome:` comment on a merged agent PR (see `pull-requests`, Review Outcome) | The PR's misses, questions, and rounds, without working them out again |
| Self-check sections | The `## Self-check` section of an agent PR's description (see `pull-requests`, Self-Check Against Recurring Misses) | Misses the agent caught before review |
| The PR's footer | The `Agent · Model · Skills · Session · Task · Build` line ending an agent PR (see `pull-requests`, Creating The PR) | Who wrote it with which skills version, the task to replay, the session whose transcript shows why, and whether it was built in parallel |

- **Which PRs are the agents'**: the bot account or label the profile names. `pull-requests` adds the `agent` label and the footer when an agent opens the PR.
- **Read from GitHub on every pass,** over the window (for example the last 4 weeks of merged PRs), plus the shipped bugs found in the window for PRs merged before it. Do not copy comments into the repository; keep only the decision log below.
- **Weigh what shipped by harm:** `error-triage`'s priority and users affected. One P1 outranks any number of review comments.
- **Outcome comments are a shortcut, not the record.** Use one when the PR has it and classify from the threads when it does not, then split its misses into confirmed misses and preferences as below. The agent wrote the comment about its own PR, so each pass re-classify a few PRs that have one from their threads. If they disagree, classify every PR from its threads for that pass and say so in the decision log.

## Classify Each Comment

What shipped and had to be fixed, reverted, or rolled back is always a confirmed miss for the PR that introduced it, charged to the agent that wrote it and to the review that passed it. Classify each review comment from what happened next, never from its tone:

- **Confirmed miss:** a later commit on the PR changed the commented lines or did what the comment asked, or the agent accepted it. The agent's reply naming the commit makes this unambiguous (see `pull-requests`, Address Review Comments). A reviewer who insists after the agent pushed back also makes it a confirmed miss.
- **Preference:** taste the project has no rule for, changed anyway. A preference that recurs is a rule the reviewer has not written down yet.
- **Question:** answered, nothing changed. Not a miss, but a recurring question means the PR description or the docs leave something out.
- **Settled disagreement:** the agent explained and the reviewer agreed. Not a miss.
- **Unanswered or unresolved:** left out of every count.

Tag each confirmed miss and preference with a kind (authorization, input validation, missing test, missing E2E spec or load scenario, query or N+1, caching, error handling, naming, scope creep, docs, accessibility, migration safety, and so on), and with the place that should have prevented it: a section of `coding` or one of its references, a `code-review` rule, the PR template, or the project's `AGENTS.md`.

## Find The Cause

A miss says what went wrong, not why. Before proposing a change for a recurring kind, read the transcript of the run that wrote each PR, up to where the miss happened. The footer's Session names it; Claude Code keeps it on the machine that ran it, in `~/.claude/projects/<folder>/<session>.jsonl`, where the folder is the project's path with each `/` turned into `-`.

| The transcript shows | Cause | Where the fix goes |
| --- | --- | --- |
| The fact was not in the task, the repository, or the docs | Missing information | The docs, the stack profile, or the card template; never a skill |
| The rule exists, but the agent never opened the file that holds it | Rule in the wrong place | Move it to where the agent reads first |
| The agent read the rule and did not apply it | Wording | Rewrite the rule |
| The agent applied the rule and the result was still wrong | Wrong rule | Change or drop it |
| No rule anywhere covers it | Missing rule | A test, type, or lint rule when one can enforce it, else a new rule |
| The run stopped before it got there (its budget, a blocked command) | Run limits | The runner's limits, not a skill |

- Missing information and run limits never change a skill; the other causes do, unless a tool can enforce the rule.
- With no transcript (another machine, or deleted), name the cause from the replay below and say so.

## From Misses To Changes

- **What counts as recurring:** at least 3 confirmed misses of one kind in the window, or 2 on a money, authorization, or personal-data path, or any shipped bug. One comment is a data point, not a rule.
- **Where the fix belongs:**
  - specific to this project (its money type, folder layout, API naming) -> the project's `AGENTS.md` or docs;
  - true for any project -> the skill, in the skills' own repository (Skill Changes below), written with no project names, paths, people, or customer details, since skills are shared and may be public;
  - a rule that already exists but was ignored -> make it more concrete or move it where the agent reads it first;
  - anything a linter, type, test, or CI check can enforce -> that tool, not more prose.
- **Replay before and after.** Rerun the task from a PR the misses came from (the footer's Task: the card and its approved plan, or the request) at the PR's original base, with the same model, changing only the rule:
  1. **Old text, 3 runs.** It must make the miss again in at least 2. When it does not, the miss was chance: change nothing, and note it in the decision log.
  2. **New text, 3 runs.** It must avoid the miss in all 3.
  3. **New text on 3 recent PRs that drew no such comment.** It must not change or flag what they did right (see code-review's Review Accuracy, Check a new rule both ways).

  For a shipped bug, the fix PR's regression test is the check: it fails on the old text's replays and passes on the new text's. For a review comment, check that the replayed change does what the comment asked. A rule that tools enforce needs no replay: the tool's own failing case is the proof.
- **One wording first.** Write a second, and at most a third, only when the first fails step 2 or 3; one run cannot tell a rule that works from a lucky run, so never pick between wordings from single runs.
- **Replays cost about as much as the original runs,** around nine per proposal, so replay only kinds that pass the recurring threshold.
- **Propose, do not apply:** open a PR with the change, its evidence, the cause, and the replay results: a project rule on the project, with links to the PRs and the comments paraphrased; a skill change on the skills repository, as Skill Changes below says. A person approves every change; never edit a skill or rule on your own.
- **Follow up:** after a change merges, its kind must drop in later windows, both in confirmed misses and in what the self-check caught: a change that works stops the agent making the mistake, so the self-check has nothing left to catch. If confirmed misses drop but the self-check keeps catching the kind, the self-check is doing the work, not the change. Either way, a change whose kind does not drop in both counts is revised or reverted.
- **One change at a time** per kind, so a drop can be credited to the change that caused it.

## Skill Changes

The skills live in their own repository, not in the project. A skill change goes there only when the project knows that repository and the agent can push to it:

- **The project knows it:** the stack profile's Skills repo row names the repository on GitHub (`owner/name`). With no row, or "none", open no skill change anywhere: list it in the pass's decision log under Suggested skill changes, with its cause and replay results, for whoever maintains the skills.
- **It exists and the agent can push to it:** `gh repo view <owner/name> --json viewerPermission` answers `WRITE`, `MAINTAIN`, or `ADMIN`. Otherwise, list it under Suggested skill changes the same way, and say why in the report.
- **Open it from a fresh clone:** clone the repository into a temporary folder, branch from its default branch, make the change, and open the PR there with the pull-requests skill, following that repository's own `AGENTS.md`. Never edit a checkout of the skills on the machine, or the installed plugin's copy.
- **Nothing of the project goes into it:** the skills repository may be public. Describe the evidence by what happened (the kind of miss, how often, the cause, the replay results), never by where: no project name, repository, PR or issue number, link, path, person, or customer detail. The links stay in the project's decision log, which names the skill PR.

A suggested skill change stays in the decision log until a later pass can open it, once the Skills repo row allows it.

## Scorecard

Report per window, for each agent and model, what shipped first:

- Shipped: production errors traced to agent PRs, by priority and users affected; daily-run regressions; reverts and rollbacks; fixes that did not hold. Each per merged PR.
- PRs approved with no change requested, as a share of merged PRs.
- Review rounds per merged PR.
- Confirmed misses per merged PR, with the top five kinds.
- Misses the self-check caught before review, by kind, counted apart from confirmed misses.
- Review precision (findings fixed against findings rejected) and escapes.
- Model cost per merged PR.
- Auto-merge rules (the autopilot's `would-merge:<rule>` labels): for each rule, the pull requests marked in the window, how many the person merged with no commit after the mark, changed before merging, or closed, and the bugs traced to them (`Introduced by:`). A rule is ready to turn on after at least 20 marked pull requests over two weeks, 95% or more merged unchanged, and no bug; one bug traced to a pull request a rule marked sends that rule back to shadow. Propose either as a change to the stack profile's Auto-merge row, like any project-rule change.
- Parallel against single-session builds (the footer's Build): cost per merged PR, review rounds, shipped bugs, and build time (card approved to pull request opened), so `coding`'s Parallel Build keeps proving it pays.
- The trend against the previous window.

An approval with no change requested is a pass, and a pass can hide a weak review: when a PR approved that way later ships a bug, say so beside the approval share.

When the model changes, run the agent on the same recent PRs with the old and the new model and compare, so a drop in quality shows before it reaches a reviewer (see code-review's Review Accuracy, Model changes).

## Trigger And Cadence

- **Weekly**, as the autopilot's `review-eval` routine (`autopilot-setup`), posting the scorecard to the job-reports channel the profile names. Without an autopilot, by hand, or monthly as part of `maintenance`.
- **After** a shipped bug, a PR that draws many review comments, a model change, or a merged skill change, to confirm it worked.
- An always-on agent that opens PRs runs it after every batch of merged PRs.
- **Between passes,** `pull-requests` checks each agent PR against the latest recurring misses before it opens. Rules still change only through a pass and a reviewed PR: one comment is not a rule, and replays cost too much to run per PR.

## Decision Log

Keep `docs/evals/review-eval.md`, one dated section per pass: the window, the scorecard, what shipped, and each proposal with its cause and outcome (merged, rejected with the reason, revised, or dropped because the replay did not reproduce the miss). A rejected proposal is not made again without new evidence.

The latest section's Recurring misses table is what the self-check reads before each agent PR, so list only the kinds still recurring, most frequent first.

## Privacy

Link to comments and paraphrase them; never copy reviewer names, personal data, secrets, or customer data into a skill, a rule, or the decision log. Transcripts can hold secrets and personal data from tool output: read them where they are, never copy them, and keep only the cause. Only the distilled rule leaves the project.

## Anti-Patterns

- Scoring against an answer key or planted bugs.
- Ranking review comments above what shipped.
- Turning one comment into a rule.
- Changing a skill when the transcript shows the agent never had the fact or never opened the rule.
- Judging a rule from one run, or proposing it without replaying the old text first.
- Adding prose for something a linter, type, or test can enforce.
- Counting a comment as a miss because of its tone rather than what happened next.
- Changing a skill without a reviewed PR, or changing several things at once so no change can be credited.
- Copying project names, paths, people, or transcript contents into a shared skill.

## Output

```markdown
### Review eval, YYYY-MM-DD
Window: ... PRs: ... Agents and models: ...

### Shipped
| PR (agent, model) | What happened (error, regression, revert, fix that did not hold) | Priority / users | Fix PR | Cause |

### Scorecard
| Metric | This window | Previous window |

### Recurring misses
| Kind | Count | Caught by the self-check | Cause | Evidence (PRs) | Where the fix belongs |

### Proposals
| Change | Where (project rule, skill) | Cause | Old text: misses in 3 | New text: misses in 3 | Clean PRs changed | Wordings tried | PR |

### Suggested skill changes
| Skill and section | Change | Cause | Replay results | Why not opened (no Skills repo row, no push access) |

### Follow-ups
| Earlier change | Misses before -> after | Self-check catches before -> after | Verdict |
```
