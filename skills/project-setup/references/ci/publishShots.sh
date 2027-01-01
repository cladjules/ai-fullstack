#!/usr/bin/env bash
# Publishes a pull request's images (its screenshots, its walkthrough GIFs) on the pr-screenshots branch, which is
# never merged, as one commit with no history. Each publish fetches the branch, adds this pull request's images
# to everything already there, writes the whole tree as a single new commit, and force-pushes it with a lease on
# the commit it fetched. Old images never pile up in git history, and when another job published in between, the
# lease fails and it starts again from what that job pushed, so no job drops another's images. For this pull
# request it keeps only this commit's screenshots and its latest walkthrough, since its comment shows those, and it
# drops the folders of
# pull requests that are no longer open, so the branch only ever holds the open ones' latest images. The open
# pull requests come from OPEN_PRS (space-separated numbers) or, without it, from `gh pr list`, asked again on each
# attempt; when neither answers, nothing is dropped.
# Run from a clone whose `origin` is the repository, with a git identity set. Copies the image files (PNG, GIF,
# JPEG, WebP) of <screenshots dir> into pr-<number>/<sha>/, and those of <walkthrough dir>, when given, into
# pr-<number>/walkthrough/, replacing the last walkthrough. Either folder may be missing or empty.
# Usage: publishShots.sh <pr number> <commit sha> <screenshots dir> [<walkthrough dir>]
set -uo pipefail

usage="Usage: publishShots.sh <pr number> <commit sha> <screenshots dir> [<walkthrough dir>]"
pr="${1:?$usage}"
sha="${2:?$usage}"
shots="${3:?$usage}"
walk="${4:-}"
branch=pr-screenshots

# The open pull requests, one number per line; fails when they cannot be listed.
open_prs() {
  if [ -n "${OPEN_PRS:-}" ]; then
    printf '%s\n' $OPEN_PRS
  else
    gh pr list --state open --limit 1000 --json number --jq '.[].number' 2> /dev/null
  fi
}

work="$(mktemp -d)"
tree="$work/tree"
cleanup() {
  git worktree remove --force "$tree" > /dev/null 2>&1
  rm -rf "$work"
}
trap cleanup EXIT

for attempt in 1 2 3 4 5; do
  git worktree remove --force "$tree" > /dev/null 2>&1
  rm -rf "$tree"
  if git fetch -q origin "$branch" 2> /dev/null; then
    lease="$(git rev-parse FETCH_HEAD)"
    git worktree add -q --detach "$tree" "$lease"
  else
    lease=""
    git worktree add -q --detach "$tree"
    git -C "$tree" rm -rfq --ignore-unmatch .
  fi
  # This pull request keeps only this commit's screenshots and its walkthrough folder.
  if [ -d "$tree/pr-$pr" ]; then
    find "$tree/pr-$pr" -mindepth 1 -maxdepth 1 ! -name "$sha" ! -name walkthrough -exec rm -rf {} +
  fi
  # Pull requests that closed or merged lose their folders. An empty list cannot be right (this one is open), so
  # it drops nothing either.
  if open="$(open_prs)" && [ -n "$open" ]; then
    for folder in "$tree"/pr-*; do
      [ -d "$folder" ] || continue
      number="${folder##*/pr-}"
      [ "$number" = "$pr" ] && continue
      printf '%s\n' "$open" | grep -qx "$number" || rm -rf "$folder"
    done
  fi
  copy_images() { # copy_images <from> <to>
    [ -d "$1" ] || return 0
    mkdir -p "$2"
    find "$1" -maxdepth 1 -type f \( -name '*.png' -o -name '*.gif' -o -name '*.jpg' -o -name '*.webp' \) -exec cp {} "$2/" \;
  }
  copy_images "$shots" "$tree/pr-$pr/$sha"
  if [ -n "$walk" ]; then
    rm -rf "$tree/pr-$pr/walkthrough"
    copy_images "$walk" "$tree/pr-$pr/walkthrough"
  fi
  git -C "$tree" add -A
  commit="$(git -C "$tree" commit-tree "$(git -C "$tree" write-tree)" -m "Images of open pull requests (#$pr at ${sha:0:7})")"
  if [ -n "$lease" ]; then
    pushed=0
    git -C "$tree" push -q --force-with-lease="refs/heads/$branch:$lease" origin "$commit:refs/heads/$branch" && pushed=1
  else
    # The branch did not exist: a plain push fails if another job created it in the meantime.
    pushed=0
    git -C "$tree" push -q origin "$commit:refs/heads/$branch" && pushed=1
  fi
  if [ $pushed = 1 ]; then
    echo "Published on $branch as $commit."
    exit 0
  fi
  echo "Another job published first; starting again from its commit (attempt $attempt)." >&2
done
echo "Could not publish on $branch after 5 attempts." >&2
exit 1
