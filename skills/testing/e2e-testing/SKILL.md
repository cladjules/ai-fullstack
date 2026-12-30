---
name: e2e-testing
description: Use this skill when a feature adds or changes a user journey, or when the user asks to write, create, or generate an end-to-end (E2E) test plan / QA plan / manual verification plan for a feature. Writes the automated browser spec (with the project's chosen tool, for example Playwright) while the feature is built, with the automated accessibility checks (axe, keyboard, zoom, reduced motion) at each page and state, tagged for the daily subset or the manual suite, plus the manual plan — especially one spanning an app UI, a backend/DB, and a blockchain or other external system. Produces one markdown file per feature in a consistent format that maps each feature to concrete app-UI steps and where to verify correctness (DB queries + on-chain / external-platform inspection), and deliberately embeds links to external platforms (block explorers, dashboards, IPFS gateways, DEX/pool UIs, etc.) so a tester can click straight through.
---

# E2E Testing

Read the project's stack profile (`docs/stack.md`) before choosing tools. When it is missing or does not cover this area, run `project-setup` for that area rather than guessing.

## Overview

Generate durable, reviewable **end-to-end test plans** as markdown, one file per feature. Each plan
tells a tester exactly **what to do in the app UI** and **where to check that it worked** — in the
DB, on chain, and on any external platform. The signature of a good plan from this skill is that it
is **link-rich**: every place a tester would go look (a block explorer, a pool/DEX UI, an IPFS
gateway, a monitoring dashboard, an admin console) is a clickable link with the right cluster/network
query params, not just prose telling them to "go check the explorer."

Use this when the user asks to:
- write / create / generate an E2E (or QA, or manual verification) test plan for a feature,
- document how to test a feature across app + DB + chain,
- produce a set of per-feature testing docs.

It also owns the **automated spec** for a feature's user journey, including its automated accessibility checks. The spec is written in the same change as the feature, and the plan and the spec describe the same steps so they stay in sync. See "Automated spec" below.

## Core principles

1. **One file per feature.** Never bundle features into one file. Add a `README.md` index when there
   is more than one.
2. **Ground every claim in code.** Before writing, find the real endpoints, DTO field names, DB
   tables/columns, on-chain program/instruction names, and config/env flags. Cite them with
   repo-relative links and line numbers. Do not invent field names — grep for them.
3. **Maximize external links (the whole point).** Anywhere the tester verifies something outside the
   app, provide a direct URL. Prefer deep links with the correct network/cluster. If an exact address
   isn't known ahead of time, show the URL **pattern** with a `<PLACEHOLDER>` and tell them how to
   obtain the value (API field, DB column, or on-chain event). See the link reference below.
4. **Chain/external is source of truth; DB is a mirror.** Frame verification as: app action → DB row
   (indexer may lag) → external/chain confirmation, and assert the DB matches the external source.
5. **Call out gotchas.** Cluster/network differences, feature flags, indexer lag, values that are
   set elsewhere (e.g. on-chain, not via a backend endpoint), idempotency.
6. **Separate correctness, regression, and load.** The E2E plan proves a workflow and its persisted
   effects. Identify the regression tests that should protect it, and route capacity/concurrency
   testing to `../load-testing/SKILL.md` rather than multiplying browsers without a workload model.

## Workflow

1. **Identify the features.** If the user lists several, confirm the set and whether each is merged /
   on a branch / in progress. For features on another git branch, read them without switching:
   `git show <ref>:<path>`, `git grep <term> <ref>`, `git diff <base>...<ref> --stat`.

2. **Gather facts per feature** (delegate to parallel search agents for >2 features). For each,
   collect:
   - HTTP endpoints (method + path) and request/response DTO field names.
   - DB tables/columns read or written (+ which migration added them).
   - On-chain / external interaction: program + instruction (or external API/SDK call), which
     wallet/identity signs, which cluster/network, what accounts/PDAs/records are created.
   - Config/env flags that gate or enable it.
   - How a user triggers it from the app (required state/flags).

3. **Write one markdown file per feature** using the template below.

   For concurrency-sensitive features, also state whether they need only a functional concurrency
   case, a place in the daily load smoke, or a separate hybrid Playwright + protocol-load plan. Use the
   load-testing skill for workload, thresholds, safety limits, and observability.

4. **Write the index** (`README.md`) if there is more than one plan: a table of feature → plan →
   status, plus a short "relationships / don't-conflate" section, plus a general verification
   approach.

5. **Place the files.** Default to `docs/testing/` in the target repo unless the user says otherwise
   (`docs/testing/e2e-<feature>.md`). Follow the repo's existing docs conventions if it has them
   (check `AGENTS.md` / `CLAUDE.md`).

6. **Verify links resolve** where feasible. For URL patterns you can't fully resolve (unknown
   address), keep the `<PLACEHOLDER>` and say how to fill it. Flag any URL you're not certain about
   rather than presenting a guess as fact.

