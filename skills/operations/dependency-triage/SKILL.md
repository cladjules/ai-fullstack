---
name: dependency-triage
description: Act on dependency security findings and keep packages current. Reads Dependabot alerts (or scans the lockfiles with OSV-Scanner when Dependabot is off), judges each finding by reachability and exploitability, and opens one PR with fixes, major-upgrade notes, removals, or dated acceptances. A manual run also opens a second PR with the patch and minor updates Dependabot has not covered. Runs daily from CI when there are new findings or expired acceptances (an agent started by the daily job), or when the user asks. Never merges on its own: a manual run offers to merge the PRs that pass its safe-to-merge check, its own and Dependabot's, and merges only the ones the user confirms. A Dependabot PR whose CI fails is triaged rather than pushed to, since its branch is force-pushed on every rebase: an inherited failure is reported, and one the bump caused is superseded by an agent PR that does the bump and the code change together. Use when triaging dependency alerts, planning dependency upgrades, or keeping a lockfile healthy.
---

# Dependency Triage

Read the project's stack profile (`docs/stack.md`) before choosing tools. When it is missing or does not cover this area, run `project-setup` for that area rather than guessing.

## Goal

Keep dependencies patched against real risk without reflexively bumping everything or ignoring the queue. A finding is a hypothesis about this application until its reachability is checked. This skill decides and prepares the change; a person decides what merges.

## What Starts It

- **Daily, from the autopilot:** its `dependency-triage` routine (`autopilot-setup`) checks the findings source (below) and compares it with the accepted-risk file. When there are new findings or expired acceptances, it runs this skill; when there are none, it says nothing. The daily run is security only. No agent runs in CI, so without an autopilot this skill runs by hand.
- **Manually:** when the user asks, for example "triage the dependency alerts" or `/dependency-triage`. A manual run does the security work, then the routine updates.

## Where Findings Come From

Use the first source that works, in this order, and name the one used in the report:

1. **Dependabot alerts:** the repository is on GitHub, alerts are on (`gh api repos/{owner}/{repo}/vulnerability-alerts` answers 204), and the token can read them (`gh api "repos/{owner}/{repo}/dependabot/alerts?state=open"`). No scan is needed.
2. **OSV-Scanner on the lockfiles:** when Dependabot alerts are not available. One run covers every ecosystem in the repository and uses the OSV database, which includes GitHub's advisories. In CI, use its official GitHub Action. On the user's machine, ask before installing it.
3. **The package manager's own audit** (`npm audit`, `pnpm audit`, `pip-audit`): only when OSV-Scanner cannot run. It covers one ecosystem, so say which packages it did not cover.

"No findings" and "no source" are different results. When Dependabot alerts are off, the API call fails, or no scanner could run, report that the dependency scan is not running, as a failure, never as all clear. On a manual run, offer to turn on Dependabot alerts and security updates (`gh api -X PUT repos/{owner}/{repo}/vulnerability-alerts` and `gh api -X PUT repos/{owner}/{repo}/automated-security-fixes`, which need admin rights), and change nothing until the user agrees.

## Triage Each Finding

1. **Skip what is settled:** findings in the accepted-risk file whose expiry has not passed.
2. **Dependabot already has a fix PR open:** link it in the report and move on. Do not open a second one.
3. **Judge the risk in this application, not by the score:**
   - **Reachability:** is the vulnerable function on a path the app actually calls, with input an attacker can influence? An unreachable sink is low priority whatever its severity.
   - **Surface:** a direct or transitive dependency, production or dev-only, runtime or build-time.
   - **Exploit maturity:** a known exploit or active exploitation, or only a theoretical advisory.
   - A high-CVSS finding in a dev-only, unreachable path can rank below a medium one on a live request path.
