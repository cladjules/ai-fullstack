#!/usr/bin/env bash
# Claude Code PreToolUse adapter: payload JSON on stdin -> permissionDecision JSON.
# Matcher "Bash|Write|Edit|MultiEdit|NotebookEdit|Read|Grep": Bash commands go to guard.sh, file-writing
# tools to `guard.sh --path`, and Read or Grep on a path to `guard.sh --read` (env files are denied).
# The project folder is CLAUDE_PROJECT_DIR (set for hooks), not the payload cwd: the shell's cwd persists
# between Bash calls, so an earlier `cd ~` must not make the home folder count as the project.
# Claude's own memory folder for this project and its plans folder are allowed folders too (GUARD_EXTRA_ROOTS),
# so saving or pruning memories and writing plans never asks.
# It fails closed: a call it can't read, or a guard that fails, is denied. Printing nothing would let it through.
here="$(cd "$(dirname "$(readlink "${BASH_SOURCE[0]}" || echo "${BASH_SOURCE[0]}")")" && pwd)"
payload="$(cat)"
deny() {
  printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"%s"}}\n' "$1"
  exit 0
}
command -v jq >/dev/null 2>&1 ||
  deny "The guard can't read this call: jq is not installed (guardrails). Install jq, then try again."
field() { printf '%s' "$payload" | jq -r "$1 // \"\"" 2>/dev/null; }
tool="$(field .tool_name)"
[ -n "$tool" ] || deny "The guard can't read this call: the hook payload has no tool name (guardrails)."
cwd="$(field .cwd)"
project="${CLAUDE_PROJECT_DIR:-$cwd}"
memory_dir="$HOME/.claude/projects/$(printf '%s' "$project" | sed 's/[^A-Za-z0-9]/-/g')/memory"
export GUARD_EXTRA_ROOTS="$memory_dir:$HOME/.claude/plans"
# A subagent's call carries its type (`ai-fullstack:implementer`); a build agent's contract is contract.json in
# the scratchpad the session shares with its subagents (coding's Parallel Build).
agent_type="$(field .agent_type)"
if [ -n "$agent_type" ]; then
  export GUARD_AGENT_ROLE="${agent_type##*:}"
  scratchpad="$(field .scratchpad_dir)"
  [ -n "$scratchpad" ] && export GUARD_CONTRACT="$scratchpad/contract.json"
fi
status=0
case "$tool" in
  Write | Edit | MultiEdit | NotebookEdit)
    target="$(field '.tool_input.file_path // .tool_input.notebook_path')"
    out="$(bash "$here/../../guard.sh" --path "$target" "$cwd" "$project")" || status=$? ;;
  Read | Grep)
    target="$(field '.tool_input.file_path // .tool_input.path')"
    [ -n "$target" ] || exit 0
    out="$(bash "$here/../../guard.sh" --read "$target" "$cwd" "$project")" || status=$? ;;
  *)
    out="$(bash "$here/../../guard.sh" "$(field .tool_input.command)" "$cwd" "$project")" || status=$? ;;
esac
# guard.sh exits 0 whenever it reaches a decision, so any other status means it did not check the call.
[ "$status" -eq 0 ] || deny "The guard failed (exit $status) and could not check this call (guardrails)."
IFS=$'\t' read -r decision reason <<< "$out"
[ -n "${decision:-}" ] || exit 0
jq -n --arg d "$decision" --arg r "$reason" \
  '{hookSpecificOutput:{hookEventName:"PreToolUse",permissionDecision:$d,permissionDecisionReason:$r}}'
