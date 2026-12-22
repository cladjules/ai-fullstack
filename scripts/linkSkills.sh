#!/usr/bin/env bash
# Links this repository's skills and command guardrails into the agents on this machine, or removes the links.
# With the Claude Code and Codex plugins installed (README, Quick start), only the guardrails a plugin cannot
# carry need linking: --guardrails-only. Linking skills is for agents without plugin support (Copilot) and for
# working on the skills themselves.
#
# Usage: linkSkills.sh [--guardrails-only | --unlink] [--only <agents>]
#   (no option)        link every skill into every agent's skill folder, and the guardrails
#   --guardrails-only  link only the guardrails: Claude Code's hook script, Codex's rules file, Hermes's hook
#   --unlink           remove the skill links that point into this repository; real folders, links to anywhere
#                      else, and the guardrails are left alone
#   --only <agents>    limit linking or unlinking skills to these agents, comma-separated:
#                      claude, codex, copilot, agents (~/.agents/skills)
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPOSITORY_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

profile_dir="${AI_FULLSTACK_SKILLS_HOME:-$HOME}"

# "<link name>|<path relative to the repository root>".
SKILL_ENTRIES=(
  "project-setup|skills/project-setup"
  "coding|skills/coding"
  "code-review|skills/reviews/code-review"
  "review-eval|skills/reviews/review-eval"
  "pull-requests|skills/reviews/pull-requests"
  "monitoring|skills/operations/monitoring"
  "deploy-rollback|skills/operations/deploy-rollback"
  "infra-review|skills/operations/infra-review"
  "maintenance|skills/operations/maintenance"
  "autopilot-setup|skills/operations/autopilot-setup"
  "dependency-triage|skills/operations/dependency-triage"
  "error-triage|skills/operations/error-triage"
  "release|skills/operations/release"
  "e2e-testing|skills/testing/e2e-testing"
  "load-testing|skills/testing/load-testing"
  "regression-testing|skills/testing/regression-testing"
  "solidity-audit|skills/solidity-audit"
)

agent_dir() {
  case "$1" in
    claude) echo "$profile_dir/.claude/skills" ;;
    codex) echo "$profile_dir/.codex/skills" ;;
    copilot) echo "$profile_dir/.copilot/skills" ;;
    agents) echo "$profile_dir/.agents/skills" ;;
    *) return 1 ;;
  esac
}

mode=link
only=""
while [ $# -gt 0 ]; do
  case "$1" in
    --guardrails-only) mode=guardrails; shift ;;
    --unlink) mode=unlink; shift ;;
    --only) only="${2:?--only needs a list of agents, for example copilot}"; shift 2 ;;
    --only=*) only="${1#*=}"; shift ;;
    -h | --help) sed -n '2,14p' "$0"; exit 0 ;;
    *) echo "Unknown option: $1 (see --help)" >&2; exit 1 ;;
  esac
done

if [ -n "$only" ]; then
  IFS=, read -r -a selected <<< "$only"
else
  selected=(claude codex copilot agents)
fi
destinations=()
for agent in "${selected[@]}"; do
  if ! destination="$(agent_dir "$agent")"; then
    echo "Unknown agent: $agent (claude, codex, copilot, agents)" >&2
    exit 1
  fi
  destinations+=("$destination")
done

