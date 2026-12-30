---
name: release
description: Cut a release — decide the version from the change, generate release notes from Conventional Commits, tag, and publish — as the ship moment between a merged PR and a production deploy. Use when tagging a version, drafting a changelog or GitHub release, or coordinating what goes out; it hands off to deploy-rollback for the actual rollout.
---

# Release

Read the project's stack profile (`docs/stack.md`) before choosing tools. When it is missing or does not cover this area, run `project-setup` for that area rather than guessing.

## Goal

Turn a set of merged changes into a named, documented, reversible release. A release is the handoff between the `../../reviews/pull-requests` workflow that produced the commits and the `../deploy-rollback` that ships them.

## Version Decision

- Derive the version from the change using semantic versioning, read off the Conventional Commit types that `pull-requests` enforces: a breaking change is major, a feature is minor, a fix is patch.
- One breaking change in the set makes the whole release major, regardless of how many fixes it also carries.
- Use a pre-release tag (`-rc`, `-beta`) when the build needs validation before general rollout.

## Release Notes

- Generate the changelog from the commit history between the last tag and this one, grouped by type (features, fixes, breaking changes), with breaking changes and migration steps called out first.
- Curate the machine-generated list into something a reader understands — drop noise, keep what changed for users and operators. Conventional Commits give structure, not prose.
- Credit nothing that misleads about scope; the notes describe what actually shipped.

## Tag and Publish

- Only tag a commit whose CI is green; never tag a known-broken build.
- Create an annotated tag at the exact released commit, push it, and publish the release (e.g. a GitHub Release) with the curated notes and any artifacts.
- Keep the tag immutable — never move a published tag. A mistake gets a new version, not a rewritten one.

## Announce

The stack profile's Release announcements row says where and how; announce nowhere else.

- **Posted automatically:** the release workflow posts to the releases channel's webhook after the release is published.
- **Drafted:** write the post and give it to the user to send.
- **The post:** the version, the two or three changes that matter to users (breaking changes and migration steps first), and the release link. Chat mentions disabled; no internal-only detail.
- **`later` or `none`:** skip it and say so in one line of the output.

## Coordinate With Deploy

- The release names what ships; `../deploy-rollback` performs the rollout and verification. Sequence them: tag → deploy → verify → (roll back to the previous tag if the trigger is hit).
- A rollback target is a previous release tag, which is why every production deploy comes from a tagged release.

## Trigger And Cadence

- **When:** on a merge to the release branch, or on demand for a hotfix.
- **Setup as code:** a release workflow assembles notes from Conventional Commits, tags the commit, and publishes the release, with a required green-CI check before it tags. `project-setup` scaffolds `release-please` from its `references/ci/release.yml`: every merge updates one release PR, and merging that PR releases. Manual tagging is the fallback, not the process.
- **Runs on:** the merge, then hands off to `deploy-rollback` for the rollout.
- **Keep current:** if release notes are consistently rewritten by hand, fix the commit conventions that feed them (see `pull-requests`) rather than the notes.

## Anti-Patterns

- Tagging a red build, or tagging before CI finishes.
- Moving or re-pointing a published tag instead of cutting a new version.
- Shipping raw commit subjects as release notes with no curation.
- A major break buried under "fixes" because the version was bumped by habit.
- A release with no corresponding deploy/rollback plan.

## Output

```markdown
### Release
[Version, previous tag, commit, pre-release or stable]

### Notes
[Curated changelog grouped by type; breaking changes + migration first]

### Announcement
[Channel and whether it was posted, the drafted post, or skipped]

### Rollout
[Handoff to deploy-rollback; rollback target tag]
```
