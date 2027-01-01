#!/usr/bin/env bash
# guardrails: command guard for the writes permission rules can't express.
#  - main and develop are protected. Denied: `git commit`, `merge`, `rebase`, `cherry-pick`, `revert`, `am`,
#    a `pull` that can create a commit (only `--ff-only` passes), and a `reset` that moves the branch, while
#    either is checked out; `git rebase <upstream> main`; and `git push` to either (by name, via HEAD, a bare
#    push from them or to an upstream that is one of them, --all/--mirror). On any other branch these pass;
#    force pushes, remote-branch deletions and tag pushes ask.
#  - Creating and switching branches passes (`git switch [-c]`, `git checkout [-b] <branch>`, `git branch foo`).
#    git writes that can lose work or change shared refs/config ask: deleting, renaming or force-moving a
#    branch, discarding working-tree changes (`checkout -- <path>`, `switch --discard-changes`,
#    `restore <path>`, `reset --hard`), `git config k v`, `git stash`, `git remote add`,
#    `git config`/`git remote` (except in a scratch repository whose git folder is in a temp folder),
#    `git worktree add`/`remove` outside the allowed folders (inside them, such as a run's own worktree, they
#    pass, but -B and --force ask), `git fetch origin main:main`, `git submodule add/deinit/foreach`, `git clean`,
#    `gc`, `prune`, ... Creating and deleting local tags passes; pushing a tag asks (except by its bare name).
#  - Publishing, merging, and deploying ask: sudo, `gh pr merge`, approving reviews, releases, repository settings,
#    secrets, workflow runs, uninstalls, production Vercel commands, and terraform/cdk/sam deploys.
#  - Files may be deleted, moved or written inside the allowed folders: the project folder, /tmp,
#    /private/tmp (Claude's temp folders live there), $TMPDIR, the agents' working folders (~/.claude/projects,
#    plans, todos, ~/.codex/sessions, log), and any GUARD_EXTRA_ROOTS (colon-separated, set by the agent adapter).
#    Denied outright: /, system folders, $HOME itself, and the secrets folders (~/.ssh, ~/.aws, ~/.gnupg,
#    ~/.config/gh, Keychains), whose files can't be read either. This covers rm/rmdir/unlink, `git rm/mv`, mv, cp's destination, `> file`
#    redirections, tee, find -delete / -exec rm, `git clone`/`git init` targets, and (with --path) the agent's
#    own file-writing tools. Anything else asks: other paths, the project folder itself (find may start there
#    only with a -name/-path filter) or its .git, dot-globs (a path component that starts with "." and
#    holds a glob character, such as .*, .[!.]* or .env*), and paths the guard can't resolve (variables
#    other than $TMPDIR, one set once from mktemp in the same command, and one set once to a literal path in the
#    statements the command opens with, `$(...)`, braces, `~user`). A folder
#    that is / or contains $HOME is never an allowed folder.
#  - Quoted text is data (a commit message, a prompt, a PR comment), unless a shell runs it (`bash -c`, eval,
#    ssh, `$(...)` in double quotes).
#  - Inline code that deletes or moves files (python -c, node -e, a heredoc script) asks: its paths can't be
#    checked. curl and wget ask when they send data or write to a named file; `gh api` asks when it writes
#    (POST/PUT/PATCH/DELETE, fields, GraphQL mutations), since it can merge PRs or move branches on GitHub,
#    except a POST of PR feedback (reactions, review-thread replies, conversation comments, review requests).
#  - Env files (.env, .env.local, .env.production, prod.env, .envrc) hold secrets: reading, sourcing, copying or
#    sending one is denied (shell readers, `< .env`, cp, curl/gh uploads, inline code that opens one or calls
#    dotenv, and with --read the agent's own Read/Grep tools). .env.example and friends stay readable, and a
#    program that loads the file itself (`--env-file`) passes.
# Agent-agnostic core. Usage:
#   guard.sh "<shell command>" [cwd] [project-dir]     check a shell command
#   guard.sh --path <file> [cwd] [project-dir]         check a file an agent tool is about to write
#   guard.sh --read <file> [cwd] [project-dir]         check a file an agent tool is about to read
# project-dir defaults to cwd. Prints nothing when fine, else "<ask|deny>\t<reason>". Always exits 0.
# Agent adapters (adapters/<agent>/) translate their own hook payload to and from this contract.

path_mode=0
read_mode=0
if [ "${1:-}" = --path ]; then
  path_mode=1
  shift
elif [ "${1:-}" = --read ]; then
  read_mode=1
  shift
fi
cmd="${1:-}"
cwd="${2:-$PWD}"
project="${3:-$cwd}"

decision=""
reason=""
base_dir=""

# Records a decision. deny answers at once; the first ask is kept while a later segment may still deny.
decide() {
  if [ "$1" = deny ]; then
    printf 'deny\t%s\n' "$2"
    exit 0
  fi
  if [ -z "$decision" ]; then
    decision="$1"
    reason="$2"
  fi
}

protected_branch() { case "$1" in main | develop) return 0 ;; *) return 1 ;; esac; }

push_reason="git push to main/develop is blocked: they are protected (guardrails). Push a feature branch and open a PR instead."
outside_reason="outside the project folder and temp folders (or of the project root, .git, or a path the guard can't resolve) needs your approval (guardrails)"

# A shell or an interpreter that would run a heredoc's body. Kept in a variable for bash 3.2.
interpreter_re='^(sh|bash|zsh|dash|python[0-9.]*|node|nodejs|bun|deno|perl|ruby|php)$'

# True when a whole word of $1 names a shell or an interpreter (`bash`, `"bash"`, `/bin/sh`, `(python3`).
# A name inside a longer word, such as `Bash(node *)` in a quoted --allowedTools list, does not count.
names_interpreter() {
  local w
  local -a t
  read -ra t <<< "$1"
  for w in ${t[@]+"${t[@]}"}; do
    while [[ $w == [\(\|\&\;\\\"\']* ]]; do w="${w:1}"; done
    w="${w%%[\"\'\)]*}"
    w="${w##*/}"
    [[ $w =~ $interpreter_re ]] && return 0
  done
  return 1
}

# Drops heredoc bodies (commit messages, PR bodies): they are data, not commands. A heredoc fed to a shell
# or an interpreter is kept, since its body runs.
strip_heredocs() {
  local line t delim="" strip_tabs=0
  local re='(^|[^<])<<(-?)[[:space:]]*['"'"'"]?([A-Za-z_][A-Za-z0-9_]*)'
  while IFS= read -r line; do
    if [ -n "$delim" ]; then
      t="$line"
      [ $strip_tabs = 1 ] && t="${t#"${t%%[!$'\t']*}"}"
      [ "$t" = "$delim" ] && delim=""
      continue
    fi
    printf '%s\n' "$line"
    if [[ $line =~ $re ]]; then
      delim="${BASH_REMATCH[3]}"
      if [ -n "${BASH_REMATCH[2]}" ]; then strip_tabs=1; else strip_tabs=0; fi
      # The body runs only when the command taking the heredoc is an interpreter, or the heredoc is piped
      # into one (`cat <<EOF | bash`); an interpreter earlier in an && chain doesn't read it.
      local before="${line%%<<*}" after="${line#*<<}"
      before="${before##*&&}"
      before="${before##*;}"
      before="${before##*|}"
      names_interpreter "$before $after" && delim=""
    fi
  done <<< "$1"
}

# Quoted text is data (a prompt, a commit message, a PR comment, a note): the separators and spaces inside it
# become placeholders, so it stays one word of one segment and a `git push` it mentions never reads as a
# command. unmask puts them back. A quoted string a shell runs stays as it is: after -c (`bash -c`, `sh -lc`,
# `su -c`), --command or eval, in an ssh or watch segment, and a double-quoted string holding $( or a backtick.
mask_quotes() {
  local s="$1" out="" c i j n=${#1} q span word="" prev="" first="" code
  for ((i = 0; i < n; i++)); do
    c="${s:i:1}"
    case "$c" in
      \\) out+="$c${s:i+1:1}"; word+="$c${s:i+1:1}"; i=$((i + 1)); continue ;;
      \' | \")
        q="$c"
        j=$((i + 1))
        if [ "$q" = "'" ]; then
          while [ $j -lt $n ] && [ "${s:j:1}" != "'" ]; do j=$((j + 1)); done
        else
          while [ $j -lt $n ] && [ "${s:j:1}" != '"' ]; do
            [ "${s:j:1}" = '\' ] && j=$((j + 1))
            j=$((j + 1))
          done
        fi
        # An unterminated quote is left as code.
        if [ $j -ge $n ]; then out+="${s:i}"; break; fi
        span="${s:i+1:j-i-1}"
        code=0
        [ -z "$word" ] && case "$prev" in -c | -[A-Za-z]*c | --command | eval) code=1 ;; esac
        [ "$word" = --command= ] && code=1
        case "${first##*/}" in ssh | watch | eval) code=1 ;; esac
        [ "$q" = '"' ] && case "$span" in *'$('* | *'`'*) code=1 ;; esac
        if [ $code = 0 ]; then
          span="${span// /$'\001'}"
          span="${span//$'\t'/$'\002'}"
          span="${span//$'\n'/$'\003'}"
          span="${span//;/$'\004'}"
          span="${span//|/$'\005'}"
          span="${span//&/$'\006'}"
          span="${span//(/$'\016'}"
          span="${span//)/$'\017'}"
          span="${span//</$'\020'}"
          span="${span//>/$'\021'}"
          span="${span//\`/$'\022'}"
        fi
        out+="$q$span$q"
        word+="$q$span$q"
        i=$j
        continue ;;
      ' ' | $'\t')
        if [ -n "$word" ]; then
          prev="$word"
          [ -n "$first" ] || first="$word"
        fi
        word="" ;;
      ';' | '|' | '&' | $'\n' | '(' | ')' | '`') word=""; prev=""; first="" ;;
      *) word+="$c" ;;
    esac
    out+="$c"
  done
  printf '%s' "$out"
}

# Puts back what mask_quotes replaced in word $1, into $um.
unmask() {
  um="${1//$'\001'/ }"
  um="${um//$'\002'/$'\t'}"
  um="${um//$'\003'/$'\n'}"
  um="${um//$'\004'/;}"
  um="${um//$'\005'/|}"
  um="${um//$'\006'/&}"
  um="${um//$'\016'/(}"
  um="${um//$'\017'/)}"
  um="${um//$'\020'/<}"
  um="${um//$'\021'/>}"
  um="${um//$'\022'/\`}"
}