# Removes every link in the chosen folders that points into this repository: current skills, renamed ones, and
# broken leftovers alike. Real directories and links to anywhere else are never touched.
unlink_skills() {
  local destination link removed=0
  for destination in "${destinations[@]}"; do
    [[ -d "$destination" ]] || continue
    for link in "$destination"/*; do
      [[ -L "$link" ]] || continue
      case "$(readlink "$link")" in
        "$REPOSITORY_ROOT"/*)
          rm "$link"
          removed=$((removed + 1))
          echo "  removed $(basename "$link") from $destination" ;;
      esac
    done
  done
  echo "Removed $removed skill link(s). The guardrails were left in place."
}

link_skills() {
  local entry skill_name skill_dir destination link
  # Validate the complete batch before replacing any links. A real directory or file may belong to a manually
  # installed skill and must never be overwritten.
  for entry in "${SKILL_ENTRIES[@]}"; do
    skill_name="${entry%%|*}"
    skill_dir="$REPOSITORY_ROOT/${entry#*|}"
    if [[ ! -f "$skill_dir/SKILL.md" ]]; then
      echo "Missing skill entrypoint: $skill_dir/SKILL.md" >&2
      exit 1
    fi
    for destination in "${destinations[@]}"; do
      if [[ -e "$destination/$skill_name" && ! -L "$destination/$skill_name" ]]; then
        echo "Refusing to overwrite an existing skill: $destination/$skill_name" >&2
        exit 1
      fi
    done
  done

  for destination in "${destinations[@]}"; do
    mkdir -p "$destination"
    # Links left behind by an earlier layout or a renamed skill: broken, and pointing into this repository.
    for link in "$destination"/*; do
      [[ -L "$link" && ! -e "$link" ]] || continue
      case "$(readlink "$link")" in
        "$REPOSITORY_ROOT"/*) rm "$link"; echo "  removed stale link $(basename "$link") from $destination" ;;
      esac
    done
  done

  echo "Linking ai-fullstack skills into: ${selected[*]}"
  for entry in "${SKILL_ENTRIES[@]}"; do
    skill_name="${entry%%|*}"
    skill_dir="$REPOSITORY_ROOT/${entry#*|}"
    for destination in "${destinations[@]}"; do
      ln -sfn "$skill_dir" "$destination/$skill_name"
    done
    echo "  linked $skill_name"
  done
}

# Guardrail adapters. A real file is replaced only when identical to the repository copy (an earlier manual
# install); a customised one is never overwritten.
link_guardrail() {
  local source="$1" destination="$2"
  mkdir -p "$(dirname "$destination")"
  if [[ -e "$destination" && ! -L "$destination" ]]; then
    if cmp -s "$source" "$destination"; then
      rm "$destination"
    else
      echo "Refusing to overwrite a customised file: $destination" >&2
      exit 1
    fi
  fi
  ln -sfn "$source" "$destination"
  echo "  linked guardrail $(basename "$destination")"
}

# Warns about Read rules in ~/.claude/settings.json, in ask or deny, that also match example env files, such as
# Read(**/.env*). A deny blocks the read, an ask does too in a headless run where nobody answers it, and an allow
# rule overrides neither. Edit needs a Read first, so the run cannot change the file. It only warns: that file
# holds personal settings.
warn_broad_env_rules() {
  local settings="$profile_dir/.claude/settings.json" snippet="$REPOSITORY_ROOT/guardrails/settings.snippet.json"
  local list rule pattern folder name example
  local -a flagged=()
  [[ -f "$settings" ]] || return 0
  if ! command -v jq > /dev/null 2>&1; then
    echo "Skipped checking $settings for Read rules that block .env.example: jq is not installed." >&2
    return 0
  fi
  while IFS=$'\t' read -r list rule; do
    pattern="${rule#Read(}"
    pattern="${pattern%)}"
    folder=""
    [[ "$pattern" == */* ]] && folder="${pattern%/*}"
    name="${pattern##*/}"
    # Only rules that reach a project's files: no folder, or one ending in **. Read(~/.ssh/*) is not one.
    case "$folder" in "" | . | *'**') ;; *) continue ;; esac
    for example in .env.example .env.sample .env.template .env.dist; do
      # shellcheck disable=SC2053 # $name is the rule's glob, unquoted on purpose.
      if [[ "$example" == $name ]]; then
        flagged+=("$list: $rule")
        break
      fi
    done
  done < <(jq -r '(.permissions // {}) | to_entries[] | select(.key == "ask" or .key == "deny") | .key as $list
    | .value[]? | select(type == "string" and startswith("Read(")) | "\($list)\t\(.)"' "$settings" 2> /dev/null)
  [[ ${#flagged[@]} -gt 0 ]] || return 0
  {
    echo "Warning: these Read rules in $settings also match example env files (.env.example, .sample, .template, .dist):"
    printf '  %s\n' "${flagged[@]}"
    echo "  A deny blocks those reads, and so does an ask in a headless run (the autopilot), where nobody answers it."
    echo "  An allow rule overrides neither, and Edit needs a Read first, so the run cannot change those files."
    echo "  Replace them with the snippet's env rules, which skip examples:"
    jq -r '.permissions.deny[] | select(contains(".env"))' "$snippet" | sed 's/^/    /'
    echo "  $settings was left unchanged."
  } >&2
}

link_guardrails() {
  link_guardrail "$REPOSITORY_ROOT/guardrails/adapters/claude/hook.sh" "$profile_dir/.claude/hooks/guardrails-claude.sh"
  link_guardrail "$REPOSITORY_ROOT/guardrails/adapters/codex/guardrails.rules" "$profile_dir/.codex/rules/guardrails.rules"
  # Hermes only when it is installed: the hook is wired per profile (adapters/hermes/config.snippet.yaml).
  if [[ -d "$profile_dir/.hermes" ]]; then
    link_guardrail "$REPOSITORY_ROOT/guardrails/adapters/hermes/hook.sh" "$profile_dir/.hermes/hooks/guardrails-hermes.sh"
  fi
  echo "Done. Global instructions were left unchanged."
  echo "Claude Code: merge the permissions block of guardrails/settings.snippet.json into ~/.claude/settings.json;"
  echo "  also its hooks block when you link skills instead of using the plugin (the plugin registers the hook)."
  warn_broad_env_rules
  if [[ -d "$profile_dir/.hermes" ]]; then
    echo "Hermes: the autopilot profile wires the hook itself; for another profile, merge guardrails/adapters/hermes/config.snippet.yaml."
  fi
}

case "$mode" in
  unlink) unlink_skills ;;
  guardrails) link_guardrails ;;
  link) link_skills; link_guardrails ;;
esac
