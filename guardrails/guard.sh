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
#    `restore <path>`, `reset --hard`), `git tag v1`, `git config k v`, `git stash`, `git remote add`,
#    `git worktree add`, `git fetch origin main:main`, `git submodule add/deinit/foreach`, ...
#  - Files may be deleted, moved or written inside the allowed folders: the project folder, /tmp,
#    /private/tmp (Claude's temp folders live there), $TMPDIR, and any GUARD_EXTRA_ROOTS (colon-separated,
#    set by the agent adapter). This covers rm/rmdir/unlink, `git rm/mv`, mv, cp's destination, `> file`
#    redirections, tee, find -delete / -exec rm, `git clone`/`git init` targets, and (with --path) the agent's
#    own file-writing tools. Anything else asks: other paths, the project folder itself (find may start there
#    only with a -name/-path filter) or its .git, dot-globs (a path component that starts with "." and
#    holds a glob character, such as .*, .[!.]* or .env*), and paths the guard can't resolve (variables
#    other than $TMPDIR and one set once from mktemp in the same command, `$(...)`, braces, `~user`). A folder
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
#  - Build agents (coding's Parallel Build), named by GUARD_AGENT_ROLE, with the change's contract in
#    GUARD_CONTRACT: git beyond reading, package installs, and formatters or fixers are denied (the session that
#    started them does those once), and a write inside the project is denied unless the contract gives that
#    file, or a folder holding it, to the role. A checker role writes nothing in the project.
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
  if [ ${#parts[@]} -gt 0 ]; then printf '/%s' "${parts[@]}"; else printf '/'; fi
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

# The allowed folders, resolved once. A folder that is / or contains $HOME is dropped.
roots_ready=0
init_allowed_roots() {
  [ $roots_ready = 1 ] && return
  roots_ready=1
  allowed_roots=()
  local d home_dir
  local -a candidates extra
  home_dir="$(physical_path "$HOME" 1)"
  IFS=: read -ra extra <<< "${GUARD_EXTRA_ROOTS:-}"
  candidates=(/tmp /private/tmp "${TMPDIR:-}" "$project" "${extra[@]}")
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
}

# Sets $tp to the path word $1 with a temp variable replaced (see init_temp_vars); fails for anything else.
expand_temp_path() {
  local a="$1" v rest
  tp=""
  case "$a" in '$'[A-Za-z_]* | '${'[A-Za-z_]*) ;; *) return 1 ;; esac
  init_temp_vars
  case "$a" in
    '${'*'}'*) v="${a#\$\{}"; v="${v%%\}*}"; rest="${a#*\}}" ;;
    *) v="${a#\$}"; v="${v%%[!A-Za-z0-9_]*}"; rest="${a#\$"$v"}" ;;
  esac
  case "$rest" in '' | /*) ;; *) return 1 ;; esac
  case "$v" in
    TMPDIR | TMPDIR:-*) [ $tmpdir_ok = 1 ] || return 1; tp="${TMPDIR%/}$rest" ;;
    *)
      case "$temp_vars" in *" $v "*) ;; *) return 1 ;; esac
      tp="/tmp/guard-mktemp-$v$rest" ;;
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
    if ! path_allowed "$a"; then
      decide ask "rm $outside_reason: $a"
      return
    fi
    role_write_check "$a"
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
  case "$w" in mv | cp | */mv | */cp) ;; *) return ;; esac
  for a in "${words[@]:1}"; do
    if [ $opts = 1 ]; then
      case "$a" in --) opts=0; continue ;; -*) continue ;; esac
    fi
    paths+=("$a")
  done
  [ ${#paths[@]} -ge 2 ] || return
  case "${w##*/}" in cp) paths=("${paths[$((${#paths[@]} - 1))]}") ;; esac
  for a in "${paths[@]}"; do
    if ! path_allowed "$a"; then
      decide ask "${w##*/} moving or overwriting files $outside_reason: $a"
      return
    fi
    role_write_check "$a"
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
    unmask "${target//\'/}"
    target="$um"
    if ! write_target_ok "$target"; then
      decide ask "Writing to a file $outside_reason: $target"
      return
    fi
    role_write_check "$target"
  done
  split_words "$1"
  [ "${words[0]}" = tee ] || return
  for a in "${words[@]:1}"; do
    case "$a" in -*) continue ;; esac
    if ! write_target_ok "$a"; then
      decide ask "tee writing to a file $outside_reason: $a"
      return
    fi
    role_write_check "$a"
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
      --tags) tags=1 ;;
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
  [ $tags = 1 ] && decide ask "git push --tags publishes tags and needs your approval (guardrails)."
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

