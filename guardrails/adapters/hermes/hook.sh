#!/usr/bin/env bash
# Hermes pre_tool_call shell hook: payload JSON on stdin -> {"action": "block"|"approve", "message"} on stdout.
# Hermes runs commands and edits files with its own tools, which Claude Code's hook never sees, so the same
# guard.sh checks them here:
#   terminal                    -> guard.sh "<command>"
#   write_file, patch           -> guard.sh --path <file>
#   read_file, search_files     -> guard.sh --read <path> (env files are denied; also a search glob naming one)
#   execute_code                -> guard.sh on the Python as an inline script (deletes ask, opening env files is denied)
# guard's deny blocks the call; its ask goes to Hermes's human-approval gate. The project folder is the tool's
# workdir, else the session's cwd (a cron job's --workdir). Register it with config.snippet.yaml.
# It fails closed: a call it can't read, or a guard that fails, is blocked. Printing nothing would let it through.
here="$(cd "$(dirname "$(readlink "${BASH_SOURCE[0]}" || echo "${BASH_SOURCE[0]}")")" && pwd)"
guard="$here/../../guard.sh"
payload="$(cat)"
block() { printf '{"action": "block", "message": "%s"}\n' "$1"; exit 0; }
command -v jq >/dev/null 2>&1 ||
  block "The guard can't read this call: jq is not installed where Hermes runs (guardrails). Install jq, then restart the gateway."
field() { printf '%s' "$payload" | jq -r "$1 // \"\"" 2>/dev/null; }

tool="$(field .tool_name)"
[ -n "$tool" ] || block "The guard can't read this call: the hook payload has no tool name (guardrails)."
cwd="$(field '.tool_input.workdir // .cwd')"
[ -n "$cwd" ] || cwd="$PWD"
project="$cwd"
# The profile's own scratch folder (HERMES_HOME follows the routed profile) is the agent's working space, for
# example a prompt it hands to Claude Code. Only that folder: the rest of the profile holds config and sign-ins.
if [ -n "${HERMES_HOME:-}" ]; then
  export GUARD_EXTRA_ROOTS="${GUARD_EXTRA_ROOTS:+$GUARD_EXTRA_ROOTS:}$HERMES_HOME/cache/scratch"
fi

status=0
case "$tool" in
  terminal)
    out="$(bash "$guard" "$(field .tool_input.command)" "$cwd" "$project")" || status=$? ;;
  write_file | patch)
    out="$(bash "$guard" --path "$(field .tool_input.path)" "$cwd" "$project")" || status=$? ;;
  read_file | search_files)
    glob="$(field .tool_input.file_glob)"
    case "$glob" in
      *example* | *sample* | *template* | *.dist) ;;
      *.env*) out="$(printf 'deny\t%s' "Searching env files is blocked: they hold secret values (guardrails).")" ;;
    esac
    target="$(field .tool_input.path)"
    if [ -z "${out:-}" ] && [ -n "$target" ]; then
      out="$(bash "$guard" --read "$target" "$cwd" "$project")" || status=$?
    fi ;;
  execute_code)
    code="$(field .tool_input.code)"
    out="$(bash "$guard" "python3 - <<'PY'
$code
PY" "$cwd" "$project")" || status=$? ;;
  *) exit 0 ;;
esac
# guard.sh exits 0 whenever it reaches a decision, so any other status means it did not check the call.
[ "$status" -eq 0 ] || block "The guard failed (exit $status) and could not check this call (guardrails)."

IFS=$'\t' read -r decision reason <<< "${out:-}"
case "${decision:-}" in
  deny) jq -n --arg m "$reason" '{action: "block", message: $m}' ;;
  ask)
    # An unattended run (the autopilot's one-shot worker, where Hermes auto-approves) sets GUARD_ASK=deny, so what
    # would need a person is blocked instead of waved through.
    if [ "$(printf '%s' "${GUARD_ASK:-}" | tr '[:upper:]' '[:lower:]')" = deny ]; then
      jq -n --arg m "$reason Nobody can approve it in this unattended run, so it is blocked." '{action: "block", message: $m}'
    else
      jq -n --arg m "$reason" '{action: "approve", message: $m}'
    fi ;;
esac
exit 0