# Splits the command into simple-command segments, one per line.
command_segments() {
  local s nl=$'\n'
  s="$(strip_heredocs "$1")"
  s="$(mask_quotes "$s")"
  s="${s//&&/$nl}"
  s="${s//||/$nl}"
  s="${s//;/$nl}"
  s="${s//|/$nl}"
  s="${s//\$(/$nl}"
  s="${s//\`/$nl}"
  s="${s// & /$nl}"
  printf '%s\n' "$s"
}

# Splits one shell segment into unquoted words ($words), dropping redirections (`2>/dev/null`, `> out`).
split_words() {
  local -a t
  read -ra t <<< "$1"
  words=()
  local i=0 n=${#t[@]} w
  while [ $i -lt $n ]; do
    case "${t[$i]}" in
      '>' | '>>' | '<' | [0-9]'>' | [0-9]'>>') i=$((i + 2)); continue ;;
      *'>'* | '<'*) ;;
      *)
        w="${t[$i]//\"/}"
        w="${w//\'/}"
        # A ")" closing a subshell or $(...) is not part of the word: `$(git push origin main)` pushes main.
        # A quoted ")" is still masked here, so it stays.
        while [ "${w%)}" != "$w" ]; do w="${w%)}"; done
        unmask "$w"
        words+=("$um") ;;
    esac
    i=$((i + 1))
  done
}

# Resolves path $1 against directory $2 into an absolute path with no "." or ".." segments (lexically).
absolute_path() {
  set_absolute_path "$1" "$2"
  printf '%s' "$abs_path"
}

# absolute_path without a subshell, for checks that run on every argument: sets $abs_path.
set_absolute_path() {
  local p="$1" seg
  case "$p" in
    '~') p="$HOME" ;;
    '~/'*) p="$HOME/${p#\~/}" ;;
    /*) ;;
    *) p="$2/$p" ;;
  esac
  local -a segs
  local -a parts
  parts=()
  IFS=/ read -ra segs <<< "$p"
  for seg in "${segs[@]}"; do
    case "$seg" in
      '' | .) ;;
      ..) [ ${#parts[@]} -gt 0 ] && parts=("${parts[@]:0:$((${#parts[@]} - 1))}") ;;
      *) parts+=("$seg") ;;
    esac
  done
  if [ ${#parts[@]} -gt 0 ]; then printf -v abs_path '/%s' "${parts[@]}"; else abs_path=/; fi
}

# Resolves symlinked directories on the way to the absolute, normalized path $1. rm removes a symlink
# itself, not its target, unless the argument ends in "/" ($2 = 1), so only then is the last segment followed.
physical_path() {
  local p="$1" dir rest="" phys
  if [ "$2" = 1 ]; then
    dir="$p"
  else
    dir="${p%/*}"
    rest="/${p##*/}"
  fi
  [ -n "$dir" ] || dir=/
  while [ ! -d "$dir" ]; do
    rest="/${dir##*/}$rest"
    dir="${dir%/*}"
    [ -n "$dir" ] || dir=/
  done
  phys="$(cd -P "$dir" 2>/dev/null && pwd -P)" || return 1
  [ "$phys" = / ] && phys=""
  p="$phys$rest"
  printf '%s' "${p:-/}"
}

# The allowed folders, resolved once. A folder that is / or contains $HOME is dropped. ~/.claude/shell-snapshots
# is not one: Claude Code sources its files before every command, so a write there would run unchecked.
roots_ready=0
init_allowed_roots() {
  [ $roots_ready = 1 ] && return
  roots_ready=1
  allowed_roots=()
  local d home_dir
  local -a candidates extra
  home_dir="$(physical_path "$HOME" 1)"
  IFS=: read -ra extra <<< "${GUARD_EXTRA_ROOTS:-}"
  candidates=(/tmp /private/tmp "${TMPDIR:-}" "$project" "$home_dir/.claude/projects"
    "$home_dir/.claude/plans" "$home_dir/.claude/todos" "$home_dir/.codex/sessions" "$home_dir/.codex/log" "${extra[@]}")
  for d in "${candidates[@]}"; do
    [ -n "$d" ] || continue
    d="$(physical_path "$(absolute_path "$d" "$cwd")" 1)"
    [ "$d" = / ] && continue
    case "$home_dir/" in "$d"/*) continue ;; esac
    allowed_roots+=("$d")
  done
}

# A dot-glob: one path component that starts with "." and holds *, ? or [. Kept in a variable because
# bash 3.2 (macOS) misparses this regex inline.
dot_glob_re='/\.[^/]*[[*?]'

# True when mktemp's arguments ($1) put its file in a temp folder: none, -d/-q/-u, -t <prefix>, or a template
# under $TMPDIR, /tmp or /private/tmp. A bare template is relative to the current folder, so it doesn't count.
temp_template_ok() {
  local -a t
  read -ra t <<< "$1"
  local i=0 n=${#t[@]} w
  while [ $i -lt $n ]; do
    w="${t[$i]//[\"\']/}"
    case "$w" in
      -d | -q | -u | -dq | -qd | --directory | --quiet | --dry-run) ;;
      -t) i=$((i + 1)); case "${t[$i]:-}" in */*) return 1 ;; esac ;;
      '$TMPDIR/'* | '${TMPDIR}/'* | /tmp/* | /private/tmp/*) case "$w" in *..*) return 1 ;; esac ;;
      *) return 1 ;;
    esac
    i=$((i + 1))
  done
}

# $TMPDIR, ${TMPDIR} and ${TMPDIR:-...} stand for the temp folder unless the command sets TMPDIR itself. A
# variable assigned exactly once from `$(mktemp ...)` that lands in a temp folder stands for a temp path.
temp_vars_ready=0
init_temp_vars() {
  [ $temp_vars_ready = 1 ] && return
  temp_vars_ready=1
  temp_vars=" "
  local rest="${cmd//\$TMPDIR/}"
  rest="${rest//\$\{TMPDIR/}"
  tmpdir_ok=0
  [ -n "${TMPDIR:-}" ] && [[ $rest != *TMPDIR* ]] && tmpdir_ok=1
  local re='(^|[[:space:];&|(])([A-Za-z_][A-Za-z0-9_]*)="?\$\(mktemp([^)]*)\)' s="$cmd" name count r
  while [[ $s =~ $re ]]; do
    name="${BASH_REMATCH[2]}"
    s="${s#*"${BASH_REMATCH[0]}"}"
    temp_template_ok "${BASH_REMATCH[3]}" || continue
    # Assigned more than once, or by `read`/`for`, it could hold anything.
    count=0
    r="$cmd"
    local assign_re="(^|[^A-Za-z0-9_])${name}=" loop_re="(^|[[:space:];&|(])(read|for)[[:space:]][^;&|]*[[:space:]]${name}([[:space:];]|$)"
    while [[ $r =~ $assign_re ]]; do
      count=$((count + 1))
      r="${r#*"${BASH_REMATCH[0]}"}"
    done
    [ $count = 1 ] || continue
    [[ $cmd =~ $loop_re ]] && continue
    temp_vars+="$name "
  done
  init_literal_vars
}

# A variable set to a literal path in the statements the command opens with (`set -e; R=/tmp/run; rm -rf $R`)
# stands for that path: nothing before it can use it, nothing can skip it, and it is not in a subshell. It must be
# assigned only there, never unset, read, or looped over, and the command must not eval or source anything.
init_literal_vars() {
  lit_names=()
  lit_values=()
  local nl=$'\n' lead="$cmd" name value
  local set_re="^[[:space:]]*set([[:space:]]+[-+]?[A-Za-z]+)+[[:space:]]*(;|&&|${nl})"
  local asg_re="^[[:space:]]*(export[[:space:]]+)?([A-Za-z_][A-Za-z0-9_]*)=([\"']?)([A-Za-z0-9._/~@%+:,-]+)([\"']?)[[:space:]]*(;|&&|${nl})"
  local any_re="(^|[[:space:];&|(])(eval|source|\.)[[:space:]]"
  [[ $cmd =~ $any_re ]] && return
  while :; do
    if [[ $lead =~ $set_re ]]; then
      lead="${lead:${#BASH_REMATCH[0]}}"
    elif [[ $lead =~ $asg_re ]]; then
      lead="${lead:${#BASH_REMATCH[0]}}"
      name="${BASH_REMATCH[2]}"
      value="${BASH_REMATCH[4]}"
      [ "${BASH_REMATCH[3]}" = "${BASH_REMATCH[5]}" ] || break
      # A quoted ~ is not expanded, so it is not the home folder.
      [ -n "${BASH_REMATCH[3]}" ] && [ "${value#\~}" != "$value" ] && continue
      literal_var_once "$name" || continue
      lit_names+=("$name")
      lit_values+=("$value")
    else
      break
    fi
  done
}

# True when the command assigns $1 exactly once and never unsets, reads, loops over, or defaults it.
literal_var_once() {
  local name="$1" r="$cmd" count=0
  local assign_re="(^|[^A-Za-z0-9_])${name}\\+?="
  local other_re="(^|[[:space:];&|(])(unset|read|mapfile|readarray|getopts|for|select|declare|local|typeset)([[:space:]]+[^;&|]*)?[[:space:]]${name}([[:space:];&|=]|$)|-v[[:space:]]+${name}([^A-Za-z0-9_]|$)|\\$\\{${name}:?[=?]"
  while [[ $r =~ $assign_re ]]; do
    count=$((count + 1))
    r="${r#*"${BASH_REMATCH[0]}"}"
  done
  [ $count = 1 ] || return 1
  [[ $cmd =~ $other_re ]] && return 1
  return 0
}

# Sets $tp to the path word $1 with a temp or literal variable replaced (see init_temp_vars); fails for anything
# else.
expand_temp_path() {
  local a="$1" v rest
  tp_kind=""
  tp=""
  case "$a" in '$'[A-Za-z_]* | '${'[A-Za-z_]*) ;; *) return 1 ;; esac
  init_temp_vars
  case "$a" in
    '${'*'}'*) v="${a#\$\{}"; v="${v%%\}*}"; rest="${a#*\}}" ;;
    *) v="${a#\$}"; v="${v%%[!A-Za-z0-9_]*}"; rest="${a#\$"$v"}" ;;
  esac
  case "$rest" in '' | /*) ;; *) return 1 ;; esac
  local i
  case "$v" in
    TMPDIR | TMPDIR:-*) [ $tmpdir_ok = 1 ] || return 1; tp="${TMPDIR%/}$rest"; tp_kind=tmpdir ;;
    *)
      for ((i = 0; i < ${#lit_names[@]}; i++)); do
        if [ "${lit_names[$i]}" = "$v" ]; then
          tp="${lit_values[$i]}$rest"; tp_kind=literal
          break
        fi
      done
      if [ -z "$tp" ]; then
        case "$temp_vars" in *" $v "*) ;; *) return 1 ;; esac
        tp="/tmp/guard-mktemp-$v$rest"; tp_kind=mktemp
      fi ;;
  esac
  case "$tp" in *'$'* | *'`'*) tp=""; return 1 ;; esac
}

# True when path word $1 resolves inside an allowed folder and is not .git, a dot-glob, or unresolvable.
# $2 = 1 also accepts an allowed folder itself. Relative paths resolve against $base_dir, else $eff_dir.
path_allowed() {
  local a="$1" allow_root="${2:-0}" base="${base_dir:-$eff_dir}" p follow=0 root
  expand_temp_path "$a" && a="$tp"
  case "$a" in *'$'* | *'`'* | *'{'* | '~'[!/]*) return 1 ;; esac
  case "$a" in /* | '~' | '~/'*) ;; *) [ -n "$base" ] || return 1 ;; esac
  p="$(absolute_path "$a" "$base")"
  case "$p/" in */.git/*) return 1 ;; esac
  # The dot and the glob character must be in the same component: `.claude/worktrees/x/app/[slug]` is not one.
  [[ "$p" =~ $dot_glob_re ]] && return 1
  case "$a" in */ | . | .. | */. | */..) follow=1 ;; esac
  # A folder acted on as a whole (find's start, git init's target) is followed like "dir/".
  [ "$allow_root" = 1 ] && follow=1
  p="$(physical_path "$p" $follow)" || return 1
  init_allowed_roots
  for root in "${allowed_roots[@]}"; do
    case "$p" in "$root"/?*) return 0 ;; esac
    [ "$allow_root" = 1 ] && [ "$p" = "$root" ] && return 0
  done
  return 1
}

