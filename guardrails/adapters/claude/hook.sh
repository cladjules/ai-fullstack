#!/usr/bin/env bash
# Claude Code PreToolUse adapter: payload JSON on stdin -> permissionDecision JSON.
# Matcher "Bash|Write|Edit|MultiEdit|NotebookEdit|Read|Grep": Bash commands go to guard.sh, file-writing
# tools to `guard.sh --path`, and Read or Grep on a path to `guard.sh --read` (env files are denied).
# The project folder is CLAUDE_PROJECT_DIR (set for hooks), not the payload cwd: the shell's cwd persists
# between Bash calls, so an earlier `cd ~` must not make the home folder count as the project.
# Claude's own memory folder for this project and its plans folder are allowed folders too (GUARD_EXTRA_ROOTS),
# so saving or pruning memories and writing plans never asks.
here="$(cd "$(dirname "$(readlink "${BASH_SOURCE[0]}" || echo "${BASH_SOURCE[0]}")")" && pwd)"
payload="$(cat)"
field() { printf '%s' "$payload" | jq -r "$1 // \"\"" 2>/dev/null; }
tool="$(field .tool_name)"
cwd="$(field .cwd)"
project="${CLAUDE_PROJECT_DIR:-$cwd}"
memory_dir="$HOME/.claude/projects/$(printf '%s' "$project" | sed 's/[^A-Za-z0-9]/-/g')/memory"
export GUARD_EXTRA_ROOTS="$memory_dir:$HOME/.claude/plans"
case "$tool" in
  Write | Edit | MultiEdit | NotebookEdit)
    target="$(field '.tool_input.file_path // .tool_input.notebook_path')"
    out="$(bash "$here/../../guard.sh" --path "$target" "$cwd" "$project")" ;;
  Read | Grep)
    target="$(field '.tool_input.file_path // .tool_input.path')"
    [ -n "$target" ] || exit 0
    out="$(bash "$here/../../guard.sh" --read "$target" "$cwd" "$project")" ;;
  *)
    out="$(bash "$here/../../guard.sh" "$(field .tool_input.command)" "$cwd" "$project")" ;;
esac
IFS=$'\t' read -r decision reason <<< "$out"
[ -n "${decision:-}" ] || exit 0
jq -n --arg d "$decision" --arg r "$reason" \
  '{hookSpecificOutput:{hookEventName:"PreToolUse",permissionDecision:$d,permissionDecisionReason:$r}}'
