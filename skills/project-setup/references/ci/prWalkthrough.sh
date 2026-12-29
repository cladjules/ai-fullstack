#!/usr/bin/env bash
# The PR walkthrough's two steps that need no browser (pr-walkthrough.yml):
#   prWalkthrough.sh specs <changed files>
#       Prints the changed E2E spec files, at most 5: paths under e2e/ or tests/e2e/ ending in .spec or .test
#       (.ts, .tsx, .js, .mjs). E2E_SPEC_PATTERN (an extended regex) replaces the default.
#   prWalkthrough.sh comment <report.json> <out dir> <image base URL>
#       Reads Playwright's JSON report, turns each recorded test video into a GIF in <out dir> (ffmpeg: at most 30
#       seconds, 640 pixels wide, 6 frames a second) and writes <out dir>/comment.md, the PR comment that shows
#       them from <image base URL>. A test with no video is listed without one.
set -uo pipefail

case "${1:-}" in
  specs)
    pattern="${E2E_SPEC_PATTERN:-(^|/)(e2e|tests/e2e)/.*\.(spec|test)\.(ts|tsx|js|mjs)$}"
    grep -E "$pattern" "${2:?Usage: prWalkthrough.sh specs <changed files>}" | head -5
    exit 0 ;;
  comment) ;;
  *) echo "Usage: prWalkthrough.sh specs <changed files> | comment <report.json> <out dir> <image base URL>" >&2; exit 2 ;;
esac

report="${2:?report.json}"
out="${3:?out dir}"
base="${4:?image base URL}"
mkdir -p "$out"
comment="$out/comment.md"

# One line per test: status, title (with its describe blocks), spec file, and the video's path or "-".
tests="$(jq -r '
  def walk($prefix):
    ((.specs // [])[] as $s | ($s.tests // [])[] |
      [ (if (.status // "") == "expected" or (.status // "") == "flaky" then "passed" elif (.status // "") == "skipped" then "skipped" else "failed" end),
        ([$prefix[], $s.title] | join(" › ")),
        $s.file,
        ([(.results // [])[] | (.attachments // [])[] | select(.name == "video") | .path] | last // "-") ] | @tsv),
    ((.suites // [])[] as $x | $x | walk($prefix + [$x.title]));
  # Top-level suites are the spec files; the title starts at their describe blocks.
  (.suites // [])[] | walk([])' "$report")" || { echo "Cannot read the Playwright report: $report" >&2; exit 1; }

{
  echo "<!-- pr-walkthrough -->"
  echo "### Walkthrough"
  echo
  echo "The \`@daily\` tests of the specs this PR changes, run against its preview and recorded."
  echo
} > "$comment"

n=0
recorded=0
while IFS=$'\t' read -r status title file video; do
  [ -n "$title" ] || continue
  n=$((n + 1))
  case "$status" in passed) mark="✅" ;; skipped) mark="⏭️" ;; *) mark="❌" ;; esac
  printf '#### %s %s\n\n`%s`\n\n' "$mark" "$title" "$file" >> "$comment"
  if [ "$video" != "-" ] && [ -f "$video" ]; then
    gif="walk-$n.gif"
    if ffmpeg -loglevel error -y -t 30 -i "$video" \
      -vf "fps=6,scale=640:-1:flags=lanczos,split[a][b];[a]palettegen=stats_mode=diff[p];[b][p]paletteuse=diff_mode=rectangle" \
      -loop 0 "$out/$gif"; then
      printf '![%s](%s/%s?raw=true)\n\n' "$title" "$base" "$gif" >> "$comment"
      recorded=$((recorded + 1))
    else
      echo "No GIF: the video could not be converted." >> "$comment"
      echo >> "$comment"
    fi
  else
    echo "No video was recorded for this test." >> "$comment"
    echo >> "$comment"
  fi
done <<< "$tests"

if [ $n -eq 0 ]; then
  echo "No \`@daily\` test ran: the changed specs have none, so their journeys are proven by the manual suite instead." >> "$comment"
fi
echo "Recorded $recorded of $n tests."