# The blocklist, resolved once. blocked_trees are off limits with everything inside them; blocked_exact are
# off limits only as a whole, so a file inside one (~/Library/Caches/x) is still an ordinary path.
blocked_ready=0
init_blocked() {
  [ $blocked_ready = 1 ] && return
  blocked_ready=1
  local home_dir
  home_dir="$(physical_path "$HOME" 1)"
  blocked_trees=("$home_dir/.ssh" "$home_dir/.aws" "$home_dir/.gnupg" "$home_dir/.config/gh"
    "$home_dir/Library/Keychains" /etc /private/etc /usr /bin /sbin /lib /opt /System)
  blocked_exact=(/ "$home_dir" /Users /home /private /tmp /private/tmp /var /private/var /Library /Applications)
}

blocked_reason="is on the guardrails blocklist (/, a system folder, \$HOME itself, ~/.ssh, ~/.aws, ~/.gnupg, ~/.config/gh, or a Keychains folder), so it is not something to approve. Name a path inside the project folder or a temp folder instead."

# True when path word $1 is on the blocklist: deleting or writing it is never what was meant, so it is denied
# rather than asked. $2 = tree checks only the folders that are off limits with their contents, for a
# destination that is written into rather than destroyed (`mv notes.md ~/Documents` moves a file into the
# folder; `cp key.pub ~/.ssh/authorized_keys` still plants a file among the secrets). Unresolvable paths and
# dot-globs are not blocked here: path_allowed already asks about them.
path_blocked() {
  local a="$1" mode="${2:-all}" base="${base_dir:-$eff_dir}" p parent b t rest follow=0
  # A literal variable's value only. A mktemp variable's stand-in path is shallower than the real one, and
  # $TMPDIR's depth differs per platform (/tmp on Linux, /var/folders/... on macOS), so `..` from either would
  # land somewhere else and could widen the blocklist by accident. Those keep asking, as path_allowed decides.
  expand_temp_path "$a" && [ "$tp_kind" = literal ] && a="$tp"
  a="${a//\$\{HOME\}/$HOME}"
  a="${a//\$HOME/$HOME}"
  case "$a" in *'$'* | *'`'* | *'{'* | '~'[!/]*) return 1 ;; esac
  case "$a" in /* | '~' | '~/'*) ;; *) [ -n "$base" ] || return 1 ;; esac
  p="$(absolute_path "$a" "$base")"
  init_blocked
  # A glob standing for everything directly inside a blocked folder: `rm -rf ~/*`, `rm -rf /*`.
  parent="${p%/*}"
  [ -n "$parent" ] || parent=/
  b="${p##*/}"
  # Folder names compare without case: macOS file systems ignore it, so ~/.SSH is ~/.ssh.
  shopt -s nocasematch
  case "$b" in
    *[\*\?\[]*)
      # In a folder blocked only as a whole (/tmp), only a glob standing for everything in it (`*`, `.*`, `*.*`)
      # counts; `rm -rf /tmp/playwright-*` is ordinary cleanup.
      rest="${b//\[*\]/}"
      rest="${rest//[\*\?.]/}"
      if [ "$mode" = all ] && [ -z "$rest" ]; then
        for t in "${blocked_exact[@]}"; do case "$parent" in "$t") shopt -u nocasematch; return 0 ;; esac; done
      fi
      for t in "${blocked_trees[@]}"; do case "$parent/" in "$t"/*) shopt -u nocasematch; return 0 ;; esac; done ;;
  esac
  shopt -u nocasematch
  case "$a" in */ | . | .. | */. | */..) follow=1 ;; esac
  [ "$mode" = root ] && follow=1
  p="$(physical_path "$p" $follow)" || return 1
  shopt -s nocasematch
  if [ "$mode" != tree ]; then
    for t in "${blocked_exact[@]}"; do case "$p" in "$t") shopt -u nocasematch; return 0 ;; esac; done
  fi
  for t in "${blocked_trees[@]}"; do case "$p/" in "$t"/*) shopt -u nocasematch; return 0 ;; esac; done
  shopt -u nocasematch
  return 1
}

# ln and install write their last path (a link, a copy), and truncate writes every path it names: denied in a
# folder that is off limits with its contents, asked outside the allowed folders. ln's targets are only named.
write_into_check() {
  local a opts=1 skip=0 target="" want_target=0 prog="${w##*/}"
  local -a paths
  paths=()
  for a in "${words[@]:1}"; do
    if [ $want_target = 1 ]; then want_target=0; target="$a"; continue; fi
    if [ $skip = 1 ]; then skip=0; continue; fi
    if [ $opts = 1 ]; then
      case "$prog:$a" in
        *:--) opts=0; continue ;;
        ln:-t | install:-t | ln:--target-directory | install:--target-directory) want_target=1; continue ;;
        ln:--target-directory=* | install:--target-directory=*) target="${a#*=}"; continue ;;
        ln:-t?* | install:-t?*) target="${a#-t}"; continue ;;
        truncate:-s | truncate:-r | truncate:--size | truncate:--reference | install:-m | install:-o | install:-g | install:-S | install:--mode | install:--owner | install:--group | install:--suffix | ln:-S | ln:--suffix) skip=1; continue ;;
        *:-*) continue ;;
      esac
    fi
    paths+=("$a")
  done
  # With -t, every path is a source and the folder it names is written into.
  if [ -n "$target" ]; then
    paths=("$target")
  else
    [ ${#paths[@]} -ge 1 ] || return
    [ "$prog" = truncate ] || paths=("${paths[$((${#paths[@]} - 1))]}")
  fi
  for a in "${paths[@]}"; do
    path_blocked "$a" tree && { decide deny "$prog of $a is blocked: it $blocked_reason"; return; }
  done
  for a in "${paths[@]}"; do
    if ! path_allowed "$a"; then
      decide ask "$prog writing files $outside_reason: $a"
      return
    fi
  done
}

# Asks unless every path rm, rmdir or unlink names is allowed.
rm_check() {
  split_words "$1"
  local i=0 n=${#words[@]} a w opts=1 paths=0
  # Find the command word: skip VAR=value, wrappers (sudo, xargs, env, ...) with their flags, and keywords.
  while [ $i -lt $n ]; do
    w="${words[$i]#\(}"
    case "$w" in
      *=*) i=$((i + 1)) ;;
      sudo | xargs | env | command | nohup | time | exec) i=$((i + 1))
        while [ $i -lt $n ] && [ "${words[$i]#-}" != "${words[$i]}" ]; do i=$((i + 1)); done ;;
      '' | '{' | '!' | if | then | else | elif | do | while | until) i=$((i + 1)) ;;
      *) break ;;
    esac
  done
  [ $i -lt $n ] || return
  w="${words[$i]#\(}"
  w="${w#\\}"
  case "$w" in rm | rmdir | unlink | */rm | */rmdir | */unlink) ;; *) return ;; esac
  for a in "${words[@]:$((i + 1))}"; do
    if [ $opts = 1 ]; then
      case "$a" in --) opts=0; continue ;; -*) continue ;; esac
    fi
    a="${a%\)}"
    if path_blocked "$a"; then
      decide deny "rm of $a is blocked: it $blocked_reason"
      return
    fi
    if ! path_allowed "$a"; then
      decide ask "rm $outside_reason: $a"
      return
    fi
    paths=$((paths + 1))
  done
  [ $paths -gt 0 ] || decide ask "rm with no path the guard can check (e.g. xargs rm) needs your approval (guardrails)."
}