## Automated spec

When a feature adds or changes a user journey (sign-in, a payment or value transfer, a create/edit/delete flow, browsing a listing), write the automated browser spec in the same change as the feature, not afterward, with the accessibility checks below at each page and state it reaches.

- **Tool:** Playwright by default. Use another tool (for example Cypress) only when the project already runs it and has no plan to move; a project does not run two browser test tools. Follow `../../coding/skills/web-testing.md` for how to write it.
- **Playwright notes:**
  - A locator that matches several elements fails in strict mode, so text that appears twice needs `.first()` or a role locator.
  - Basic auth for a protected environment is `httpCredentials` with `send: "always"`, read from the environment, never written in a spec.
  - Injecting axe-core is an inline script, so a spec that runs axe needs `bypassCSP: true`.
  - Write failure messages as one line that names the problem; the daily report shows the first line of each error.
  - Use the JSON reporter in CI and read it for the daily report. No retries: fix or remove a flaky spec.
  - Include the specs in the project's type check, and put shared helpers (for example an axe helper) in `support/` so every journey spec reuses them.
- **Signed-in journeys:** a suite that only runs signed out leaves sign-up, the account area and every paid flow untested. Cover them without a person in the loop:
  - **Browser wallet:** expose a Node-side signer to the page as a browser wallet: an EIP-1193 provider announced through EIP-6963 and set on `window.ethereum` with `page.addInitScript`, answering `eth_requestAccounts`, `eth_chainId`, `personal_sign` and `eth_signTypedData_v4` from a signer (for example viem or ethers) exposed with `page.exposeFunction`. Announce it under a wallet name the auth modal lists (for example `MetaMask` with `rdns: "io.metamask"`) so it shows in the wallet picker, and refuse `eth_sendTransaction` unless the spec is a money flow. The private key never enters the page.
  - **Returning sign-in (the daily path):** the wallet uses a fixed test key, kept in the CI secrets store, and signs in as the same user every run, so a sign-in that only works for new users is caught. Use the accounts the stack profile's Test accounts row lists (user A for the daily, user B for cross-user checks and money flows); `project-setup` creates them when the row is empty.
  - **Sign-up (manual suite only):** the wallet generates a fresh key, so signing in through the app's "connect a wallet" path registers a brand-new user. That is a new user at the auth provider on every run, so these tests are never `@daily` (`../regression-testing/SKILL.md`, Daily And Manual Suites). Make the helper refuse a fresh key when the run is the daily (a variable its workflow sets, for example `E2E_SUITE=daily`), so a new sign-up test cannot slip into them.
  - **Email or social sign-in:** use the auth provider's test accounts listed in the stack profile (a fixed email with a fixed one-time code, for example Privy, Auth0 or Clerk test users) rather than a real inbox. Sign in once in a setup project, save `storageState`, and reuse it in the signed-in specs.
  - **Server-created wallets or profiles:** when signing in creates something on the server (an embedded wallet, a profile row), assert it in the UI, not only that the page loaded.
  - **Registration by email:** a brand-new address needs a real inbox (a mail-testing service). When the wallet path already covers registration, leave email sign-up to the manual plan.
  - **Tag test users:** start each run with a marker the app records (for example `?utm_source=e2e`), so test accounts can be told apart from real ones and cleaned up.
  - **Money flows** need a funded test account on a test network; add them after sign-in is covered, and never point them at production. They run in the manual suite only, from the funded account the stack profile names (user B by default). The daily gets only the unfunded user A's key.
