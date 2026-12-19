#!/usr/bin/env bash
# Tests for linkSkills.sh against throwaway home folders (AI_FULLSTACK_SKILLS_HOME), never the real one.
# Usage: bash scripts/linkSkills.test.sh
set -u
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo="$(cd "$here/.." && pwd)"
fixture="$(mktemp -d)"
trap 'rm -rf "$fixture"' EXIT

total=0
failed=0
check() { # check <label> <condition...>
  local label="$1"
  shift
  total=$((total + 1))
  "$@" || { failed=$((failed + 1)); echo "FAIL $label"; }
}
fails() { ! "$@"; }
run() { local home="$1"; shift; AI_FULLSTACK_SKILLS_HOME="$home" bash "$here/linkSkills.sh" "$@" > "$home.log" 2>&1; }
links_into_repo() { # how many links in folder $1 point into the repository
  local n=0 l
  for l in "$1"/*; do [ -L "$l" ] && case "$(readlink "$l")" in "$repo"/*) n=$((n + 1)) ;; esac; done
  echo $n
}
skills=$(grep -c -E '^  "[a-z0-9-]+\|skills/' "$here/linkSkills.sh")

# Default: every skill into every agent, and the guardrails.
h="$fixture/home1"; mkdir -p "$h"
run "$h"
for agent in .claude .codex .copilot .agents; do
  check "link: $skills skills in $agent" [ "$(links_into_repo "$h/$agent/skills")" -eq "$skills" ]
done
check 'link: Claude hook script' [ -L "$h/.claude/hooks/guardrails-claude.sh" ]
check 'link: Codex rules' [ -L "$h/.codex/rules/guardrails.rules" ]
check 'link: no Hermes hook without Hermes' [ ! -e "$h/.hermes/hooks/guardrails-hermes.sh" ]

# Unlink: only links into this repository go; a foreign link, a real folder, and the guardrails stay.
ln -s /tmp "$h/.claude/skills/foreign"
mkdir "$h/.claude/skills/mine"
run "$h" --unlink
for agent in .claude .codex .copilot .agents; do
  check "unlink: no skill links left in $agent" [ "$(links_into_repo "$h/$agent/skills")" -eq 0 ]
done
check 'unlink: a link to elsewhere stays' [ -L "$h/.claude/skills/foreign" ]
check 'unlink: a real folder stays' [ -d "$h/.claude/skills/mine" ]
check 'unlink: guardrails stay' [ -L "$h/.codex/rules/guardrails.rules" ]

# Guardrails only, with Hermes installed: no skill folders touched.
h="$fixture/home2"; mkdir -p "$h/.hermes"
run "$h" --guardrails-only
check 'guardrails-only: no Claude skills' [ ! -e "$h/.claude/skills" ]
check 'guardrails-only: no Codex skills' [ ! -e "$h/.codex/skills" ]
check 'guardrails-only: Codex rules' [ -L "$h/.codex/rules/guardrails.rules" ]
check 'guardrails-only: Hermes hook with Hermes installed' [ -L "$h/.hermes/hooks/guardrails-hermes.sh" ]
check 'guardrails-only: the link points at the adapter' [ "$(readlink "$h/.hermes/hooks/guardrails-hermes.sh")" = "$repo/guardrails/adapters/hermes/hook.sh" ]

# --only: one agent, for linking and for unlinking.
h="$fixture/home3"; mkdir -p "$h"
run "$h" --only copilot
check 'only copilot: Copilot linked' [ "$(links_into_repo "$h/.copilot/skills")" -eq "$skills" ]
check 'only copilot: Claude untouched' [ ! -e "$h/.claude/skills" ]
run "$h" --only claude,codex
run "$h" --unlink --only codex
check 'unlink only codex: Codex emptied' [ "$(links_into_repo "$h/.codex/skills")" -eq 0 ]
check 'unlink only codex: Claude kept' [ "$(links_into_repo "$h/.claude/skills")" -eq "$skills" ]
check 'unlink only codex: Copilot kept' [ "$(links_into_repo "$h/.copilot/skills")" -eq "$skills" ]

# Refusals: a real folder with a skill's name, an unknown agent, an unknown option.
h="$fixture/home4"; mkdir -p "$h/.claude/skills/coding"
check 'a real folder named like a skill is refused' fails run "$h"
check 'nothing linked after a refusal' [ "$(links_into_repo "$h/.claude/skills")" -eq 0 ]
check 'an unknown agent is refused' fails run "$fixture/home5" --only cursor
check 'an unknown option is refused' fails run "$fixture/home5" --link-everything

printf '%d/%d linkSkills cases passed\n' "$((total - failed))" "$total"
[ $failed -eq 0 ]