# mv moves every path it names, so all must be allowed; cp only writes its destination (the last path).
move_copy_check() {
  split_words "$1"
  local w="${words[0]#\\}" a opts=1
  local -a paths
  paths=()
  case "$w" in mv | cp | */mv | */cp) ;; ln | install | truncate | */ln | */install | */truncate) write_into_check; return ;; *) return ;; esac
  for a in "${words[@]:1}"; do
    if [ $opts = 1 ]; then
      case "$a" in --) opts=0; continue ;; -*) continue ;; esac
    fi
    paths+=("$a")
  done
  [ ${#paths[@]} -ge 2 ] || return
  local last=$((${#paths[@]} - 1)) j
  for ((j = 0; j <= last; j++)); do
    a="${paths[$j]}"
    # The last path is the destination, written into; mv destroys its sources, cp reads them, and copying
    # one out of a secrets folder is how a key leaves it.
    if [ $j = $last ]; then
      path_blocked "$a" tree && { decide deny "${w##*/} of $a is blocked: it $blocked_reason"; return; }
    elif [ "${w##*/}" = cp ]; then
      # A copy reads its sources: copying out of a system folder is fine, out of a secrets folder it is a read.
      secret_path "$a" && { decide deny "$secret_reason"; return; }
    else
      path_blocked "$a" && { decide deny "${w##*/} of $a is blocked: it $blocked_reason"; return; }
    fi
  done
  case "${w##*/}" in cp) paths=("${paths[$((${#paths[@]} - 1))]}") ;; esac
  for a in "${paths[@]}"; do
    if ! path_allowed "$a"; then
      decide ask "${w##*/} moving or overwriting files $outside_reason: $a"
      return
    fi
  done
}

# Redirections and tee write files: `> file`, `2>> log`, `&> out`, `tee [-a] file`.
write_target_ok() { case "$1" in /dev/null | /dev/stdout | /dev/stderr | /dev/tty | /dev/fd/* | '&'* | '') return 0 ;; esac; path_allowed "$1"; }
redirect_check() {
  local -a t
  read -ra t <<< "$1"
  local i=0 n=${#t[@]} tok target a
  while [ $i -lt $n ]; do
    tok="${t[$i]}"
    target=""
    case "$tok" in
      '>' | '>>' | '>|' | [0-9]'>' | [0-9]'>>' | '&>' | '&>>') i=$((i + 1)); target="${t[$i]:-}" ;;
      *'>&'*) ;;
      '>'?* | [0-9]'>'?* | '&>'?*) target="${tok#*>}"; target="${target#>}"; target="${target#|}" ;;
    esac
    i=$((i + 1))
    target="${target//\"/}"
    target="${target//\'/}"
    # A ")" closing a subshell or $(...) is not part of the target: `$(cmd 2>/dev/null)` writes to /dev/null.
    # A quoted ")" is still masked here, so it stays.
    while [ "${target%)}" != "$target" ]; do target="${target%)}"; done
    unmask "$target"
    target="$um"
    case "$target" in /dev/* | '&'* | '') ;; *)
      path_blocked "$target" tree && { decide deny "Writing to $target is blocked: it $blocked_reason"; return; } ;;
    esac
    if ! write_target_ok "$target"; then
      decide ask "Writing to a file $outside_reason: $target"
      return
    fi
  done
  split_words "$1"
  [ "${words[0]}" = tee ] || return
  for a in "${words[@]:1}"; do
    case "$a" in -*) continue ;; esac
    if path_blocked "$a" tree; then
      decide deny "tee writing to $a is blocked: it $blocked_reason"
      return
    fi
    if ! write_target_ok "$a"; then
      decide ask "tee writing to a file $outside_reason: $a"
      return
    fi
  done
}

# find -delete / -exec rm deletes under each start path: it must be inside an allowed folder, or the folder
# itself when a -name/-path/-regex filter narrows what is deleted.
find_check() {
  split_words "$1"
  [ "${words[0]}" = find ] || return
  local i=1 n=${#words[@]} a prev="" deletes=0 filtered=0
  local -a starts
  starts=()
  while [ $i -lt $n ]; do
    case "${words[$i]}" in
      -f) starts+=("${words[$((i + 1))]}"); i=$((i + 2)) ;;
      -[HLPEXdsx]) i=$((i + 1)) ;;
      *) break ;;
    esac
  done
  while [ $i -lt $n ]; do
    case "${words[$i]}" in -* | '(' | '!' | '\(' | '\!') break ;; esac
    starts+=("${words[$i]}")
    i=$((i + 1))
  done
  for a in "${words[@]:$i}"; do
    case "$a" in
      -delete) deletes=1 ;;
      -name | -iname | -path | -ipath | -wholename | -iwholename | -regex | -iregex) filtered=1 ;;
    esac
    case "$prev" in -exec | -execdir | -ok | -okdir) case "${a##*/}" in rm | rmdir | unlink | shred) deletes=1 ;; esac ;; esac
    prev="$a"
  done
  [ $deletes = 1 ] || return
  [ ${#starts[@]} -gt 0 ] || starts=(.)
  for a in "${starts[@]}"; do
    if ! path_allowed "$a" $filtered; then
      decide ask "find deleting files $outside_reason (find may start at the project folder only with a -name/-path filter): $a"
      return
    fi
  done
}

# Inline code (python -c, node -e, a heredoc script) is opaque to the path checks, so deleting or moving
# files from it asks. Checked on the whole command (the code itself may contain ";"), minus data heredocs.
inline_code_check() {
  local code
  code="$(strip_heredocs "$cmd")"
  local interp='(^|[[:space:];&|(])(python[0-9.]*|node|nodejs|bun|deno|perl|ruby|php)([[:space:]]|$)'
  local inline='(^|[[:space:]])(-c|-e|-p|-r|--eval|--print|eval|-)([[:space:]]|$)|<<'
  local deletes='os\.(remove|unlink|rmdir|removedirs|rename|replace)|shutil\.(rmtree|move)|\.(unlink|rmdir|rmtree|rename)\(|(fs|fsp|promises)\.(rm|rmdir|unlink|rename)\(|(rm|rmdir|unlink|rename)Sync|Deno\.remove|FileUtils\.(rm|remove|mv)|File\.delete|unlink[[:space:]]*[($]'
  local shell_rm="[\"'(,[][[:space:]]*rm[[:space:]\"']"
  [[ $code =~ $interp ]] || return
  [[ $code =~ $inline ]] || return
  if [[ $code =~ $deletes ]] || [[ $code =~ $shell_rm ]]; then
    decide ask "Inline code (python -c, node -e, a heredoc script, ...) that deletes or moves files needs your approval (guardrails): the guard can't check its paths. Use rm or mv so it can."
  fi
}

# gh api writes (POST/PUT/PATCH/DELETE, fields, GraphQL mutations) can merge PRs or move branches on GitHub.
gh_api_check() {
  split_words "$1"
  [ "${words[0]}" = gh ] && [ "${words[1]}" = api ] || return
  local a i=2 n=${#words[@]} method="" data=0 endpoint=""
  local gh_reason="gh api calls that write (POST/PUT/PATCH/DELETE, fields, GraphQL mutations) need your approval (guardrails): they can merge PRs or move main/develop on GitHub."
  while [ $i -lt $n ]; do
    a="${words[$i]}"
    case "$a" in
      -X | --method) i=$((i + 1)); method="${words[$i]}" ;;
      --method=*) method="${a#--method=}" ;;
      -X?*) method="${a#-X}" ;;
      -f | -F | --field | --raw-field | --input) data=1; i=$((i + 1)) ;;
      --field=* | --raw-field=* | --input=* | -f?* | -F?*) data=1 ;;
      -H | --header | -q | --jq | -t | --template | --hostname | --cache | -p | --preview) i=$((i + 1)) ;;
      -*) ;;
      *) [ -n "$endpoint" ] || endpoint="$a" ;;
    esac
    i=$((i + 1))
  done
  if [ "$endpoint" = graphql ]; then
    case "$cmd" in *mutation*) decide ask "$gh_reason" ;; esac
    return
  fi
  method="$(printf '%s' "$method" | tr '[:lower:]' '[:upper:]')"
  # Feedback on a pull request passes without asking, so an unattended agent can acknowledge and report:
  # reactions, replies in review threads, conversation comments (what `gh pr comment` does), and asking for
  # review again. Only a POST to exactly these endpoints; editing, deleting, reviewing, or merging still asks.
  local feedback='^/?repos/[^/]+/[^/]+/(pulls/comments/[0-9]+/reactions|issues/comments/[0-9]+/reactions|issues/[0-9]+/reactions|pulls/[0-9]+/comments/[0-9]+/replies|issues/[0-9]+/comments|pulls/[0-9]+/requested_reviewers)$'
  if { [ "$method" = POST ] || { [ -z "$method" ] && [ $data = 1 ]; }; } && [[ $endpoint =~ $feedback ]]; then
    return
  fi
  case "$method" in
    GET | HEAD) ;;
    '') [ $data = 1 ] && decide ask "$gh_reason" ;;
    *) decide ask "$gh_reason" ;;
  esac
}

