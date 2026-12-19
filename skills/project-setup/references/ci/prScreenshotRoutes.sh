#!/usr/bin/env bash
# Prints the pages to screenshot for a PR, one route per line, at most 8: first the routes the PR lists under
# "## Screenshots" (a dynamic route needs a real example there), then the pages its changed files define
# (app/**/page.* and pages/**, without route groups; a dynamic page with no example is skipped).
# Usage: prScreenshotRoutes.sh <file listing the changed files> <file holding the PR body>
set -u
changed="${1:?changed files list}"
body="${2:?PR body file}"
max=8
route_re='^/[A-Za-z0-9/_.~%-]*(\?[A-Za-z0-9=&_.%-]*)?$'
item_re='^[[:space:]]*[-*][[:space:]]+(`(/[^`[:space:]]*)`|(/[^`[:space:]]*))([[:space:]]|$)'
seen=" "
count=0

emit() {
  local r="$1"
  [[ $r =~ $route_re ]] || return 0
  case "$seen" in *" $r "*) return 0 ;; esac
  [ $count -lt $max ] || return 0
  seen+="$r "
  count=$((count + 1))
  printf '%s\n' "$r"
}

# Routes listed in the PR body's "## Screenshots" section: "- /path" or "- `/path`", with an optional note after.
in_section=0
while IFS= read -r line || [ -n "$line" ]; do
  line="${line%$'\r'}"
  case "$line" in
    '## '*) if [ "${line#'## '}" = Screenshots ]; then in_section=1; else in_section=0; fi; continue ;;
  esac
  [ $in_section = 1 ] || continue
  # A route in backticks must close right after it; a bare one ends at a space or the end of the line.
  [[ $line =~ $item_re ]] || continue
  emit "${BASH_REMATCH[2]}${BASH_REMATCH[3]}"
done < "$body"

# Pages the changed files define.
while IFS= read -r f || [ -n "$f" ]; do
  route=""
  if [[ $f =~ ^(src/)?app/(.*/)?page\.(tsx|jsx|ts|js|mdx)$ ]]; then
    route="/${BASH_REMATCH[2]%/}"
  elif [[ $f =~ ^(src/)?pages/(.*)\.(tsx|jsx|ts|js|mdx)$ ]]; then
    route="/${BASH_REMATCH[2]}"
    case "$route" in /api/* | /_app | /_document | /_error | */_*) continue ;; esac
    route="${route%/index}"
    [ "$route" = /index ] && route=/
  else
    continue
  fi
  # Drop route groups "(shop)" and parallel slots "@modal"; skip a dynamic segment with no example.
  out=""
  IFS=/ read -ra segs <<< "$route"
  dynamic=0
  for s in ${segs[@]+"${segs[@]}"}; do
    case "$s" in '' | '('*')' | @*) continue ;; '['*']') dynamic=1 ;; esac
    out+="/$s"
  done
  [ $dynamic = 1 ] && continue
  emit "${out:-/}"
done < "$changed"