- **Scope:** one spec per journey, covering the success path (the part that can be tagged `@daily`) and the most important failure (manual suite only). Keep it at the journey level; unit and API behavior belongs in the lower-layer tests that `coding` writes.
- **Same source as the plan:** derive the spec's steps from the plan's UI steps, and the assertions from the plan's "where to verify" checks that a browser or API call can make. What only a person can check (a block explorer, an external dashboard) stays in the manual plan.
- **Data and state:** use unique, run-scoped test data, clean up after the run, and never depend on another spec's leftovers. On a fixed account, change only what the next run can change again; a one-time change (accepting an invite, a first-time choice) belongs to a manual-suite test with a fresh account.
- **Where it runs:** the suite never runs per PR. The daily runs the `@daily` subset and the manual suite runs every spec; `../regression-testing/SKILL.md` (Daily And Manual Suites) says how the subset is scored and tagged, and which tests never join it (sign-ups, money flows, one-time changes). Score the journey when you write its spec, and add the tag when it makes the cut. A failing daily run notifies someone.
- **Prove a new or changed spec before merge:** run it against staging through the manual suite (its local script or its workflow, limited to that spec), and put the result in the PR's Proof table (see `../../reviews/pull-requests/SKILL.md`, Proof): a workflow run is a CI artifact, a local run is its runner's word. The PR's preview comment shows what changed on the page and, where the project runs the preview workflow (`project-setup`, Proof and test trust), a walkthrough: the spec's `@daily` tests run against the PR's preview with video on, each shown as a GIF, a CI artifact. It is recorded the first time the PR's specs change, and again when the PR carries the `walkthrough` label. A PR that adds a migration gets no walkthrough, because previews don't run migrations; its journeys are proven on staging after merge. After merge, the daily is its proof.
- **The preview bypass goes to the preview only:** when previews are protected, the E2E setup sends `VERCEL_AUTOMATION_BYPASS_SECRET` (or the host's equivalent) only to requests for the base URL's origin, for example with a `page.route` in a shared fixture, never as a header on every request, which would hand it to every third-party host the page loads.
- **Keep it honest:** a flaky spec is fixed or removed, not retried until it passes.
- **Prove the spec can fail:** a journey spec that passes against a broken feature is worse than no spec. Confirm each assertion fails when the behavior it checks is absent — by running it before the feature is wired up, or by naming the cheapest shortcut that would make it pass without the journey actually working (a stubbed success response, a DB write that never happens, a redirect that skips the step) and confirming the spec rejects it. See `../regression-testing/SKILL.md`, "Prove the Test Can Fail."

## Accessibility checks in every spec

The automated accessibility checks live in the journey specs, so coverage grows with the journeys and no page list has to be kept by hand. The WCAG rules they enforce, and the manual audit a person runs, are in `../../coding/skills/accessibility.md`.

At every page and state the journey reaches (a dialog or menu open, an error shown, a step completed):

- **Axe** with the WCAG 2.2 AA tags (`wcag2a`, `wcag2aa`, `wcag21a`, `wcag21aa`, `wcag22aa`), through the shared helper in `support/`. Fail on critical and serious violations, and list moderate ones as warnings in the report. The one-line failure message names the rule and the first selectors.
- **Keyboard:** Tab reaches every control in that state and focus never gets stuck. Escape closes a dialog or menu, and focus returns to what opened it.
- **Visible focus:** each focused control draws an outline or ring.
- **Zoom:** at a 320 px wide viewport, the same as 400% zoom, the page does not scroll sideways.
- **Reduced motion:** with reduced motion emulated, no animation keeps running.

Pages no journey reaches, such as legal and static pages, are covered by the site checks below.

## Site checks: every public route

One spec reads every public route from `sitemap.xml` and from the app's route list, so a route missing from the sitemap is caught too. It has two parts:

- **Accessibility** (manual suite): axe and the zoom check on each page.
- **SEO** (daily suite): plain HTTP, cheap and fast, so it belongs in the daily subset. It runs against production, because that is what search engines see, and sends only GETs to public pages. Use Playwright's `request` fixture rather than a browser page: it reads the HTML the server sends, which is what crawlers see first. Cap the pages per run (for example 500) and rotate a sample beyond the cap.

On each page:

- **Status:** 200, reached in at most one redirect. A sitemap URL itself never redirects.
- **Title and description:** present, unique across pages. Warn on a title over about 60 characters or a description outside about 70 to 160.
- **Canonical:** present, absolute, on the production host, pointing at the page itself or its intended URL, and that URL answers 200.
- **Indexable:** no `noindex` in `<meta name="robots">` or the `X-Robots-Tag` header, except on pages the app marks private on purpose; those are not in the sitemap either.
- **Social:** `og:title`, `og:description`, `og:image`, and `twitter:card` present, and the `og:image` URL answers 200 with an image content type.
- **Structure:** exactly one `h1`, and `lang` on `<html>`.
- **Structured data:** each `application/ld+json` block parses as JSON and has `@context` and `@type`.

Once per site:

- **`/robots.txt`:** 200; does not disallow `/` for `User-agent: *` on production; has a `Sitemap:` line with an absolute URL that answers 200.
- **`/sitemap.xml`:** 200 and valid XML; every `<loc>` is absolute, on the production host, and answers 200 directly, with no redirect and no `noindex`; warn on public routes from the app's route list that it leaves out.
- **`/llms.txt`:** 200; starts with an H1 and a blockquote summary; every link answers 200.
- **Previews and staging:** one preview or staging URL carries `noindex` (header or meta), and its `robots.txt` disallows `/`, so it can never be indexed.
- **Missing pages:** an unknown path answers a real 404, never a 200 "not found" page.
- **Canonical host:** HTTP and the other of apex or `www` reach the canonical HTTPS host in one permanent redirect.

Each failure is one line naming the page and the check, for example `/pricing: canonical points to https://staging.example.com/pricing`.

## Per-feature file template

Use this exact section skeleton (drop sections that truly don't apply, e.g. "Verify on chain" for a
non-blockchain feature):

```markdown
# E2E Test Plan — <Feature Name>

**Status:** <merged in `develop` | branch `<name>` | in progress>
**Ticket:** <TICKET-ID>   <!-- omit if none -->

## What it does

<2–5 sentences: the user-visible behavior and the mechanism. Name the key distinction(s) a tester
must not conflate.>

## Key files

| Concern | Path |
| --- | --- |
| <endpoint> | [path](repo-relative#Lnn) |
| <use case / service> | [path](repo-relative#Lnn) |
| <DB migration> | [path](repo-relative) |
| <feature doc> | [docs/features/<x>.md](...) |

## Config / preconditions

- <env vars / flags to enable, with exact names>
- <required role / state>
- <which cluster/network to run on and why>

## Test flow (app UI)

1. <action in the UI, with the endpoint it hits>
2. ...

## Verify in DB

​```sql
SELECT ... FROM <table> WHERE <key> = '<value>';
-- expect <assertion>
​```

## How to find <the external object>   <!-- when the tester needs an address/id to build a link -->

- **API:** `GET /v1/...` → `<field.path>`
- **DB:** `SELECT <col> FROM <table> WHERE ...;`
- **Chain/external:** emitted in `<Event>` / readable off `<account>`.

Then open it:
- **<Platform> (<network>):** `<deep-link URL with cluster param>`
- **<Explorer> (<network>):** `<deep-link URL>`

## Verify on chain / external

- Inspect the **`<instruction>` transaction** — confirm <field> equals <expected>. [<explorer link>]
- Inspect **<account/pool/record>** — confirm <state>. [<platform link>]

## Pass criteria

- <bullet list of clear pass/fail assertions, including negative tests>

## Regression coverage

- <lowest-layer automated tests that protect the behavior and any historical failure>
- <contract, visual, schema/data, permissions, or performance baseline affected by the feature>

## Load / concurrency follow-up   <!-- include when traffic or concurrency can change correctness -->

- **Capacity question:** <what workload or race must the system survive?>
- **Browser cohort:** <critical Playwright journey and bounded worker count>
- **Protocol load:** <API/event mix and target workload; link the separate load plan>
- **Correctness under load:** <persisted-state and reconciliation assertions>

## Gotchas

- <cluster/network differences, flags, indexer lag, values set elsewhere, idempotency>
```

## External-platform link reference

Always prefer a **deep link with the correct network** over a bare domain. Fill `<ADDRESS>`,
`<TXSIG>`, `<CID>` from an API field, DB column, or on-chain event and say which.

### Block explorers
| Target | URL pattern |
| --- | --- |
| Etherscan (mainnet) | `https://etherscan.io/address/<ADDRESS>` / `/tx/<TXHASH>` |
| Etherscan (Sepolia) | `https://sepolia.etherscan.io/address/<ADDRESS>` / `/tx/<TXHASH>` |
| Solscan (mainnet) | `https://solscan.io/account/<ADDRESS>` / `/tx/<TXSIG>` |
| Solscan (devnet) | `https://solscan.io/account/<ADDRESS>?cluster=devnet` / `/tx/<TXSIG>?cluster=devnet` |

On another chain, use its main explorer, with the network in the URL.

### Off-chain / infra
| Target | URL pattern |
| --- | --- |
| IPFS (public gateway) | `https://ipfs.io/ipfs/<CID>` or `https://<gw>/ipfs/<CID>` |
| IPFS (via `ipfs://` URI) | resolve `ipfs://<CID>` → `https://ipfs.io/ipfs/<CID>` |
| S3 object (console) | `https://s3.console.aws.amazon.com/s3/object/<bucket>?prefix=<key>` |
| CloudWatch logs | `https://<region>.console.aws.amazon.com/cloudwatch/...` |

> Extend this table for the project at hand — if it uses a DEX, oracle, aggregator, CDN, queue
> dashboard, or CMS, add the deep-link pattern for it. When in doubt about a project-specific
> platform URL, ask the user for one working example link and reuse its shape.

## Output checklist

- [ ] One file per feature at `docs/testing/e2e-<feature>.md` (kebab-case).
- [ ] `README.md` index present when >1 plan, with a feature→plan→status table.
- [ ] Every "Key files" path is a repo-relative link with a line number where useful.
- [ ] Every external verification step has a **clickable deep link** with the right network/cluster,
      or a URL pattern + how to fill the placeholder.
- [ ] DB queries are real (tables/columns verified against the schema).
- [ ] On-chain/external names (program, instruction, event, account) are real (verified in code/IDL).
- [ ] Negative tests and gotchas included.
- [ ] Regression coverage identifies the lowest reliable automated layer and affected baselines.
- [ ] The feature's journey has an automated spec in the same change, with its steps matching the plan, accessibility checks at each page and state, and its `@daily` tag decided by score (never on a sign-up, a money flow, or a one-time change to a test account).
- [ ] Concurrency-sensitive features have an explicit load-test decision; full load execution is
      delegated to the load-testing skill with bounded traffic and thresholds.
- [ ] Notes any value that is set outside the backend (e.g. on-chain-only config) so the tester knows
      where to set it.