# Follows `cd`/`pushd` so later relative paths resolve where they run; $eff_dir is empty when unknown.
track_cd() {
  split_words "$1"
  local w="${words[0]#\(}" d i=1
  case "$w" in cd | pushd) ;; *) return ;; esac
  case "${words[1]}" in -P | -L) i=2 ;; esac
  d="${words[$i]:-$HOME}"
  d="${d%\)}"
  expand_temp_path "$d" && d="$tp"
  case "$d" in
    - | *'$'* | *'`'* | *'*'* | *'?'* | '~'[!/]*) eff_dir="" ;;
    /* | '~' | '~/'*) eff_dir="$(absolute_path "$d" /)" ;;
    *) [ -n "$eff_dir" ] && eff_dir="$(absolute_path "$d" "$eff_dir")" ;;
  esac
}

# Sets $sub (git subcommand), $args, and $git_c (the -C directory) when the segment runs git.
parse_git() {
  split_words "$1"
  local i=0 n=${#words[@]}
  git_c=""
  while [ $i -lt $n ] && [ "${words[$i]}" != git ]; do i=$((i + 1)); done
  [ $i -lt $n ] || return 1
  i=$((i + 1))
  # Skip git's global options (`git -C dir --no-pager branch`).
  while [ $i -lt $n ]; do
    case "${words[$i]}" in
      -C) git_c="${words[$((i + 1))]}"; i=$((i + 2)) ;;
      -c | --git-dir | --work-tree | --namespace) i=$((i + 2)) ;;
      -*) i=$((i + 1)) ;;
      *) break ;;
    esac
  done
  [ $i -lt $n ] || return 1
  sub="${words[$i]}"
  args=("${words[@]:$((i + 1))}")
}

# Prints the directory of the repository the parsed git segment acts on; nothing when unknown.
repo_dir() {
  if [ -z "$git_c" ]; then
    printf '%s' "$eff_dir"
    return
  fi
  case "$git_c" in
    *'$'* | *'`'*) ;;
    /* | '~' | '~/'*) absolute_path "$git_c" / ;;
    *) [ -n "$eff_dir" ] && absolute_path "$git_c" "$eff_dir" ;;
  esac
}

current_branch() { git -C "$1" symbolic-ref --short -q HEAD 2>/dev/null; }

# Sets $branch to the checked-out branch of the parsed git segment's repository; asks (returns 1) when the
# repository can't be resolved.
resolve_branch() {
  local dir
  dir="$(repo_dir)"
  if [ -z "$dir" ]; then
    decide ask "git $sub in a repository the guard can't resolve needs your approval (guardrails): main/develop are protected."
    return 1
  fi
  branch="$(current_branch "$dir")"
}

# commit, merge, cherry-pick, revert, am add commits to the checked-out branch: denied on main/develop.
branch_commit_check() {
  local a branch
  for a in "${args[@]}"; do case "$a" in --abort | --quit) return ;; esac; done
  resolve_branch || return
  if protected_branch "$branch"; then
    decide deny "git $sub on $branch is blocked: main and develop are protected (guardrails). Switch to a feature branch first (git switch -c feat/<name>), run it there, and open a PR."
  fi
}

# rebase rewrites the checked-out branch, or <branch> in `git rebase <upstream> <branch>`.
rebase_check() {
  local a skip=0 n=0 target=""
  branch_commit_check
  for a in "${args[@]}"; do
    if [ $skip = 1 ]; then skip=0; continue; fi
    case "$a" in
      --onto | -s | --strategy | -X | --strategy-option | -x | --exec) skip=1 ;;
      -*) ;;
      *) n=$((n + 1)); [ $n = 2 ] && target="${a#refs/heads/}" ;;
    esac
  done
  if protected_branch "$target"; then
    decide deny "git rebase of $target is blocked: main and develop are protected (guardrails). Rebase a feature branch instead."
  fi
}

# pull merges into the checked-out branch. On main/develop only a fast-forward from its own remote branch
# passes, since it creates no commit.
pull_check() {
  local a branch ff_only=0 rebase=0 n=0 ref=""
  for a in "${args[@]}"; do
    case "$a" in
      --ff-only) ff_only=1 ;;
      --rebase* | -r) rebase=1 ;;
      --no-rebase) rebase=0 ;;
      -*) ;;
      *) n=$((n + 1)); [ $n = 2 ] && ref="${a#refs/heads/}" ;;
    esac
  done
  resolve_branch || return
  protected_branch "$branch" || return
  if [ $ff_only = 1 ] && [ $rebase = 0 ] && { [ -z "$ref" ] || [ "$ref" = "$branch" ]; }; then return; fi
  decide deny "git pull on $branch can create commits on a protected branch (guardrails). Use git pull --ff-only to sync it, or pull on a feature branch."
}

# reset --hard discards uncommitted work (asks). Otherwise a lone commit argument moves the branch (denied on
# main/develop); paths, or a tree-ish followed by paths, only unstage.
reset_check() {
  local a branch dir dashdash=0
  local -a positional
  positional=()
  for a in "${args[@]}"; do
    if [ $dashdash = 1 ]; then positional+=("$a"); continue; fi
    case "$a" in
      --hard)
        decide ask "git reset --hard discards uncommitted work and needs your approval (guardrails)."
        return ;;
      --) dashdash=1 ;;
      -*) ;;
      *) positional+=("$a") ;;
    esac
  done
  [ $dashdash = 0 ] && [ ${#positional[@]} -eq 1 ] || return
  case "${positional[0]}" in HEAD | @) return ;; esac
  resolve_branch || return
  protected_branch "$branch" || return
  dir="$(repo_dir)"
  if git -C "$dir" rev-parse -q --verify "${positional[0]}^{commit}" >/dev/null 2>&1; then
    decide deny "git reset on $branch moves a protected branch (guardrails). Do it on a feature branch."
  fi
}

# restore --staged only unstages; restoring the working tree discards uncommitted changes.
restore_check() {
  local a staged=0 worktree=0
  for a in "${args[@]}"; do
    case "$a" in
      --staged) staged=1 ;;
      --worktree) worktree=1 ;;
      --*) ;;
      -*)
        case "$a" in *S*) staged=1 ;; esac
        case "$a" in *W*) worktree=1 ;; esac ;;
    esac
  done
  if [ $staged = 0 ] || [ $worktree = 1 ]; then
    decide ask "git restore of working-tree files discards uncommitted changes and needs your approval (guardrails). git restore --staged (unstaging) passes."
  fi
}

# git rm / git mv: every path must be allowed (resolved from the repository); --cached touches only the index.
git_path_check() {
  local a opts=1 base_dir
  local -a paths
  paths=()
  for a in "${args[@]}"; do
    if [ $opts = 1 ]; then
      case "$a" in --) opts=0; continue ;; --cached) return ;; -*) continue ;; esac
    fi
    paths+=("$a")
  done
  base_dir="$(repo_dir)"
  if [ -z "$base_dir" ]; then
    decide ask "git $sub in a repository the guard can't resolve needs your approval (guardrails)."
    return
  fi
  for a in "${paths[@]}"; do
    if ! path_allowed "$a"; then
      decide ask "git $sub of a path $outside_reason: $a"
      return
    fi
  done
}

# git clone writes into <dest> (default: the repository name in the current folder).
clone_check() {
  local a skip=0 n=0 url="" dest="" base_dir
  for a in "${args[@]}"; do
    if [ $skip = 1 ]; then skip=0; continue; fi
    case "$a" in
      -b | --branch | -o | --origin | --depth | -c | --config | --reference | --reference-if-able | -u | \
        --upload-pack | --template | --separate-git-dir | -j | --jobs | --shallow-since | --shallow-exclude | \
        --filter | --bundle-uri) skip=1 ;;
      -*) ;;
      *) n=$((n + 1)); if [ $n = 1 ]; then url="$a"; else dest="$a"; fi ;;
    esac
  done
  [ -n "$url" ] || return
  if [ -z "$dest" ]; then
    dest="${url%/}"
    dest="${dest%.git}"
    dest="${dest##*/}"
    dest="${dest##*:}"
  fi
  base_dir="$(repo_dir)"
  path_allowed "$dest" || decide ask "git clone into a folder $outside_reason: $dest"
}

# git init writes into its folder (default: the current one), which may be the project folder itself.
init_check() {
  local a skip=0 target="" base_dir
  for a in "${args[@]}"; do
    if [ $skip = 1 ]; then skip=0; continue; fi
    case "$a" in
      -b | --initial-branch | --template | --separate-git-dir | --object-format | --ref-format) skip=1 ;;
      -*) ;;
      *) target="$a" ;;
    esac
  done
  base_dir="$(repo_dir)"
  path_allowed "${target:-.}" 1 || decide ask "git init in a folder $outside_reason: ${target:-.}"
}

commit_check() {
  local branch
  resolve_branch || return
  if protected_branch "$branch"; then
    decide deny "git commit on $branch is blocked: main and develop are protected (guardrails). Create a feature branch first (git switch -c feat/<name>), commit there, and open a PR."
  fi
}

push_check() {
  local a dir branch r src dst skip=0 remote_seen=0 force=0 delete=0 tags=0
  local -a refspecs
  refspecs=()
  for a in "${args[@]}"; do
    if [ $skip = 1 ]; then skip=0; continue; fi
    case "$a" in
      --all | --branches | --mirror)
        decide deny "git push $a pushes every branch, including the protected main/develop (guardrails). Push the feature branch by name."
        return ;;
      --delete) delete=1 ;;
      --force | --force-with-lease* | --force-if-includes) force=1 ;;
      --tags | --follow-tags) tags=1 ;;
      --push-option | --repo | --receive-pack | --exec) skip=1 ;;
      --*) ;;
      -*)
        case "$a" in *f*) force=1 ;; esac
        case "$a" in *d*) delete=1 ;; esac
        case "$a" in *o) skip=1 ;; esac ;;
      *) if [ $remote_seen = 0 ]; then remote_seen=1; else refspecs+=("$a"); fi ;;
    esac
  done
  dir="$(repo_dir)"
  [ -n "$dir" ] && branch="$(current_branch "$dir")"
  if [ ${#refspecs[@]} -eq 0 ]; then
    # Bare push: the current branch goes to its push destination (its upstream, or the same name).
    if [ -z "$dir" ]; then
      decide ask "git push from a repository the guard can't resolve needs your approval (guardrails): main/develop are protected."
      return
    fi
    dst="$(git -C "$dir" rev-parse --abbrev-ref --symbolic-full-name '@{push}' 2>/dev/null)"
    if protected_branch "$branch" || protected_branch "${dst#*/}"; then
      decide deny "$push_reason"
      return
    fi
  fi
  for r in "${refspecs[@]}"; do
    case "$r" in tag | refs/tags/* | +refs/tags/* | *:refs/tags/*) tags=1 ;; esac
    case "$r" in +*) force=1; r="${r#+}" ;; esac
    case "$r" in
      *:*) src="${r%%:*}"; dst="${r#*:}"; [ -n "$src" ] || delete=1 ;;
      *) dst="$r" ;;
    esac
    dst="${dst#refs/heads/}"
    case "$dst" in
      HEAD | @)
        if [ -z "$dir" ]; then
          decide ask "git push of HEAD from a repository the guard can't resolve needs your approval (guardrails): main/develop are protected."
          return
        fi
        dst="$branch" ;;
    esac
    if protected_branch "$dst"; then
      decide deny "$push_reason"
      return
    fi
  done
  [ $delete = 1 ] && decide ask "git push that deletes a remote branch needs your approval (guardrails)."
  [ $force = 1 ] && decide ask "A force push rewrites the remote branch's history and needs your approval (guardrails)."
  [ $tags = 1 ] && decide ask "Pushing tags publishes them (a tag can start a release or a deploy) and needs your approval (guardrails)."
}

# First non-flag argument (the subcommand of stash/remote/worktree/reflog/config/submodule).
first_positional() {
  local a
  for a in "${args[@]}"; do
    case "$a" in -*) ;; *) printf '%s' "$a"; return ;; esac
  done
}

# Listing and creating a new branch pass; deleting, renaming, copying, force-moving or re-tracking asks.
branch_writes() {
  local a
  for a in "${args[@]}"; do
    case "$a" in
      --delete | --move | --copy | --force | --set-upstream-to | --set-upstream-to=* | --unset-upstream | \
        --edit-description | --track | --track=* | --no-track | --create-reflog | --recurse-submodules)
        return 0 ;;
      --*) ;;
      -*) case "$a" in *[dDmMcCfut]*) return 0 ;; esac ;;
    esac
  done
  return 1
}

# Creating a branch (-b) or switching to an existing one passes; anything that can discard working-tree
# changes asks (paths, `--`, -f, -p, -m, --ours/--theirs, -B resetting an existing branch).
checkout_writes() {
  local a dir new=0
  local -a positional
  positional=()
  for a in "${args[@]}"; do
    case "$a" in
      --) return 0 ;;
      -b | --orphan) new=1 ;;
      -B | -f | --force | -p | --patch | --ours | --theirs | -m | --merge | --overlay | --pathspec-from-file* | --conflict*)
        return 0 ;;
      --*) ;;
      -*)
        case "$a" in *[Bfpm]*) return 0 ;; esac
        case "$a" in *b*) new=1 ;; esac ;;
      *) positional+=("$a") ;;
    esac
  done
  if [ $new = 1 ]; then
    [ ${#positional[@]} -le 2 ] && return 1
    return 0
  fi
  [ ${#positional[@]} -eq 0 ] && return 1
  [ ${#positional[@]} -eq 1 ] || return 0
  # One argument: a branch (local, or a remote one git would track), tag or commit switches; a path discards.
  dir="$(repo_dir)"
  [ -n "$dir" ] || return 0
  git -C "$dir" rev-parse -q --verify "${positional[0]}^{commit}" >/dev/null 2>&1 && return 1
  [ -n "$(git -C "$dir" for-each-ref --count=1 "refs/remotes/*/${positional[0]}" 2>/dev/null)" ] && return 1
  return 0
}

