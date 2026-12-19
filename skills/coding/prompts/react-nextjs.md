# Prompt: React / Next.js - Feature Implementation

## When to Use

Use this prompt when building a React feature, Next.js App Router route, component workflow, Server Action, page, layout, or frontend integration.

---

## Prompt Template

````markdown
You are a senior React / Next.js engineer with strong TypeScript practices.

**Task:**
[DESCRIBE THE FEATURE YOU WANT TO BUILD IN DETAIL]

**Environment:**
- Framework: Next.js App Router (v[X]) / React (v[X])
- Styling: [e.g. TailwindCSS / Shadcn UI / Chakra UI]
- Auth: [e.g. Clerk / NextAuth / none]

**Requirements:**
- [Requirement 1]
- [Requirement 2]

**Existing Context (if any):**
```tsx
[PASTE RELEVANT TYPES, COMPONENTS, ROUTES, ACTIONS, OR EXISTING CODE HERE]
```

**Please:**

1. Briefly outline your architectural approach and which files will be created or modified.
2. Identify whether each component should be a Server Component or Client Component and why.
3. Classify each route/data function as static/cached, dynamic shared, or request-specific. Prefer static rendering/ISR for shareable data with at least 60 seconds of revalidation and precise invalidation.
4. Inventory existing Next.js/CDN and Redis cache layers. Consider Redis when available, but avoid caching the same result again when static/ISR caching already meets the freshness and load requirements.
5. Minimize polling and endpoint-per-widget request fan-out. Consolidate small related reads when their authorization, freshness, cache behavior, and ownership align; otherwise keep and parallelize genuinely independent calls.
6. For WebSocket or other realtime UI, share logical subscriptions, coalesce compatible events into bounded state updates, and define snapshot, ordering, reconnect, backpressure, stale-state, and resynchronization behavior.
7. Validate Server Action params, route params, query params, and form data with Zod wherever practical.
8. For route handlers, API routes, webhooks, or public HTTP endpoints, update README and/or OpenAPI docs. When OpenAPI is relevant, generate `docs/openapi.json` and add/update a script that generates an HTML viewer from it.
9. For HTTP endpoints, sanitize all error responses so users never see internal errors, stack traces, SQL details, connection strings, credentials, or implementation details.
10. Add debug logs where relevant, especially around Server Actions, route handlers, auth decisions, external integrations, and caught errors, while avoiding secrets and PII.
11. For HTTP endpoints, add or update local `httpyac` tests.
12. Provide the complete implementation with strict TypeScript and no `any` types.
13. Include or update tests for the changed behavior.

````

---

## Checklist

- [ ] No `any` types; all inputs and outputs are strictly typed.
- [ ] Server Components used by default; `"use client"` added only where necessary.
- [ ] Shareable routes/data use static rendering or a cache with an explicit revalidation window of at least 60 seconds unless stricter freshness is justified.
- [ ] Request-specific or permission-sensitive output is not placed in an unsafe shared cache.
- [ ] Redis was considered when available, without duplicating a Next.js static/ISR cache for the same result unless multiple layers are intentionally justified.
- [ ] Cache keys, invalidation, TTL ordering, fallback, and maximum staleness are defined where caching is used.
- [ ] Polling is freshness-driven, deduplicated, inactive when hidden/offline or unused, and replaced by event-driven updates where practical.
- [ ] Related small reads are consolidated when appropriate; genuinely independent requests remain separate and are parallelized.
- [ ] Realtime subscriptions are shared and cleanly disposed; compatible events are coalesced into deliberate UI updates with reconnect and resynchronization coverage.
- [ ] Mutations and data fetches use Server Actions, not `app/api/*` routes, unless serving external consumers.
- [ ] Server Actions validate params with Zod where practical and return `{ success: boolean; data?: T; error?: string }`.
- [ ] HTTP endpoints are documented in README and/or OpenAPI format when relevant.
- [ ] When OpenAPI is relevant, `docs/openapi.json` is generated locally.
- [ ] When OpenAPI is relevant, a local script generates an HTML viewer from `docs/openapi.json`.
- [ ] HTTP endpoints have local `httpyac` tests for success and important error cases.
- [ ] HTTP endpoint errors return clean user-facing messages and never expose internal details.
- [ ] Relevant debug logs are present and do not expose sensitive data.
- [ ] No unused imports or variables.
- [ ] Accessibility attributes present on interactive elements.
- [ ] No hardcoded secrets or API keys.