tag_writes() {
  local listing=0 positional=0 a
  for a in "${args[@]}"; do
    case "$a" in
      --annotate | --sign | --local-user* | --force | --delete | --message* | --file* | --edit | --cleanup* | \
        --create-reflog | --no-sign)
        return 0 ;;
      --list | --contains* | --no-contains* | --merged* | --no-merged* | --points-at* | --sort* | --format* | \
        --column* | --verify | --ignore-case)
        listing=1 ;;
      --*) ;;
      -*)
        case "$a" in *[asufdmFe]*) return 0 ;; esac
        case "$a" in *[lnvi]*) listing=1 ;; esac ;;
      *) positional=1 ;;
    esac
  done
  [ $positional = 1 ] && [ $listing = 0 ]
}

# True when the parsed git segment is a write the permission lists allow but that needs approval.
git_writes() {
  case "$sub" in
    branch) branch_writes ;;
    checkout) checkout_writes ;;
    switch) switch_writes ;;
    tag) tag_writes ;;
    config) config_writes ;;
    fetch) fetch_writes ;;
    stash) case "$(first_positional)" in list | show) return 1 ;; *) return 0 ;; esac ;;
    remote) case "$(first_positional)" in '' | get-url | show) return 1 ;; *) return 0 ;; esac ;;
    worktree) [ "$(first_positional)" != list ] ;;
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
      '<') is_env_file "${t[$((i + 1))]//[\"\']/}" && decide deny "$env_reason" ;;
      '<'?*) is_env_file "${tok#<}" && decide deny "$env_reason" ;;
    esac
  done
  # A cheap unquoted split first: only segments that may read or send a file get the quote-aware split.
  local programs='(^|[[:space:]/])(cat|tac|less|more|head|tail|nl|od|xxd|hexdump|strings|base64|cut|sort|uniq|diff|paste|column|bat|source|\.|vi|vim|view|nano|grep|egrep|fgrep|rg|ag|sed|awk|gawk|mawk|cp|mv|ln|install|rsync|scp|curl|wget|http|https|xh|nc|ncat|gh)([[:space:]]|$)'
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
    cat | tac | less | more | head | tail | nl | od | xxd | hexdump | strings | base64 | cut | sort | uniq | diff | paste | column | bat | source | . | vi | vim | view | nano) ;;
    grep | egrep | fgrep | rg | ag | sed | awk | gawk | mawk)
      pattern=1
      for a in "${args[@]}"; do
        case "$a" in -e | -f | --regexp | --file | --expression) pattern=0 ;; esac
      done ;;
    cp | mv | ln | install | rsync | scp)
      for ((j = 0; j < last; j++)); do
        case "${args[$j]}" in -*) continue ;; esac
        is_env_file "${args[$j]}" && decide deny "$env_reason"
      done
      [ "$prog" = scp ] || [ "$prog" = rsync ] || return ;;
    curl | wget | http | https | xh | nc | ncat | gh) ;;
    *) return ;;
  esac
  for a in "${args[@]}"; do
    [ -n "$a" ] || continue
    if [ $skip_next = 1 ]; then skip_next=0; continue; fi
    case "$a" in
      *://*) continue ;;
      -e | -f | --regexp | --file | --expression) skip_next=1; continue ;;
      --*=*) a="${a#*=}" ;;
      -*) continue ;;
    esac
    if [ $pattern = 1 ]; then pattern=0; continue; fi
    a="${a##*=}"
    a="${a#@}"
    is_env_file "$a" && decide deny "$env_reason"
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
  [[ $code =~ $interp ]] || return 0
  [[ $code =~ $inline ]] || return 0
  if [[ $code =~ $loads ]]; then
    decide deny "$env_reason"
  elif [[ $code =~ $opens ]]; then
    case "${BASH_REMATCH[0]}" in
      *.example? | *.sample? | *.template? | *.dist?) ;;
      *) decide deny "$env_reason" ;;
    esac
  fi
  return 0
}