switch_writes() {
  local a
  for a in "${args[@]}"; do
    case "$a" in
      -C | --force-create | -f | --force | --discard-changes | -m | --merge) return 0 ;;
      --*) ;;
      -*) case "$a" in *[Cfm]*) return 0 ;; esac ;;
    esac
  done
  return 1
}

config_writes() {
  local a skip=0 positional=0
  for a in "${args[@]}"; do
    if [ $skip = 1 ]; then skip=0; continue; fi
    case "$a" in
      --unset | --unset-all | --add | --replace-all | --rename-section | --remove-section | -e | --edit) return 0 ;;
      --get* | -l | --list) return 1 ;;
      -f | --file | --blob | --type | --default | --comment) skip=1 ;;
      -*) ;;
      *)
        if [ $positional = 0 ]; then
          case "$a" in
            set | unset | rename-section | remove-section | edit) return 0 ;;
            get | list) return 1 ;;
          esac
        fi
        positional=$((positional + 1)) ;;
    esac
  done
  # `git config key` reads; `git config key value` writes.
  [ $positional -ge 2 ]
}

fetch_writes() {
  local a
  for a in "${args[@]}"; do
    case "$a" in
      --update-head-ok | -u) return 0 ;;
      *://* | *@*:*) ;; # URLs, not refspecs
      -*) ;;
      *:*) return 0 ;; # `main:main` writes a local branch
    esac
  done
  return 1
}

# True when the parsed git segment is a write the permission lists allow but that needs approval.
# `git worktree list` reads; `git worktree add` into an allowed folder only creates a checkout (and a new branch
# with -b), and `git worktree remove` of one there refuses to drop uncommitted changes, so both pass (a run's own
# worktree). -B (which resets an existing branch, main included), --force, moving, pruning, or a folder elsewhere
# asks.
worktree_writes() {
  local a i n=${#args[@]} path="" op base_dir
  op="$(first_positional)"
  case "$op" in
    list) return 1 ;;
    add | remove) ;;
    *) return 0 ;;
  esac
  for ((i = 1; i < n; i++)); do
    a="${args[$i]}"
    case "$a" in
      "$op") ;;
      -B | -f | --force | -f?* | -?*f) return 0 ;;
      -b | --reason) i=$((i + 1)) ;;
      -*) ;;
      *) [ -n "$path" ] || path="$a" ;;
    esac
  done
  base_dir="$(repo_dir)"
  [ -n "$path" ] && [ -n "$base_dir" ] && path_allowed "$path" && return 1
  return 0
}

# Sets $listed when the vercel arguments from word $1 on change a deployed environment or pull its secrets.
vercel_listed() {
  local i
  for ((i = $1; i < ${#words[@]}; i++)); do
    case "${words[$i]}" in
      --prod | --target=production | promote | rollback | redeploy | remove | rm | pull | alias) listed="vercel ${words[$i]} changes a deployed environment or pulls its secrets" ;;
      --target) [ "${words[$((i + 1))]:-}" = production ] && listed="vercel --target production deploys to production" ;;
      env) case "${words[$((i + 1))]:-}" in add | rm | remove | update | pull) listed="vercel env ${words[$((i + 1))]} changes or pulls a deployed environment's variables" ;; esac ;;
    esac
  done
}

# Commands that publish, merge, deploy, or destroy, which need a person whatever the agent. Claude Code's
# permission list and Codex's rules ask about them too; here they also reach Hermes, whose unattended runs
# (GUARD_ASK=deny) block them.
listed_ask_check() {
  split_words "$1"
  local k=0 n=${#words[@]} w1 w2 a
  # Wrappers and their flags: `env -i`, `nice -n 5`, `timeout 60`, `xargs -0`.
  while [ $k -lt $n ]; do
    case "${words[$k]}" in [A-Za-z_]*=*) k=$((k + 1)); continue ;; esac
    case "${words[$k]##*/}" in
      command | exec | nohup | time) k=$((k + 1)) ;;
      env | nice | xargs | timeout)
        a="${words[$k]##*/}"
        k=$((k + 1))
        while [ $k -lt $n ]; do
          case "$a:${words[$k]}" in
            env:-u | env:-C | nice:-n | xargs:-n | xargs:-I | xargs:-L | xargs:-P | xargs:-d | xargs:-E | xargs:-s | timeout:-s | timeout:-k) k=$((k + 2)) ;;
            *:-* | env:[A-Za-z_]*=*) k=$((k + 1)) ;;
            timeout:[0-9]*) k=$((k + 1)); break ;;
            *) break ;;
          esac
        done ;;
      *) break ;;
    esac
  done
  # A package runner runs the tool it names: `npx vercel`, `pnpm exec cdk`, `yarn dlx aws-cdk`.
  case "${words[$k]##*/}" in
    npx | pnpx | bunx) k=$((k + 1)) ;;
    npm)
      case "${words[$((k + 1))]:-}" in exec | x) k=$((k + 2)) ;; esac ;;
    pnpm | yarn | bun)
      case "${words[$((k + 1))]:-}" in
        exec | dlx | x) k=$((k + 2)) ;;
        cdk | aws-cdk | vercel | vercel@* | terraform | sam) k=$((k + 1)) ;;
      esac ;;
  esac
  while [ $k -lt $n ] && [ "${words[$k]#-}" != "${words[$k]}" ]; do k=$((k + 1)); done
  local prog="${words[$k]##*/}" listed=""
  prog="${prog%@*}"
  [ "$prog" = aws-cdk ] && prog=cdk
  # terraform and tofu take global flags before the subcommand (-chdir=infra).
  local i=$((k + 1))
  case "$prog" in terraform | tofu) while [ $i -lt $n ] && [ "${words[$i]#-}" != "${words[$i]}" ]; do i=$((i + 1)); done ;; esac
  w1="${words[$i]:-}"
  w2="${words[$((i + 1))]:-}"
  case "$prog $w1 $w2" in
    "sudo "*) listed="sudo runs a command as root" ;;
    "gh pr merge"*) listed="gh pr merge writes to the pull request's base branch" ;;
    "gh release "create* | "gh release "delete* | "gh release "edit* | "gh release "upload*) listed="gh release $w2 changes a published release" ;;
    "gh repo "delete* | "gh repo "edit* | "gh repo "archive* | "gh repo "rename* | "gh repo "transfer*) listed="gh repo $w2 changes the repository's settings" ;;
    "gh secret "set* | "gh secret "delete* | "gh secret "remove* | "gh variable "set* | "gh variable "delete*) listed="gh $w1 $w2 changes the repository's secrets or variables" ;;
    "gh workflow "run* | "gh workflow "enable* | "gh workflow "disable*) listed="gh workflow $w2 starts or switches a workflow" ;;
    "npm uninstall"* | "npm un "* | "npm rm "* | "npm r "* | "npm remove"* | "pnpm remove"* | "pnpm rm "* | "yarn remove"* | "pip uninstall"* | "pip3 uninstall"*) listed="$prog $w1 removes packages" ;;
    "terraform apply"* | "terraform destroy"* | "terraform import"* | "tofu apply"* | "tofu destroy"* | "tofu import"*) listed="$prog $w1 changes deployed infrastructure" ;;
    "cdk deploy"* | "cdk destroy"* | "sam deploy"* | "sam delete"*) listed="it changes deployed infrastructure" ;;
  esac
  if [ "$prog $w1" = "gh pr" ] && [ "$w2" = review ]; then
    for a in "${words[@]:$((i + 2))}"; do
      case "$a" in -a | --approve | -r | --request-changes) listed="an approving or blocking review counts toward branch protection" ;; esac
    done
  fi
  case "$prog" in vercel | vc) vercel_listed $((k + 1)) ;; esac
  [ -n "$listed" ] && decide ask "This needs your approval (guardrails): $listed."
  return 0
}

# The temp folders, resolved once: /tmp, /private/tmp, $TMPDIR, and the adapter's GUARD_EXTRA_ROOTS.
temp_roots_ready=0
init_temp_roots() {
  [ $temp_roots_ready = 1 ] && return
  temp_roots_ready=1
  temp_roots=()
  local d
  local -a extra
  IFS=: read -ra extra <<< "${GUARD_EXTRA_ROOTS:-}"
  for d in /tmp /private/tmp "${TMPDIR:-}" "${extra[@]}"; do
    [ -n "$d" ] || continue
    d="$(physical_path "$(absolute_path "$d" /)" 1)" || continue
    [ "$d" = / ] || temp_roots+=("$d")
  done
}

# True when physical path $1 is inside a temp folder.
in_temp_root() {
  local r
  init_temp_roots
  for r in "${temp_roots[@]}"; do case "$1" in "$r"/?*) return 0 ;; esac; done
  return 1
}

