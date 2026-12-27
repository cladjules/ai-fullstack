# Project Audit Checks

Loaded by `project-audit` for the per-area checks. Each area says what to look for and gives sweeps for a TypeScript and Node.js project; adapt the patterns to the project's language and framework, and use its own helper names (its auth check, its logger, its database client). A sweep finds leads. Every hit is read in its code path before it becomes a finding.

**Never print a secret.** A sweep that can match a secret prints file and line only (`| cut -d: -f1,2`). To see a hit's context, print the line with long strings masked:

```bash
sed -n '<line>p' <file> | sed -E 's|[A-Za-z0-9+/=_-]{16,}|<redacted>|g'
```

## Map The Surfaces

List every way in, who calls it, and what it touches. One table row per entry point:

| Entry point | Kind | Called by | Auth check | Touches | Read |
| --- | --- | --- | --- | --- | --- |
| `app/api/orders/[orderId]/route.ts` GET, PATCH | route handler | signed-in user | `requireUser()` | personal data | full |

- **Kinds:** pages, route handlers and API routes, Server Actions (each one is a public POST endpoint, whatever page calls it), the middleware or proxy, webhooks and other receivers, crons and scheduled workflows, queue consumers, CLIs and scripts that run against production, smart contracts.
- **Called by:** anonymous, signed-in user, admin, a provider (signature-verified or not), the scheduler, a queue.
- **Touches:** money or value, personal data, admin operations, secrets, another tenant's data. These rows are read in full.
- **Journeys:** the flows a user walks through (sign up, check out, export), from the pages and the actions they call. Tests and load scenarios are checked against this list.
- **Data stores and providers:** each database, cache, bucket, and queue with what it holds; each outside API with its key's scope.

```bash
# Next.js: route handlers, pages, Server Actions, the middleware or proxy
git ls-files '*route.ts' '*route.js' '*page.tsx' '*page.jsx' 'middleware.*' 'src/middleware.*' 'proxy.*' 'src/proxy.*'
git grep -nE 'use server' -- '*.ts' '*.tsx' '*.js' '*.jsx'
# Pages Router API routes; Express, Fastify, Hono, or Koa routes
git ls-files 'pages/api/*' 'src/pages/api/*'
git grep -nE '(app|router|server|api)\.(get|post|put|patch|delete|all|route)\(' -- '*.ts' '*.js'
# Scheduled and background work
git grep -nE 'crons|schedule:|cron\(|setInterval\(|new (Queue|Worker)\(' -- '*.ts' '*.js' '*.json' '.github/workflows/*'
```

## Secrets

- A key, token, password, private key, or connection string in any tracked file, in tests, fixtures, docs, CI workflows, or in the git history (Gitleaks or TruffleHog). Each one is P0 and exposed: the user rotates it first.
- An env file tracked by git, or a `.gitignore` that does not cover env files.
- A server secret with a public prefix (`NEXT_PUBLIC_`, `VITE_`, `EXPO_PUBLIC_`), or read in a client component, where it ships in the bundle. Some keys are meant to be public (a publishable payments key, an analytics key): judge by what the key can do.
- A variable the code reads that `.env.example` does not list, or a real value in `.env.example`.
- A hard-coded fallback for a secret (`process.env.X || "..."`), and a secret logged, put in a URL, or returned by a debug route.

```bash
# Key-shaped strings in tracked files: file and line only
git grep -nIE 'AKIA[0-9A-Z]{16}|ghp_[A-Za-z0-9]{36}|github_pat_[A-Za-z0-9_]{20,}|xox[abprs]-[A-Za-z0-9-]{10,}|sk_live_[A-Za-z0-9]{10,}|rk_live_[A-Za-z0-9]{10,}|AIza[0-9A-Za-z_-]{35}|-----BEGIN [A-Z ]*PRIVATE KEY' | cut -d: -f1,2
git grep -nIiE "(secret|password|api_?key|private_?key|token)[a-z_]*[[:space:]]*[:=][[:space:]]*['\"][^'\"[:space:]]{12,}" | cut -d: -f1,2
# 64 hex digits: a wallet key, or a transaction hash or storage slot; judge by the variable name
git grep -nIE '0x[0-9a-fA-F]{64}' | cut -d: -f1,2
# Env files tracked by git (names only), and whether a local env file would be ignored
git ls-files | grep -E '(^|/)\.env' | grep -vE '\.(example|sample|template|dist)$'
git check-ignore -q .env.local || echo '.env.local is not ignored'
# Variables the code reads that .env.example does not list
comm -23 <(git grep -hoE 'process\.env\.[A-Z0-9_]+|import\.meta\.env\.[A-Z0-9_]+' | sed -E 's/.*\.//' | sort -u) <(grep -oE '^[A-Z0-9_]+' .env.example | sort -u)
# Server secrets with a public prefix, and server variables read in client components
git grep -nE '(NEXT_PUBLIC|VITE|EXPO_PUBLIC)_[A-Z0-9_]*(SECRET|PRIVATE|PASSWORD|SERVICE_ROLE)'
for f in $(git grep -lE '^.use client.'); do grep -HnE 'process\.env\.[A-Z]' "$f" | grep -v 'NEXT_PUBLIC_'; done
```