# Build agents: subagents a session starts to write one part of a change (coding's Parallel Build). The adapter
# names the role in GUARD_AGENT_ROLE (the subagent's type, without its plugin prefix) and the contract in
# GUARD_CONTRACT (contract.json in the session's scratchpad). Any other role gets no extra rules.
build_writer_roles=" implementer e2e-writer load-writer monitoring-writer docs-writer "
build_checker_roles=" sql-checker "
role="${GUARD_AGENT_ROLE:-}"
if [ -n "$role" ]; then
  case "$build_writer_roles$build_checker_roles" in *" $role "*) ;; *) role="" ;; esac
fi
role_git_reason="Build agents leave git to the session that started them: it commits once, at the end (guardrails). Say in your reply what should be committed."
role_install_reason="Build agents do not install packages (guardrails): name the package and why in your reply, and the session adds it."
role_format_reason="Build agents do not run formatters or fixers, which rewrite files other agents own (guardrails). The session runs them once, at the end."

# The paths (from the repository root) the contract gives this role; a folder ends with /.
role_owned=()
role_contract_ok=0
if [ -n "$role" ] && [ -f "${GUARD_CONTRACT:-}" ] && command -v jq >/dev/null 2>&1 &&
  jq -e 'type == "object" and (.changes | type == "array")' "$GUARD_CONTRACT" >/dev/null 2>&1; then
  role_contract_ok=1
  while IFS= read -r owned; do
    [ -n "$owned" ] && role_owned+=("$owned")
  done < <(jq -r --arg r "$role" '.changes[] | select(.owner == $r) | .file' "$GUARD_CONTRACT" 2>/dev/null)
fi

# Denies a build agent's write inside the project unless the contract gives the file to its role. Outside the
# project the other checks decide.
role_write_check() {
  [ -n "$role" ] || return 0
  local a="$1" base="${base_dir:-$eff_dir}" p proj rel f
  case "$a" in /dev/* | '&'* | '') return 0 ;; esac
  expand_temp_path "$a" && a="$tp"
  case "$a" in /*) ;; *) [ -n "$base" ] || return 0 ;; esac
  p="$(physical_path "$(absolute_path "$a" "$base")" 0)" || return 0
  proj="$(physical_path "$(absolute_path "$project" "$cwd")" 1)" || return 0
  case "$p" in "$proj"/*) ;; *) return 0 ;; esac
  case "$build_checker_roles" in
    *" $role "*) decide deny "A $role only reports: it writes no file in the project (guardrails). Put what you found in your reply."; return ;;
  esac
  if [ $role_contract_ok = 0 ]; then
    decide deny "Build agents write only the files their contract gives them, and there is no readable contract (guardrails): the session writes contract.json to its scratchpad before it starts build agents."
    return
  fi
  rel="${p#"$proj"/}"
  for f in ${role_owned[@]+"${role_owned[@]}"}; do
    f="${f#./}"
    case "$f" in
      */) case "$rel" in "$f"*) return 0 ;; esac ;;
      *) [ "$rel" = "$f" ] && return 0 ;;
    esac
  done
  decide deny "The contract does not give $rel to the $role (guardrails). Name the file and why in your reply, and the session updates the contract."
}

