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

# Every folder under skills/ that holds a SKILL.md is a skill, linked under the folder's name (checkSkills.mjs keeps
# each name equal to its folder and unique). A skill inside a Hermes profile distribution (a folder holding
# distribution.yaml) belongs to that profile and is installed with it, not linked.
inside_distribution() {
  local dir="$1"
  while [[ "$dir" == "$REPOSITORY_ROOT/"* ]]; do
    [[ -f "$dir/distribution.yaml" ]] && return 0
    dir="$(dirname "$dir")"
  done
  return 1
}

skill_dirs=()
find_skills() {
  local skill_file
  while IFS= read -r skill_file; do
    inside_distribution "$(dirname "$skill_file")" || skill_dirs+=("$(dirname "$skill_file")")
  done < <(find "$REPOSITORY_ROOT/skills" -name SKILL.md -not -path '*/node_modules/*' | LC_ALL=C sort)
  if [[ ${#skill_dirs[@]} -eq 0 ]]; then
    echo "No skills found under $REPOSITORY_ROOT/skills" >&2
    exit 1
  fi
}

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
  local skill_name skill_dir destination link duplicates
  find_skills
  # Validate the complete batch before replacing any links. Two skills with one folder name would replace each
  # other's link, and a real directory or file may belong to a manually installed skill and must never be overwritten.
  duplicates="$(for skill_dir in "${skill_dirs[@]}"; do basename "$skill_dir"; done | sort | uniq -d | tr '\n' ' ')"
  if [[ -n "$duplicates" ]]; then
    echo "Skills share a folder name, so their links would collide: ${duplicates% }" >&2
    exit 1
  fi
  for skill_dir in "${skill_dirs[@]}"; do
    skill_name="$(basename "$skill_dir")"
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
  for skill_dir in "${skill_dirs[@]}"; do
    skill_name="$(basename "$skill_dir")"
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
  if [[ -d "$profile_dir/.hermes" ]]; then
    echo "Hermes: the autopilot profile wires the hook itself; for another profile, merge guardrails/adapters/hermes/config.snippet.yaml."
  fi
}

case "$mode" in
  unlink) unlink_skills ;;
  guardrails) link_guardrails ;;
  link) link_skills; link_guardrails ;;
esac