## Authentication And Access

- **Every entry point that reads or changes user data checks who is calling, on the server, in that entry point.** A check only in a layout, a page, the UI, or a middleware whose matcher skips the path does not protect a route handler or a Server Action.
- **Ownership:** a record fetched or changed by an ID from the URL or the body is scoped to the caller (`where id = $1 and user_id = $caller`). Without it, any signed-in user reads or edits anyone's record (P1; P0 when no sign-in is needed).
- **Identity comes from the session, never the request:** a `userId`, `role`, or `isAdmin` taken from the body or a form field.
- **Mass assignment:** the request body spread into an insert or update, so a caller can set `role`, `balance`, or `ownerId`.
- **Whole rows to the client:** a query with no column list returns a password hash, tokens, or other users' emails to the browser.
- **Admin routes** check the role on the server, not only by hiding the button.
- **Tokens:** a JWT decoded but not verified on the server, or verified without checking expiry and audience; passwords hashed with MD5, SHA-1, or plain SHA-256 instead of bcrypt, scrypt, or Argon2; reset and invite tokens that never expire or work twice; `Math.random()` for tokens, codes, or IDs.
- **Receivers:** each webhook verifies its signature over the raw body, compares in constant time, and rejects old timestamps.
- **Cookies and CORS:** session cookies `HttpOnly`, `Secure`, and `SameSite`; no `Access-Control-Allow-Origin: *` (or a reflected origin) with credentials; no GET handler that changes state.

```bash
# Entry points that never call the auth helper: read each one (public on purpose, or missing a check)
git grep -L -E 'auth\(|getSession|getServerSession|currentUser|requireUser|verifyToken' -- '*route.ts' '*route.js' 'pages/api/*'
git grep -nE 'matcher' -- 'middleware.*' 'src/middleware.*' 'proxy.*' 'src/proxy.*'
git grep -nE '(body|input|data|formData\.get\(.)\.?(userId|ownerId|accountId|role|isAdmin)'
git grep -nE '\.(set|values|update|create|insert)\([^)]*(\.\.\.|(req|request)\.json\(\))'
git grep -nE 'jwt\.decode\(|jwtDecode\(|decodeJwt\('
git grep -nE "createHash\(.(md5|sha1|sha256).\)|Math\.random\(\)"
git grep -nE 'signature[A-Za-z]* *(===|!==|==) '
git grep -nE 'Allow-Origin.{0,10}\*|origin: *true|httpOnly: *false|secure: *false|sameSite: *.none.'
```

## Input And Injection

- Untrusted input (params, query, body, headers, webhook payloads, uploaded files) is parsed with a schema at the boundary (Zod), with bounds on strings and arrays.
- **SQL:** raw SQL built by concatenation or an unsafe raw call. Tagged templates (Drizzle's `sql`, Prisma's `$queryRaw`) are parameterized and safe.
- **Commands and paths:** a shell command or a file path built from input.
- **Outgoing requests to a URL the user controls** (SSRF), with no allowlist of hosts.
- **HTML:** `dangerouslySetInnerHTML` or `innerHTML` with user content, Markdown rendered without a sanitizer, a user link rendered as `href` without checking its scheme (`javascript:`).
- **Redirects** to a `next`, `returnTo`, or `callbackUrl` value without checking it stays on the site.
- `eval` or `new Function`; uploads with no size or type limit, or served back with the type the user sent.