# True when the parsed `git config` or `git remote` writes a scratch repository: its git folder is inside a temp
# folder and is not the project's. A worktree of the project in /tmp shares the project's config, so it is not
# one; neither is --global, --system, or --file. A folder that is no repository yet (`git init x && cd x && git
# config ...` in one command) gets the repository that command creates there.
scratch_repo_write() {
  local a d e common proj
  case "$sub" in config | remote) ;; *) return 1 ;; esac
  for a in "${args[@]}"; do
    case "$a" in --global | --system | -f | --file | --file=* | --blob | --blob=*) return 1 ;; esac
  done
  d="$(repo_dir)"
  case "$d" in '' | *'$'* | *'`'*) return 1 ;; esac
  d="$(physical_path "$d" 1)" || return 1
  in_temp_root "$d" || return 1
  e="$d"
  while [ ! -d "$e" ]; do e="${e%/*}"; [ -n "$e" ] || e=/; done
  # Read-only, with the repository's own hooks and fsmonitor off: it may be anyone's.
  if common="$(cd "$e" && git -c core.fsmonitor=false -c core.hooksPath=/dev/null rev-parse --git-common-dir 2> /dev/null)"; then
    common="$(physical_path "$(absolute_path "$common" "$e")" 1)" || return 1
    in_temp_root "$common" || return 1
    proj="$(physical_path "$(absolute_path "$project" /)" 1)"
    case "$common/" in "$proj"/*) return 1 ;; esac
  fi
  return 0
}

git_writes() {
  case "$sub" in
    branch) branch_writes ;;
    checkout) checkout_writes ;;
    switch) switch_writes ;;
    config) config_writes ;;
    fetch) fetch_writes ;;
    stash) case "$(first_positional)" in list | show) return 1 ;; *) return 0 ;; esac ;;
    remote) case "$(first_positional)" in '' | get-url | show) return 1 ;; *) return 0 ;; esac ;;
    worktree) worktree_writes ;;
    reflog) case "$(first_positional)" in expire | delete | drop) return 0 ;; *) return 1 ;; esac ;;
    submodule) case "$(first_positional)" in '' | status | init | update | sync | summary) return 1 ;; *) return 0 ;; esac ;;
    *) return 1 ;;
  esac
}

# wget sending data, or writing to a file it names (`-qO- url` prints and stays allowed).
wget_writes() {
  split_words "$1"
  [ "${words[0]}" = wget ] || return 1
  local a next=0
  for a in "${words[@]:1}"; do
    if [ $next = 1 ]; then [ "$a" != - ] && return 0; next=0; continue; fi
    case "$a" in
      --post-data* | --post-file* | --body-data* | --body-file* | --method* | --recursive | --mirror) return 0 ;;
      --output-document=-) ;;
      --output-document=*) return 0 ;;
      --output-document) next=1 ;;
      --*) ;;
      -*O) case "$a" in *[rm]*) return 0 ;; esac; next=1 ;;
      -*O-) case "$a" in *[rm]*) return 0 ;; esac ;;
      -*O*) return 0 ;;
      -*[rm]*) return 0 ;;
    esac
  done
  return 1
}

method_writes() {
  case "$(printf '%s' "$1" | tr -d "'\"" | tr '[:lower:]' '[:upper:]')" in GET | HEAD | OPTIONS) return 1 ;; *) return 0 ;; esac
}
output_writes() { case "$1" in - | /dev/null) return 1 ;; *) return 0 ;; esac; }

# curl sending data (POST/PUT/DELETE, -d, -F, -T, --json, config file) or writing to a file it
# names. GETs, HEADs, `-o /dev/null`, `-O` (saves to the current dir) stay allowed.
curl_writes() {
  split_words "$1"
  [ "${words[0]}" = curl ] || return 1
  local a i=1 n=${#words[@]} rest ch val
  while [ $i -lt $n ]; do
    a="${words[$i]}"
    case "$a" in
      --data* | --form* | --json* | --upload-file* | --config* | --variable*) return 0 ;;
      --request=*) method_writes "${a#--request=}" && return 0 ;;
      --request) i=$((i + 1)); method_writes "${words[$i]}" && return 0 ;;
      --output=*) output_writes "${a#--output=}" && return 0 ;;
      --output) i=$((i + 1)); output_writes "${words[$i]}" && return 0 ;;
      --*) ;;
      -?*)
        # Short flags, possibly combined (`-sSX POST`, `-XPOST`, `-sSfo file`).
        rest="${a#-}"
        while [ -n "$rest" ]; do
          ch="${rest:0:1}"
          rest="${rest:1}"
          case "$ch" in
            d | F | T | K) return 0 ;;
            X | o)
              if [ -n "$rest" ]; then val="$rest"; else i=$((i + 1)); val="${words[$i]}"; fi
              if [ "$ch" = X ]; then method_writes "$val" && return 0; else output_writes "$val" && return 0; fi
              break ;;
            [AbcDeEHmruUwxyYzCPQt]) # take a value; skip it
              [ -z "$rest" ] && i=$((i + 1))
              break ;;
          esac
        done ;;
    esac
    i=$((i + 1))
  done
  return 1
}

# Env files hold secret values: .env, .env.local, .env.production, prod.env, .envrc. Examples (.env.example,
# .env.sample, .env.template, .env.dist) list key names only and stay readable.
is_env_file() {
  local b="${1##*/}"
  case "$1" in *://*) return 1 ;; esac
  case "$b" in
    *.example | *.sample | *.template | *.dist) return 1 ;;
    .env | .env.* | *.env | .envrc) return 0 ;;
  esac
  return 1
}
# Splits $1 into $qwords the way the shell treats quotes: a quoted space stays inside its word (a sed script,
# a grep pattern), the quotes themselves are removed, and '' is kept as an empty word.
split_quoted() {
  qwords=()
  local s="$1" w="" q="" c i n=${#1} have=0
  for ((i = 0; i < n; i++)); do
    c="${s:i:1}"
    if [ -n "$q" ]; then
      if [ "$c" = "$q" ]; then q=""; else w+="$c"; fi
      continue
    fi
    case "$c" in
      \' | \") q="$c"; have=1 ;;
      ' ' | $'\t')
        if [ $have = 1 ] || [ -n "$w" ]; then qwords+=("$w"); fi
        w=""; have=0 ;;
      *) w+="$c" ;;
    esac
  done
  if [ $have = 1 ] || [ -n "$w" ]; then qwords+=("$w"); fi
  local k
  for ((k = 0; k < ${#qwords[@]}; k++)); do
    unmask "${qwords[$k]}"
    qwords[$k]="$um"
  done
}
secret_reason="Reading a secrets folder (~/.ssh, ~/.aws, ~/.gnupg, ~/.config/gh, a Keychains folder) is blocked: its files are keys and tokens (guardrails). Let the tool that owns them use them (ssh, aws, gh) without printing them."

# True when path word $1 is inside a folder whose files are keys and tokens: reading one is denied, like an env
# file. Listing the folder (`ls ~/.ssh`) is not a read of its files, so it passes.
secret_path() {
  local a="$1" base="${base_dir:-$eff_dir}" p t hops=0 found=1
  a="${a//\$\{HOME\}/$HOME}"
  a="${a//\$HOME/$HOME}"
  case "$a" in -* | *://* | *'$'* | *'`'* | *'{'*) return 1 ;; esac
  shopt -s nocasematch
  # ~name/... is some user's home, which the guard does not resolve: judge it by the folder names it spells.
  case "$a" in
    '~'[!/]*)
      case "$a/" in */.ssh/* | */.aws/* | */.gnupg/* | */.config/gh/* | */Library/Keychains/*) found=0 ;; esac
      case "$a" in *.pub) found=1 ;; esac
      shopt -u nocasematch
      return $found ;;
  esac
  shopt -u nocasematch
  case "$a" in /* | '~' | '~/'*) ;; *) [ -n "$base" ] || return 1 ;; esac
  set_absolute_path "$a" "$base"
  p="$abs_path"
  # By its spelling first.
  shopt -s nocasematch
  for t in "$HOME/.ssh" "$HOME/.aws" "$HOME/.gnupg" "$HOME/.config/gh" "$HOME/Library/Keychains"; do
    case "$p/" in "$t"/*) found=0; break ;; esac
  done
  shopt -u nocasematch
  # A public key is meant to be shared, unless the name is a link to something else.
  if [ $found = 0 ]; then
    case "$p" in *.pub) [ -L "$p" ] || return 1 ;; *) return 0 ;; esac
  fi
  # A word that names nothing holds nothing (most are grep patterns); a path that exists may reach a secrets
  # folder through a symlink, so it is resolved.
  [ -e "$p" ] || [ -L "$p" ] || return 1
  p="$(physical_path "$p" 0)" || return 1
  # A symlink to a key is the key: follow a link in the last segment too, a few hops at most.
  while [ -L "$p" ] && [ $hops -lt 5 ]; do
    t="$(readlink "$p")" || break
    case "$t" in /*) ;; *) t="${p%/*}/$t" ;; esac
    p="$(physical_path "$(absolute_path "$t" /)" 0)" || return 1
    hops=$((hops + 1))
  done
  case "$p" in *.pub) return 1 ;; esac
  # Then where it really is; the first five blocked trees are the secrets folders, resolved.
  init_blocked
  shopt -s nocasematch
  for t in "${blocked_trees[@]:0:5}"; do
    case "$p/" in "$t"/*) found=0; break ;; esac
  done
  shopt -u nocasematch
  return $found
}

# Denies reading word $1 when it is an env file or inside a secrets folder.
secret_read_check() {
  local w="$1"
  expand_temp_path "$w" && [ "$tp_kind" != mktemp ] && w="$tp"
  is_env_file "$w" && decide deny "$env_reason"
  secret_path "$w" && decide deny "$secret_reason"
  return 0
}

env_reason="Reading, copying, or sending an env file is blocked: it holds secret values (guardrails). Let a script use it without printing values (such as the maintenance skill's runDbChecks.sh), or read .env.example for the key names."

# Reading, sourcing, copying, or sending an env file is denied. A program that loads one itself
# (`runDbChecks.sh --env-file`, `docker run --env-file`) passes: it uses the values without printing them.
env_read_check() {
  local -a t
  read -ra t <<< "$1"
  local i n=${#t[@]} tok
  for ((i = 0; i < n; i++)); do
    tok="${t[$i]//[\"\']/}"
    case "$tok" in
      '<<'*) ;;
      '<') secret_read_check "${t[$((i + 1))]//[\"\']/}" ;;
      '<'?*) secret_read_check "${tok#<}" ;;
    esac
  done
  # A cheap unquoted split first: only segments that may read or send a file get the quote-aware split.
  local programs='(^|[[:space:]/])(cat|tac|less|more|head|tail|nl|od|xxd|hexdump|strings|base64|cut|sort|uniq|diff|paste|column|bat|source|\.|vi|vim|view|nano|grep|egrep|fgrep|rg|ag|sed|awk|gawk|mawk|cp|mv|ln|install|rsync|scp|curl|wget|http|https|xh|nc|ncat|gh|tar|zip|7z|gzip|bzip2|xz|zstd|dd|find)([[:space:]]|$)'
  split_words "$1"
  [[ " ${words[*]} " =~ $programs ]] || return 0
  split_quoted "$1"
  local -a w=("${qwords[@]}")
  local k=0
  while [ $k -lt ${#w[@]} ]; do
    case "${w[$k]}" in
      [A-Za-z_]*=* | sudo | command | exec | nohup | time | nice | xargs) k=$((k + 1)) ;;
      sh | bash | zsh | dash)
        if [ "${w[$((k + 1))]:-}" = -c ]; then
          env_read_check "${w[$((k + 2))]:-}"
          return 0
        fi
        break ;;
      *) break ;;
    esac
  done
  local prog="${w[$k]:-}"
  prog="${prog##*/}"
  local -a args=("${w[@]:$((k + 1))}")
  local a j last=$((${#args[@]} - 1)) pattern=0 skip_next=0
  case "$prog" in
    cat | tac | less | more | head | tail | nl | od | xxd | hexdump | strings | base64 | cut | sort | uniq | diff | paste | column | bat | source | . | vi | vim | view | nano | tar | zip | 7z | gzip | bzip2 | xz | zstd | dd) ;;
    find)
      # find only lists names, unless it runs a command on what it finds: then its start folders are read.
      case " ${args[*]} " in *' -exec '* | *' -execdir '* | *' -ok '* | *' -okdir '*) ;; *) return 0 ;; esac
      local starts=0
      for a in "${args[@]}"; do
        # -H/-L/-P and BSD's -E/-X/-d/-s/-x come before the start folders.
        if [ $starts = 0 ]; then
          case "$a" in -H | -L | -P | -E | -X | -d | -s | -x | -O?*) continue ;; esac
          starts=1
        fi
        case "$a" in -* | '(' | '!') break ;; esac
        secret_read_check "$a"
      done
      return 0 ;;
    grep | egrep | fgrep | rg | ag | sed | awk | gawk | mawk)
      pattern=1
      for a in "${args[@]}"; do
        case "$a" in -e | -f | --regexp | --file | --expression) pattern=0 ;; esac
      done ;;
    cp | mv | ln | install | rsync | scp)
      for ((j = 0; j < last; j++)); do
        if [ $skip_next = 1 ]; then skip_next=0; continue; fi
        # An identity file or ssh option goes to the program, which uses it without printing it.
        case "$prog:${args[$j]}" in
          scp:-i | scp:-F | scp:-o | scp:-P | scp:-c | scp:-l | scp:-S | scp:-J | rsync:-e | rsync:--rsh) skip_next=1; continue ;;
          *:-*) continue ;;
        esac
        secret_read_check "${args[$j]}"
      done
      skip_next=0
      [ "$prog" = scp ] || [ "$prog" = rsync ] || return ;;
    curl | wget | http | https | xh | nc | ncat | gh) ;;
    *) return ;;
  esac
  for a in "${args[@]}"; do
    [ -n "$a" ] || continue
    if [ $skip_next = 1 ]; then skip_next=0; continue; fi
    case "$prog:$a" in
      scp:-i | scp:-F | scp:-o | scp:-P | scp:-c | scp:-l | scp:-S | scp:-J | rsync:--rsh) skip_next=1; continue ;;
      # A pattern to leave out or take in, not a file read: `tar czf x.tgz --exclude=.env .`.
      tar:--exclude | tar:-X | tar:--exclude-from | zip:-x | zip:-X | zip:-i | zip:--exclude | zip:--include) skip_next=1; continue ;;
      tar:--exclude=* | tar:--exclude-from=* | zip:--exclude=* | zip:--include=*) continue ;;
    esac
    case "$a" in
      *://*) continue ;;
      -e | -f | --regexp | --file | --expression) skip_next=1; continue ;;
      --*=*) a="${a#*=}" ;;
      -*) continue ;;
    esac
    if [ $pattern = 1 ]; then pattern=0; continue; fi
    a="${a##*=}"
    a="${a#@}"
    secret_read_check "$a"
  done
  return 0
}

