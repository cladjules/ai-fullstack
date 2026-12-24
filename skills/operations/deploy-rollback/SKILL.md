---
name: deploy-rollback
description: Ship a change to production safely and be able to reverse it fast — pre-deploy gates, backward-compatible migrations, deploy verification against live signals, and a rollback plan written before the deploy. Use when deploying, promoting, or rolling back a release, or when a change carries a schema migration, a risky cutover, or a tight availability requirement.
---

# Deploy and Rollback

Read the project's stack profile (`docs/stack.md`) before choosing tools. When it is missing or does not cover this area, run `project-setup` for that area rather than guessing.

## Goal

Get a change into production without a window where it is broken and cannot be reversed. A deploy is not done when it builds; it is done when the critical path is verified live and a rollback path exists.

## Non-Negotiable Ship Rule

Do not deploy a change that cannot be reversed. Before the deploy starts:

1. CI is green on the exact commit being shipped.
2. The rollback plan is written down — the trigger, who decides, and the exact command — not improvised during the incident.
3. Every migration in the deploy is backward compatible with the currently running code.
4. The critical user path has a smoke check ready to run after the deploy.

## The Migration / Rollback Hazard

A platform rollback reverts code, not the database. The schema the new migration applied stays applied. So a migration must never break the code it is deployed alongside or the code it might roll back to.

- Use expand/contract. Add columns and tables first, in a deploy whose code tolerates both old and new shapes. Drop or rename only in a later deploy, once no running code references the old shape.
- Never combine an additive migration and a destructive one in the same deploy.
- A failed migration must fail the build so the deploy never goes live, and the previous version keeps serving.
- Backfills are separate from the schema change: idempotent, resumable, rate-limited, and safe to run while both code versions are live.

## Deploy Verification

- Prefer a canary or rolling release where the platform supports it; shift a fraction of traffic first and watch before full promotion.
- Immediately after promotion, run the critical-path smoke check and watch the signals the `../monitoring` plan defined: error rate, p95/p99 latency, and the money/auth outcomes, compared against the pre-deploy baseline.
- Watch for a stated observation window, not just until the page loads. A regression often appears minutes in, under real traffic.
- Confirm new instrumentation and alarms are reporting, so the next incident is visible.
- **On a server or container that serves files from disk** (not a host that serves only the build output), the smoke check also requests what must never be served: `/.env`, `/.git/config`, source maps not meant to be public, and debug routes. Each answers 404 or 403; anything else is a rollback trigger, and the secrets it exposed are rotated (`../../coding/skills/secrets.md`).

## Rollback Criteria

- Define the rollback trigger before deploying: a smoke-check failure, error rate above baseline by a set margin, a latency or saturation breach, or a data-integrity mismatch.
- Name the decision owner and a time box. "We watch for N minutes; if the trigger is hit, we roll back" beats debating mid-incident.
- Choose rollback versus forward-fix deliberately: roll back when the previous version is known good and the cause is unknown; forward-fix only when the fix is trivial, understood, and faster than a rollback, and the schema allows it.
- After a rollback, confirm the previous version is actually serving and healthy — a rollback is itself a deploy to verify.
- The decision owner is the rollback owner in the stack profile's Owners row unless the deploy plan names another.

## Deploy Notice

When the stack profile names a deploys channel, post what shipped (the version or commit and the environment) and the outcome (verified, or rolled back with the trigger that was hit). With `later` or `none`, skip it and say so in the output.

## Before Deploy

- Green CI on the shipped commit; migrations reviewed for backward compatibility and destructive statements.
- Rollback plan, trigger, and owner written down.
- Feature flag in place for anything that should be dark-launched or killable without a redeploy.
- Smoke check and the relevant dashboard open.

## Trigger And Cadence

- **When:** every production deploy, and every promotion between environments.
- **Setup as code:** the pipeline enforces the gates — green CI on the shipped commit, a migration compatibility check, and the smoke check — rather than relying on someone remembering them. A failed migration fails the build so the deploy never goes live.
- **Runs on:** a merge to the release branch or a tagged release (see `release`), then the observation window after promotion.
- **Keep current:** run a rollback on a non-production environment in the daily scheduled pipeline so the exact command keeps working, and update the smoke check whenever the critical path changes.

## Anti-Patterns

- Shipping an additive and a destructive migration together, so rollback corrupts or crashes.
- "Deploy and move on" — closing the tab before the observation window.
- Deciding whether to roll back only after the incident starts.
- Treating a forward-fix as free when it needs its own build, review, and deploy time.
- A feature flag that gates the UI but not the irreversible backend effect.

## Output

```markdown
### Deploy plan
[What ships, the commit, migrations and their compatibility, flags]

### Verification
[Smoke steps, signals watched, baseline, observation window]

### Rollback
[Trigger, owner, exact command, and what to re-verify after]
```