```bash
git grep -L -E '\.parse\(|\.safeParse\(|z\.object|v\.parse|yup\.' -- '*route.ts' '*route.js' 'pages/api/*'
git grep -nE 'sql\.raw\(|\$queryRawUnsafe|\$executeRawUnsafe|\.raw\(|query\(`[^`]*\$\{'
git grep -nE 'child_process|execSync\(|exec\(|spawn\(.*shell: *true'
git grep -nE 'readFile|createReadStream|sendFile|unlink\('
git grep -nE 'fetch\((url|target|href|link|input|body|params|searchParams|req)'
git grep -nE 'dangerouslySetInnerHTML|\.innerHTML *=|insertAdjacentHTML|v-html'
git grep -nE 'redirect\(.*(searchParams|query|params|next|returnTo|callbackUrl)'
git grep -nE 'eval\(|new Function\('
```

## Errors, Logging, And Personal Data

- An error response or a Server Action result that returns `error.message`, a stack, SQL, or a provider's response.
- An empty `catch`, or `.catch(() => null)`, on a path where the failure matters: the error disappears, and so does the alert.
- `forEach(async ...)`: the promises are never awaited, so failures vanish and work runs out of order.
- Logs with request bodies, headers, cookies, tokens, or personal data; personal data in URLs or analytics events.
- A debug, test, or seed route reachable in production; public source maps.
- No error tracking on the server, or none on the client of an app with a UI.

```bash
git grep -nE '(json|send|Response)\(.*(err|error|e)\.(message|stack)|error: *(err|error|e)\.message|JSON\.stringify\((err|error|e)\)'
git grep -nE 'catch *(\([^)]*\))? *\{ *\}|\.catch\(\(\) *=> *(\{ *\}|null|undefined)\)'
git grep -nE 'forEach\(async'
git grep -nE '(console|logger|log)\.(log|info|debug|warn|error)\(.*(req\.body|body|headers|cookie|authorization|token|password|secret|email|session)'
git ls-files | grep -iE '(^|/)(debug|test|seed|dev)(/|\.)' | grep -E 'route\.|api/' | grep -vE '__tests__|\.test\.|\.spec\.|e2e/'
git grep -nE 'productionBrowserSourceMaps: *true'
```

## Abuse And Cost

- The routes people abuse (sign-in, sign-up, one-time codes, password reset, an RPC or paid-API proxy, AI, search, export, uploads, anything that sends email or SMS) have a rate limit at the edge or in the app (`coding`, Implementation). Each one without is part of one finding.
- A proxy to an RPC or paid API forwards only allowed methods, caps batches and scans, and times out.
- AI endpoints cap output tokens and input size, limit each account, and do not let the client pick any model.
- Arrays in input have a maximum length; a catch-all route checks its parameters before it queries the database.

```bash
# The abused routes, then whether anything limits them
git ls-files | grep -iE 'auth|login|signin|signup|register|otp|verify|reset|password|rpc|proxy|ai/|chat|completion|generate|search|export|upload|email|sms' | grep -E 'route\.|api/'
git grep -nliE 'ratelimit|rate-limit|rateLimit|limiter|429'
git grep -nE 'max_tokens|maxTokens|maxOutputTokens|model: *(body|input|req)'
git grep -nE 'z\.array\(' | grep -v '\.max\('
```

## Money And Data Integrity

- **Money in floats:** amounts stored as `real` or `double`, parsed with `parseFloat`, or summed as JavaScript numbers; chain values (wei, lamports) passed through `Number`. Use integer minor units, `numeric`, or `bigint`.
- **A check, then a write, with nothing holding them together:** a balance or stock check followed by an update with no transaction, row lock, or conditional update; uniqueness checked in code with no unique constraint behind it.
- **Payments and webhooks run once:** an idempotency key on calls to the payment provider, webhook events deduplicated on the provider's event ID with a unique constraint, a double-submit guard on the pay button's action.
- **Multi-step writes** that must succeed together run in one transaction.
- **Outside calls** have a timeout, and retries are bounded, back off, and only repeat idempotent calls (`infra-review`, Dependency Handling). Crons that can overlap hold a lock.
- **Migrations:** a column dropped or renamed while deployed code still uses it (`deploy-rollback`), and a migration file edited after it was applied.

```bash
git grep -nE 'parseFloat\(|toFixed\(' -- '*.ts' '*.tsx'
git grep -nE '(real|doublePrecision|double|float|Float)\(?.{0,3}(amount|price|total|balance|fee)'
git grep -nE 'Number\(.*(wei|lamports|balance|amount)|parseInt\(.*(wei|balance)'
git grep -nliE 'idempotency'
git grep -nE '\.transaction\(|\$transaction\('
git grep -nE 'fetch\(' -- '*.ts' | wc -l; git grep -nE 'AbortSignal\.timeout|signal:|timeout:' -- '*.ts' | wc -l
# Migration files changed after they were added
git log --diff-filter=M --name-only --format='%h %s' -- '*migrations/*.sql' 'drizzle/*.sql' 'prisma/migrations/*'
```

## Data Access And Performance

Apply `../../../coding/skills/performance.md` (and `drizzle-orm.md` for Drizzle) to the read paths in the surfaces map, the user-facing ones first:

- A query inside a loop (N+1), or `Promise.all` over a query per item where one query would do.
- Reads with no limit on tables that grow; whole rows fetched to use one field; counts and sums done in JavaScript instead of SQL.
- Foreign keys and the columns a hot query filters or sorts on, with no index (Postgres does not index foreign keys by itself).
- A new database client per request, or serverless functions connecting without a pooler.
- Public pages rendered on every request (`force-dynamic`, `revalidate = 0`, `no-store`) with no freshness reason; one cache stacked on another with no owner.
- Polling that never pauses, backs off, or stops; one subscription per component instead of a shared one.

```bash
git grep -nE -A3 'for \(const .* of |\.map\(async|forEach\(async' -- '*.ts' '*.tsx' | grep -E 'await .*(db|prisma|supabase|query|select|find)'
git grep -nE 'findMany\(|\.select\(\)\.from\(|\.from\(.*\)\.select\('
git grep -nE 'references\(|foreignKey|@relation' -- '*schema*'; git grep -nE 'index\(|uniqueIndex\(|@@index' -- '*schema*'
git grep -nE 'new (Pool|Client)\(|postgres\(|createClient\('
git grep -nE 'force-dynamic|revalidate = 0|no-store|noStore\(\)'
git grep -nE 'setInterval\(|refetchInterval|refreshInterval|pollingInterval'
```

## Dependencies

The scan runs in SKILL.md's Automated Checks, with `dependency-triage`'s sources and its reachability judgment. Beyond the scan:

- More than one lockfile, or none tracked; no pinned runtime version (`engines`, `.nvmrc`, `packageManager`).
- A version of `latest`, `*`, or a git URL; an override that pins an older version.
- CI installing with `npm install`, which can change the lockfile, instead of `npm ci`.
- Unused dependencies, and packages imported but not declared (knip's unused and unlisted).
- Deprecated or abandoned direct dependencies.

```bash
ls package-lock.json npm-shrinkwrap.json pnpm-lock.yaml yarn.lock bun.lock bun.lockb 2>/dev/null
git ls-files package-lock.json pnpm-lock.yaml yarn.lock bun.lock bun.lockb
grep -nE '"(latest|\*)"|"(git\+|github:|https?://)' package.json
grep -nE '"engines"|"packageManager"' package.json; ls .nvmrc .node-version .tool-versions 2>/dev/null
git grep -nE 'npm (install|i)( |$)' -- .github/workflows
```

## Types And Code Health

- `strict` off in `tsconfig.json` (follow `extends`), or `strictNullChecks` off.
- The type check or the linter failing on the default branch: the gate is not a gate (P2).
- `any`, `@ts-ignore`, and `@ts-nocheck`, counted; at an input boundary they are an Input finding, elsewhere P3.
- Lint rules switched off where they catch bugs: `no-floating-promises`, `react-hooks/exhaustive-deps`, `no-explicit-any`.
- Two implementations of one security-relevant helper (two auth checks, two sanitizers), where one is weaker.
- The project's own written rules (`AGENTS.md`, lint config) broken.

```bash
grep -nE '"(strict|strictNullChecks|noImplicitAny|extends)"' tsconfig*.json
git grep -cE ': any([^a-zA-Z_]|$)|as any([^a-zA-Z_]|$)|<any>' -- '*.ts' '*.tsx' | awk -F: '{s+=$2} END {print s+0}'
git grep -cE '@ts-(ignore|nocheck)' -- '*.ts' '*.tsx' | awk -F: '{s+=$2} END {print s+0}'
git grep -nE 'eslint-disable' -- '*.ts' '*.tsx' '*.js' '*.jsx' | grep -E 'no-floating-promises|exhaustive-deps|no-explicit-any|no-unsafe'
```

## Tests

- A test runner, a `test` script, CI running it on every PR, and the default branch passing.
- Each money, auth, and personal-data entry point has a test that asserts the outcome, including the refusal (a second account gets a 403 or 404). Hollow tests count as missing (`code-review`, Testing and Regression Review).
- Integration tests reach a real database and HTTP boundary for the paths that need them.
- `.only` committed (P2: the rest of the file is skipped); `.skip` and `todo` counted, each with a reason or not.
- Every journey in the surfaces map has an E2E spec with accessibility checks and a load scenario (`e2e-testing`, `load-testing`).
- Bug fixes come with tests: count the `fix:` commits that changed no test file.

```bash
git grep -nE '(it|test|describe)\.only\('
git grep -cE '(it|test|describe)\.skip\(|xit\(|xdescribe\(|test\.todo\(' | awk -F: '{s+=$2} END {print s+0}'
git grep -lE 'AxeBuilder|@axe-core'
# fix commits in the last six months that changed no test file
for c in $(git log --since='6 months ago' --format=%h -E --grep='^fix(\(.+\))?!?:'); do
  git show --name-only --format= "$c" | grep -qE '\.test\.|\.spec\.|__tests__/|/tests?/|e2e/' || echo "$c"
done
```

## Accessibility

For a project with a UI. The sweep finds leads; the axe checks in the E2E specs and the manual audit (`../../../coding/skills/accessibility.md`) decide.

- No automated accessibility checks in the E2E specs.
- Images without `alt`, click handlers on `div` or `span` with no role or keyboard support, focus outlines removed with nothing in their place, zoom disabled.

```bash
git grep -nE '<img ' -- '*.tsx' '*.jsx' '*.html' | grep -v 'alt='
git grep -nE '<(div|span|li)[^>]*onClick' -- '*.tsx' '*.jsx'
git grep -nE 'outline: *none|outline-none|user-scalable=no|maximum-scale=1'
```

## Setup And Operations

What every project that runs in production needs. With a stack profile, `project-setup`'s Check Mode covers these; without one, check each against the repository and, read-only, the GitHub settings.

- **CI:** every PR runs the install from the lockfile, the type check, the linter, and the unit tests, and the recent runs on the default branch pass.
- **The base branch:** a ruleset or branch protection requires a PR and the CI checks, and blocks force pushes. `CODEOWNERS` and a PR template exist when more than one person works on it.
- **Scanning:** secret scanning with push protection, Dependabot alerts and security updates (or OSV-Scanner), a dependency gate on PRs, and code scanning.
- **Config:** no tracked env file, a complete `.env.example`, and a named secrets store.
- **Monitoring:** error tracking on the server and the client, a structured logger at the boundaries, alarms on the paths that can fail, a dashboard, and cost alerts (`monitoring`).
- **Recovery and edge:** database backups with point-in-time recovery, a restore that has been tested, deletion protection, the firewall's managed rules and rate limits, and an origin that answers only through the edge (`infra-review`).
- **Environments:** a staging environment with its own database. Staging that points at the production database is P1.
- **Delivery:** migrations in the repository, a rollback path (`deploy-rollback`), and versioned releases (`release`).
- **Docs:** a README that says how to run, test, and deploy; API docs for public endpoints; feature docs; an `AGENTS.md` for coding agents.
- **Data:** an inventory of the personal data stored, with a retention rule; SEO basics on public pages (`project-setup`).

```bash
gh repo view --json visibility,defaultBranchRef --jq '.visibility, .defaultBranchRef.name'
gh api repos/{owner}/{repo}/rulesets --jq '.[].name'
gh api repos/{owner}/{repo}/branches/<base>/protection   # 404: unprotected, or the token cannot read it; say which
gh api repos/{owner}/{repo} --jq '.security_and_analysis'
gh api -i repos/{owner}/{repo}/vulnerability-alerts | head -1   # 204: Dependabot alerts are on
gh run list --branch <base> -L 5
ls .github/workflows .github/dependabot.yml .github/CODEOWNERS CODEOWNERS .github/pull_request_template.md 2>/dev/null
```

## Smart Contracts

Only check that the safety net exists, and hand the audit itself to `solidity-audit`: unit, fuzz, and invariant tests (`../../../coding/skills/solidity-testing.md`), Slither in CI, an invariant registry, and an audit report for deployed contracts that hold value.