# git beyond reading is the session's: build agents may look, not commit, stage, switch, or stash.
role_git_check() {
  [ -n "$role" ] || return 0
  case "$sub" in
    status | diff | log | show | blame | grep | ls-files | ls-tree | rev-parse | describe | shortlog | cat-file | \
      check-ignore | show-ref | merge-base | for-each-ref | rev-list | help | version) return 0 ;;
    branch) [ ${#args[@]} -eq 0 ] || [ "${args[*]}" = --show-current ] && return 0 ;;
    remote) [ ${#args[@]} -eq 0 ] || [ "${args[*]}" = -v ] && return 0 ;;
    config) case "${args[0]:-}" in --get | --get-all | --list | -l) return 0 ;; esac ;;
  esac
  decide deny "$role_git_reason"
}

# Package installs and formatters or fixers, which change the lockfile or files other agents own.
role_command_check() {
  [ -n "$role" ] || return 0
  split_words "$1"
  local i=0 n=${#words[@]} prog next all
  while [ $i -lt $n ]; do
    case "${words[$i]}" in [A-Za-z_]*=* | sudo | env | command | nohup | time | exec | xargs) i=$((i + 1)) ;; *) break ;; esac
  done
  [ $i -lt $n ] || return 0
  prog="${words[$i]##*/}"
  next="${words[$((i + 1))]:-}"
  all=" ${words[*]:$i} "
  case "$prog" in
    npm | pnpm | yarn | bun)
      case "$next" in
        install | i | add | ci | uninstall | un | remove | rm | update | up | upgrade | link | dedupe) decide deny "$role_install_reason"; return ;;
        '') [ "$prog" = yarn ] && { decide deny "$role_install_reason"; return; } ;;
        run) case "${words[$((i + 2))]:-}" in format | format:* | fix | fix:* | lint:fix) decide deny "$role_format_reason"; return ;; esac ;;
        format | fix) decide deny "$role_format_reason"; return ;;
      esac ;;
    pip | pip3 | uv | poetry | gem | cargo | brew)
      case "$next" in install | add | pip | sync) decide deny "$role_install_reason"; return ;; esac ;;
  esac
  case "$all" in
    *" prettier "* | *"/prettier "*) case "$all" in *" --write "* | *" -w "*) decide deny "$role_format_reason" ;; esac ;;
    *" eslint "* | *"/eslint "*) case "$all" in *" --fix "*) decide deny "$role_format_reason" ;; esac ;;
    *" biome "* | *"/biome "*) case "$all" in *" --write "* | *" --fix "* | *" format "*) decide deny "$role_format_reason" ;; esac ;;
  esac
  return 0
}

eff_dir="$cwd"

if [ $read_mode = 1 ]; then
  is_env_file "$cmd" && printf 'deny\t%s\n' "$env_reason"
  exit 0
fi

if [ $path_mode = 1 ]; then
  path_allowed "$cmd" || decide ask "Writing a file $outside_reason: $cmd"
  role_write_check "$cmd"
  [ -n "$decision" ] && printf '%s\t%s\n' "$decision" "$reason"
  exit 0
fi

inline_code_check
inline_env_check
saved_dirs=()
while IFS= read -r segment; do
  segment="${segment#"${segment%%[![:space:]]*}"}"
  # A subshell's `cd` doesn't outlive it: remember the directory at "(" and restore it at ")".
  while [ "${segment#\(}" != "$segment" ]; do
    saved_dirs+=("$eff_dir")
    segment="${segment#\(}"
    segment="${segment#"${segment%%[![:space:]]*}"}"
  done
  track_cd "$segment"
  if parse_git "$segment"; then
    role_git_check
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
    esac
    if git_writes; then
      decide ask "This git command can lose work or change shared refs/config, so it needs your approval (guardrails): deleting, renaming or force-moving branches, discarding working-tree changes, tags, config writes, stash, remote/worktree/submodule changes."
    fi
  fi
  if wget_writes "$segment"; then
    decide ask "wget sending data or writing to a named file needs your approval (guardrails)."
  fi
  if curl_writes "$segment"; then
    decide ask "curl sending data (POST/PUT/DELETE, -d, -F, -T, --json) or writing to a named file needs your approval (guardrails)."
  fi
  role_command_check "$segment"
  rm_check "$segment"
  move_copy_check "$segment"
  redirect_check "$segment"
  find_check "$segment"
  gh_api_check "$segment"
  env_read_check "$segment"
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