4. **Find the fixed version:**
   - The alert or advisory names the first fixed version.
   - `npm view <package> versions` (or the ecosystem's equivalent) shows what is actually published.
   - When the package arrives through another package whose allowed range excludes the fix, check whether a newer version of that parent accepts it. If none does, pin the safe version with an override (`overrides` in npm, `pnpm.overrides`, `resolutions` in Yarn).
   - The fix is always newer than what is installed. Never downgrade a package, directly or through an override, to fix a finding or resolve a conflict. When only an older version would work, stop and ask the user.
5. **Choose one action:**
   - **Fix:** upgrade the package, or override the transitive one to a newer version.
   - **Major upgrade:** the upgrade plus migration notes from the changelog's breaking changes, with the full suite run. Never auto-merged.
   - **Remove:** a dependency that is unused or barely used, rather than carrying its risk.
   - **Accept with an expiry:** when no fix exists, or the vulnerable code is unreachable. Record the finding id, package, reason, compensating control (for example "the path is unreachable" or "the input is validated"), and expiry in the accepted-risk file: up to 90 days for an unreachable finding.
6. **Expired acceptances** are triaged again. Renew one only if it is still unreachable and still unfixed; otherwise fix it.

Within the PR, order the work: reachable, production, and exploitable first; production but unproven second; dev-only and unreachable batched.

## The Security PR

- One branch and one PR for all the security changes of a run, with the lockfile updated and the tests run.
- The PR description carries the triage table (see Output).
- **A `fix:` PR that changes only manifests and lockfiles carries `Tests: not needed - <reason>`.** The fail-first gate asks a `fix:` PR for a test that fails against the base and passes with the change; a version bump has no code to write one against, so without that line the gate fails a PR that cannot satisfy it, and the advisory stays unpatched while every other PR goes red behind it. The reason names what changed: `Tests: not needed - a lockfile patch for GHSA-xxxx, no code change to assert against`. A bump that also changes code does not use the line: that code gets its regression test as usual.
- One line goes to the job-reports channel the stack profile names, for example "2 findings: 1 fixed in PR #41, 1 accepted until 1 March. Safe to merge: #41, Dependabot #43". When that channel is `later` or `none`, the line goes only in the PR description.
- A daily run cannot ask. When it is unsure, for example whether an endpoint is public, it takes the safer path: the fix when one exists, otherwise a 14-day acceptance marked "needs your call" in the PR.

## Routine Updates (Manual Runs Only)

After the security PR:

1. List what is behind (`npm outdated`, or the ecosystem's equivalent).
2. Skip packages Dependabot already has an open PR for.
3. Apply the patch and minor updates together on a second branch and run the tests. A package that breaks the tests is left out and named in the PR. A peer conflict is resolved by moving the other package forward too, never by holding one back or moving one to an older version.
4. List the majors in the PR description with the breaking changes each would bring. Do not apply them.
5. Open the second PR. Keep it separate from the security PR, so the security fix can merge fast.

The daily run stays security only. Routine updates arrive through Dependabot (or Renovate) on their schedule, and the monthly `maintenance` pass lists the majors behind and anything Dependabot skipped.

## Superseding A Dependabot Pull Request

A Dependabot pull request whose CI fails is triaged, never pushed to: Dependabot force-pushes that branch on every rebase, so a commit of yours is lost without a trace. The autopilot hands you the ones it finds (`autopilot-loop`, What To Do); a manual run finds them with `gh pr list --author app/dependabot --json number,statusCheckRollup`.

1. **Decide whose failure it is.** Run the same check against the base branch, or look at whether it fails on unrelated open pull requests too. A check that is already red on the base is **inherited**: report the cause and the pull request that fixes it, and leave Dependabot's alone. Fixing it here would hide a problem that belongs to the base branch.
2. **A failure the bump caused** (green on the base, red only here) is a real incompatibility: the new version needs a code change. That is work for a pull request of your own, because Dependabot cannot write it.
3. **Supersede it.** On your own branch, apply the same version change and the code it needs, with a test that covers the behaviour that broke. Open it with the `agent` label, name the advisory or version in the body, and link Dependabot's pull request (`Supersedes #N`). Never close Dependabot's yourself: say in your body that it can be closed once yours merges, and let the person do it.
4. **A bump that cannot be made to work** (the new version drops something the project needs, or the fix is a major rewrite) is not superseded. Record it in the accepted-risk file with its reason and date, as for any finding, and say in the report what the project would have to change.

A bump whose only failure is a flake is retried once (`gh run rerun --failed`) before any of this.

## Offer To Merge (Manual Runs Only)

After opening its PRs, look at every open dependency PR, its own and Dependabot's, and wait for their checks to finish. Then show them in two groups and ask which to merge.

**Safe to merge** when all of these hold:

- Only patch or minor version changes, or an override to a fixed version. No major.
- Only the manifest and the lockfile changed: no source code, configuration, or workflow file.
- No package moved to an older version. Compare the lockfile with the base branch, package by package. A newer copy that left together with its only dependent is a removal, not a downgrade.
- Every required check passed, the dependency gate included, and the PR is up to date with its base branch with no conflicts.
- The changelog of each version crossed lists no breaking change or deprecation that the code uses.

**Needs your review:** majors, removals, acceptances (each one is a risk decision), anything that touched code, and anything with a failing or pending check.

Merge only the PRs the user confirms, one at a time, with the project's merge method (for example `gh pr merge <number> --squash`), and stop at the first failure. If the base branch requires an approving review, the user approves in GitHub first: an account cannot approve a PR it opened, and on a manual run the agent opens PRs with the user's account.

A daily run never merges. It lists the safe PRs in its chat line instead, so merging them takes one look.

## The Accepted-Risk File

One file in the repository, named in the stack profile: for example `docs/security/accepted-risks.json`, or `osv-scanner.toml` with `[[IgnoredVulns]]` entries carrying `reason` and `ignoreUntil` when OSV-Scanner is the source. Dependabot can dismiss an alert with a reason but not with a date, so the file is what makes an acceptance expire. The daily job and the PR gate both read it, and an expired entry fails both until it is triaged again.

## Tools

These are defaults. Match what the repository and its host already provide; do not run every option.

| Job | Default | Use something else when |
| --- | --- | --- |
| Detection, security-update PRs, grouped patch and minor PRs | Dependabot (alerts, security updates, version updates) | The project is not on GitHub: Renovate for the PRs, OSV-Scanner for detection |
| PR gate on newly added dependencies | `dependency-review-action` | The repository is private without GitHub Code Security: OSV-Scanner on the PR's lockfile |
| Fallback detection | OSV-Scanner | It cannot run: the package manager's own audit |
| Containers and infrastructure code | None | The project ships them: Trivy |

Do not add a second daily scanner while Dependabot alerts are on.

## Setup As Code

- `.github/dependabot.yml`: ecosystems, grouped minor and patch updates, schedule, target branch, open-PR limit, and an optional waiting period after a release. Decide explicitly whether patch updates may auto-merge once CI passes; never auto-merge a major.
- The PR gate workflow, reading the accepted-risk file.
- The daily job step: check the source, read the findings, compare them with the accepted-risk file, post the result, and start the agent when there is something to triage. It needs a token that can read Dependabot alerts (a fine-grained token or a GitHub App with "Dependabot alerts: read"; the default workflow token may not be enough) and the agent's API key, both as CI secrets.

## Anti-Patterns

- Treating CVSS as priority without checking reachability.
- Reporting "no alerts" as all clear when Dependabot alerts are off or the scan did not run.
- Opening a second PR for a fix Dependabot already proposed.
- Mixing security fixes and routine updates in one PR.
- Merging without the user's confirmation, or merging from a daily run.
- Calling a PR safe while a check is still pending.
- Auto-merging a major version bump behind "green CI".
- Accepting an advisory with no expiry and no reason.
- Bumping one package and leaving a conflicting transitive version in the lockfile.
- Downgrading a package, or overriding it to an older version, to make an install or a test pass.
- Carrying a heavy dependency for one helper that could be inlined.

## Output

```markdown
### Source
[Dependabot alerts, OSV-Scanner, or the package manager's audit, and what it covered]

### Triage
| Finding | Package (direct/transitive) | Reachable? | Env | Priority | Action | PR |

### Accepted (new or renewed)
| Finding | Reason | Compensating control | Expires |

### Routine updates (manual runs)
[Patch and minor updates applied, packages left out and why, majors listed with their breaking changes]

### Merge offer (manual runs)
| PR | Opened by | Safe to merge? | Why |
```