# Inline code (python -c, node -e, a heredoc script) that opens an env file or loads one with dotenv. Only a
# read call naming the file counts, so a script that merely writes the text ".env" into a file passes.
inline_env_check() {
  local code
  code="$(strip_heredocs "$cmd")"
  local interp='(^|[[:space:];&|(])(python[0-9.]*|node|nodejs|bun|deno|perl|ruby|php)([[:space:]]|$)'
  local inline='(^|[[:space:]])(-c|-e|-p|-r|--eval|--print|eval|-)([[:space:]]|$)|<<'
  local opens="(open|Path|readFile|readFileSync|read_text|File\\.read|file_get_contents|readTextFile)\\([[:space:]]*[\"'][^\"']*\\.env(rc)?(\\.[A-Za-z0-9_.-]*)?[\"']"
  local loads="load_dotenv|dotenv_values|dotenv\\.config|dotenv/config|require\\([\"']dotenv[\"']\\)"
  local secrets="(open|Path|readFile|readFileSync|read_text|File\\.read|file_get_contents|readTextFile)\\([[:space:]]*[\"'][^\"']*/\\.(ssh|aws|gnupg|config/gh)/"
  [[ $code =~ $interp ]] || return 0
  [[ $code =~ $inline ]] || return 0
  if [[ $code =~ $loads ]]; then
    decide deny "$env_reason"
  elif [[ $code =~ $secrets ]]; then
    decide deny "$secret_reason"
  elif [[ $code =~ $opens ]]; then
    case "${BASH_REMATCH[0]}" in
      *.example? | *.sample? | *.template? | *.dist?) ;;
      *) decide deny "$env_reason" ;;
    esac
  fi
  return 0
}

# Runs every check on one simple-command segment.
check_segment() {
  local segment="$1"
  if parse_git "$segment"; then
    case "$sub" in
      commit) commit_check ;;
      push) push_check ;;
      merge | cherry-pick | revert | am) branch_commit_check ;;
      rebase) rebase_check ;;
      pull) pull_check ;;
      reset) reset_check ;;
      restore) restore_check ;;
      rm | mv) git_path_check ;;
      clone) clone_check ;;
      init) init_check ;;
      clean | gc | prune | repack | notes | archive | bundle | format-patch)
        decide ask "git $sub can delete untracked files or history, or packs the repository, so it needs your approval (guardrails)." ;;
    esac
    if git_writes && ! scratch_repo_write; then
      decide ask "This git command can lose work or change shared refs/config, so it needs your approval (guardrails): deleting, renaming or force-moving branches, discarding working-tree changes, tags, config writes, stash, remote/worktree/submodule changes."
    fi
  fi
  if wget_writes "$segment"; then
    decide ask "wget sending data or writing to a named file needs your approval (guardrails)."
  fi
  if curl_writes "$segment"; then
    decide ask "curl sending data (POST/PUT/DELETE, -d, -F, -T, --json) or writing to a named file needs your approval (guardrails)."
  fi
  rm_check "$segment"
  move_copy_check "$segment"
  redirect_check "$segment"
  find_check "$segment"
  gh_api_check "$segment"
  listed_ask_check "$segment"
  env_read_check "$segment"
}

# A segment that is a shell running a string (`bash -c "..."`, `sudo sh -x -c '...'`); the last group is the
# string, the one before it its opening quote.
shell_c_re="^(([^[:space:]]*/)?(sudo|nohup|env|command|exec|time|nice)[[:space:]]+)*([^[:space:]]*/)?(bash|sh|zsh|dash)[[:space:]]+(-[A-Za-z]+[[:space:]]+)*-[A-Za-z]*c[[:space:]]+([\"']?)(.*)$"

eff_dir="$cwd"

if [ $read_mode = 1 ]; then
  if is_env_file "$cmd"; then
    printf 'deny\t%s\n' "$env_reason"
  elif secret_path "$cmd"; then
    printf 'deny\t%s\n' "$secret_reason"
  fi
  exit 0
fi

if [ $path_mode = 1 ]; then
  if path_blocked "$cmd" tree; then
    printf 'deny\tWriting %s is blocked: it %s\n' "$cmd" "$blocked_reason"
    exit 0
  fi
  path_allowed "$cmd" || decide ask "Writing a file $outside_reason: $cmd"
  [ -n "$decision" ] && printf '%s\t%s\n' "$decision" "$reason"
  exit 0
fi

inline_code_check
inline_env_check
saved_dirs=()
shell_quote=""
shell_dir=""
while IFS= read -r segment; do
  segment="${segment#"${segment%%[![:space:]]*}"}"
  # A subshell's `cd` doesn't outlive it: remember the directory at "(" and restore it at ")".
  while [ "${segment#\(}" != "$segment" ]; do
    saved_dirs+=("$eff_dir")
    segment="${segment#\(}"
    segment="${segment#"${segment%%[![:space:]]*}"}"
  done
  track_cd "$segment"
  check_segment "$segment"
  # `bash -c "rm -rf ~/x"`: the string is the command too (its quote stays code, so a `;` inside already split it
  # into the segments that follow). A `cd` in it lasts until the segment where the string ends, never past it: the
  # child shell's directory does not outlive it.
  if [ -n "$shell_quote" ]; then
    case "$segment" in *"$shell_quote"*) eff_dir="$shell_dir"; shell_quote="" ;; esac
  elif [[ $segment =~ $shell_c_re ]]; then
    n_re=${#BASH_REMATCH[@]}
    inner="${BASH_REMATCH[$((n_re - 1))]}"
    quote="${BASH_REMATCH[$((n_re - 2))]}"
    shell_dir="$eff_dir"
    track_cd "$inner"
    check_segment "$inner"
    if [ -n "$quote" ] && [ "${inner#*"$quote"}" = "$inner" ]; then
      shell_quote="$quote"
    else
      eff_dir="$shell_dir"
    fi
  fi
  case "$segment" in
    *')'*)
      if [ ${#saved_dirs[@]} -gt 0 ]; then
        eff_dir="${saved_dirs[$((${#saved_dirs[@]} - 1))]}"
        saved_dirs=("${saved_dirs[@]:0:$((${#saved_dirs[@]} - 1))}")
      fi ;;
  esac
done < <(command_segments "$cmd")

[ -n "$decision" ] && printf '%s\t%s\n' "$decision" "$reason"
exit 0
