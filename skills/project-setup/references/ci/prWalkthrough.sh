#!/usr/bin/env bash
# The PR walkthrough's steps that need no browser (pr-preview.yml):
#   prWalkthrough.sh specs <changed files>
#       Prints the changed E2E spec files, at most 5: paths under e2e/ or tests/e2e/ ending in .spec or .test
#       (.ts, .tsx, .js, .mjs). E2E_SPEC_PATTERN (an extended regex) replaces the default.
#   prWalkthrough.sh plan <changed files> <specs file> <out dir>
#       Decides, from the repository in the current folder, and prints: `walk` (record it), `migration` (the PR adds
#       a migration, which previews don't run: <out dir>/comment.md says so), or `none`, with the reason on stderr.
#       None when no spec changed, with no playwright.config at the root or no npm, pnpm, or yarn lockfile, or when
#       one is already recorded (WALKTHROUGH_RECORDED is set) and WALKTHROUGH_LABELS (comma-separated) has no
#       `walkthrough`. MIGRATIONS_PATTERN (an extended regex) names the migration folders.
#   prWalkthrough.sh comment <report.json> <out dir> <image base URL>
#       Reads Playwright's JSON report, turns each recorded test video into a GIF in <out dir> (ffmpeg: at most 30
#       seconds, 640 pixels wide, 6 frames a second) and writes <out dir>/comment.md, the PR comment that shows
#       them from <image base URL>, between walkthrough-start and walkthrough-end markers so the preview comment can
#       keep it when a later push records none. A test with no video is listed without one; with no report (the
#       install or the tests failed), the comment says so. SHA, when set, dates it.
set -uo pipefail

case "${1:-}" in
  specs)
    pattern="${E2E_SPEC_PATTERN:-(^|/)(e2e|tests/e2e)/.*\.(spec|test)\.(ts|tsx|js|mjs)$}"
    grep -E "$pattern" "${2:?Usage: prWalkthrough.sh specs <changed files>}" | head -5
    exit 0 ;;
  plan)
    changed="${2:?Usage: prWalkthrough.sh plan <changed files> <specs file> <out dir>}"
    specs="${3:?specs file}"
    out="${4:?out dir}"
    if [ ! -s "$specs" ]; then echo none; exit 0; fi
    if grep -qE "${MIGRATIONS_PATTERN:-(^|/)(drizzle|migrations)/}" "$changed"; then
      mkdir -p "$out"
      {
        echo "<!-- walkthrough-start -->"
        echo "### Walkthrough"
        echo
        echo "This PR adds a migration, and previews don't run migrations, so its journeys would fail on the preview's database. They are proven on staging after merge, through the manual suite, instead."
        echo "<!-- walkthrough-end -->"
      } > "$out/comment.md"
      echo migration
      exit 0
    fi
    config=""
    for candidate in playwright.config.ts playwright.config.mts playwright.config.js playwright.config.mjs; do
      if [ -f "$candidate" ]; then config="$candidate"; break; fi
    done
    if [ -z "$config" ]; then echo "No playwright.config at the repository root, so no walkthrough." >&2; echo none; exit 0; fi
    if [ ! -f package-lock.json ] && [ ! -f pnpm-lock.yaml ] && [ ! -f yarn.lock ]; then
      echo "No package-lock.json, pnpm-lock.yaml, or yarn.lock, so no walkthrough." >&2
      echo none
      exit 0
    fi
    case ",${WALKTHROUGH_LABELS:-}," in *,walkthrough,*) echo walk; exit 0 ;; esac
    if [ -n "${WALKTHROUGH_RECORDED:-}" ]; then
      echo "Walkthrough already recorded; add the walkthrough label to record it again." >&2
      echo none
      exit 0
    fi
    echo walk
    exit 0 ;;
  comment) ;;
  *) echo "Usage: prWalkthrough.sh specs <changed files> | plan <changed files> <specs file> <out dir> | comment <report.json> <out dir> <image base URL>" >&2; exit 2 ;;
esac

report="${2:?report.json}"
out="${3:?out dir}"
base="${4:?image base URL}"
mkdir -p "$out"
comment="$out/comment.md"

if [ ! -f "$report" ]; then
  {
    echo "<!-- walkthrough-start -->"
    echo "### Walkthrough${SHA:+ at \`${SHA:0:7}\`}"
    echo
    echo "Not recorded: the tests did not run against the preview (see this run's log). Add the \`walkthrough\` label to record it again."
    echo "<!-- walkthrough-end -->"
  } > "$comment"
  echo "No Playwright report: $report"
  exit 0
fi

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
  echo "<!-- walkthrough-start -->"
  echo "### Walkthrough${SHA:+ at \`${SHA:0:7}\`}"
  echo
  echo "The \`@daily\` tests of the specs this PR changes, run against its preview and recorded. They are the PR's own code, so this shows what its tests did, not an independent check."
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
echo "<!-- walkthrough-end -->" >> "$comment"
echo "Recorded $recorded of $n tests."
