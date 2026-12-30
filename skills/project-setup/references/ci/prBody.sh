#!/usr/bin/env bash
# Checks that a pull request's description carries what its reviewer and review-eval read (pull-requests, PR
# Body): on a change to behavior, the Proof table with a Kind for every claim and the Monitoring decision; on a
# fix, the `Introduced by:` line; on an agent PR (the `agent` label, or a body with an `Agent:` line), the footer. It checks the shape, never whether a claim is true.
# A change to behavior is any changed file that is not documentation (Markdown, text, docs/, a licence). With no
# file list, every PR counts as one. A line `Proof: not needed - <reason>` says the PR changes no behavior anyway
# (a version bump, a comment), so neither Proof nor Monitoring is asked for.
# Input: PR_TITLE, PR_BODY, PR_LABELS (comma-separated), CHANGED_FILES (one per line), and PR_BODY_CHECK: warn
# (default) reports each problem as a warning and passes, enforce fails. Usage: prBody.sh
set -uo pipefail

title="${PR_TITLE:-}"
body="$(printf '%s\n' "${PR_BODY:-}" | tr -d '\r')"
mode="${PR_BODY_CHECK:-warn}"
problems=()

behavior=0
if [ -z "${CHANGED_FILES:-}" ]; then
  behavior=1
else
  while IFS= read -r file; do
    [ -n "$file" ] || continue
    # What configures agents or CI is Markdown that changes behavior (agent instructions, the stack profile); a .txt
    # outside docs/ may be read by code (requirements.txt, robots.txt, llms.txt).
    case "$file" in
      AGENTS.md | */AGENTS.md | CLAUDE.md | */CLAUDE.md | SKILL.md | */SKILL.md | docs/stack.md | .claude/* | .codex/* | .cursor/* | .github/*) behavior=1 ;;
      *.md | *.mdx | docs/* | LICENSE | LICENSE.* | LICENCE*) ;;
      *) behavior=1 ;;
    esac
  done <<< "$CHANGED_FILES"
fi
printf '%s\n' "$body" | grep -qiE '^[-*[:space:]]*Proof: not needed[[:space:]]*[-:–—][[:space:]]*[^[:space:]]' && behavior=0

# section <name>: the lines under the `## <name>` (or `###`) heading, up to the next heading.
section() {
  printf '%s\n' "$body" | awk -v name="$1" '
    /^#+[[:space:]]/ {
      if (inside) exit
      heading = $0; sub(/^#+[[:space:]]+/, "", heading); sub(/[[:space:]]+$/, "", heading)
      if (tolower(heading) == tolower(name) && ($0 ~ /^##[[:space:]]/ || $0 ~ /^###[[:space:]]/)) { inside = 1; next }
    }
    inside { print }'
}

if [ $behavior = 1 ]; then
  proof="$(section Proof)"
  if [ -z "$(printf '%s' "$proof" | tr -d '[:space:]')" ]; then
    problems+=("No \`## Proof\` table: a change to behavior lists each claim with what proves it (pull-requests, Proof).")
  else
    # The Kind column of every row after the header and its --- separator.
    kinds="$(printf '%s\n' "$proof" | awk -F'|' '
      /^[[:space:]]*\|/ {
        if (!col) { for (i = 2; i < NF; i++) { c = $i; gsub(/^[[:space:]]+|[[:space:]]+$/, "", c); if (tolower(c) == "kind") col = i } ; next }
        if ($0 ~ /^[[:space:]]*\|[[:space:]:|-]+$/) next
        k = $col; gsub(/^[[:space:]]+|[[:space:]]+$/, "", k); print (k == "" ? "(empty)" : k)
      }
      END { if (!col) print "NO-KIND-COLUMN" }')"
    if [ "$kinds" = NO-KIND-COLUMN ] || [ -z "$kinds" ]; then
      problems+=("The Proof table needs a Kind column and at least one claim (pull-requests, Proof).")
    else
      while IFS= read -r kind; do
        case "$(printf '%s' "$kind" | tr '[:upper:]' '[:lower:]' | sed "s/’/'/g")" in
          "ci check"* | "ci artifact"* | "agent's word"* | "check by hand"*) ;;
          *) problems+=("A Proof row's Kind is \"$kind\": use CI check, CI artifact, Agent's word, or Check by hand.") ;;
        esac
      done <<< "$kinds"
    fi
  fi
  monitoring="$(section Monitoring)"
  if ! printf '%s\n' "$monitoring" | grep -qiE '^[-*[:space:]]*(new metric[[:space:]]+[^[:space:]]|adds[[:space:]]+[^[:space:]]|none:[[:space:]]*[^[:space:]])'; then
    problems+=("No metric decision under \`## Monitoring\`: \`new metric <name> …\`, \`adds <what> to <metric>\`, or \`none: <reason>\` (pull-requests, PR Body).")
  fi
fi

case "$title" in
  fix:* | fix\(*)
    printf '%s\n' "$body" | grep -qE '^[-*[:space:]]*Introduced by:[[:space:]]*(#[0-9]+|unknown[[:space:]]+\(.+\))' ||
      problems+=("A fix names where the bug came from: \`Introduced by: #N\`, or \`Introduced by: unknown (<reason>)\` (pull-requests, PR Body).") ;;
esac

# The label can arrive after the PR opens, so an `Agent:` line marks an agent PR too.
footer="$(printf '%s\n' "$body" | grep -E '^Agent: ' | tail -1)"
agent=0
case ",${PR_LABELS:-}," in *,agent,*) agent=1 ;; esac
[ -n "$footer" ] && agent=1
if [ $agent = 1 ]; then
  case "$footer" in
    *" Model: "*" Skills: "*" Task: "*) ;;
    *) problems+=("An agent PR ends with the footer \`Agent: … · Model: … · Skills: … · Task: …\` (pull-requests, Creating The PR).") ;;
  esac
fi

if [ ${#problems[@]} -eq 0 ]; then
  echo "The description carries what this pull request needs."
  exit 0
fi
level=warning
[ "$mode" = enforce ] && level=error
for p in "${problems[@]}"; do printf '::%s title=PR description::%s\n' "$level" "$p"; done
[ "$mode" = enforce ] && exit 1
exit 0
