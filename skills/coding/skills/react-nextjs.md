# Skill: React / Next.js

## Purpose

Give an AI assistant focused guidance for React applications and Next.js App Router projects. Load [typescript.md](typescript.md) alongside this skill for all TypeScript rules, runtime validation, tooling, and shared type guidance.

---

## 1. React Architecture

- Define component boundaries, route changes, data flow, server/client boundaries, and user-facing states before implementing.
- Define Server Actions, API endpoints for external consumers, parameters, responses, and errors before implementing.
- The frontend should call Server Actions for mutations and client-triggered data changes; reserve API routes for external consumers such as webhooks, third-party integrations, and public APIs.
- Identify whether each component should be a Server Component or Client Component before coding.
- List external UI, state, data-fetching, and validation dependencies and justify their use.

---

## 2. Modern React Patterns

- Use functional components only; no class components.
- Build small, focused components in separate files. Share styles, helpers, and components when reuse is real.
- Custom hooks go in `hooks/` and are prefixed with `use`.
- Lift state only as high as necessary. Avoid prop drilling beyond two levels; prefer context or a state manager when shared state is genuinely needed.
- Use semantic HTML and ARIA attributes for accessibility.
- Keep styles in CSS files, CSS modules, Tailwind, Chakra UI, or the project's theme system. Avoid extensive inline styles.

---

## 3. Next.js App Router

- Use the **App Router** (`app/` directory) for all new Next.js projects.
- **RSC first** - every component is a Server Component unless it needs interactivity (`"use client"` sparingly).
- **Data on the server** - fetch data in Server Components or via Server Actions.
- **Server Actions over API routes** - the frontend must call Server Actions for all mutations and client-triggered data fetches. Do not create Next.js API routes (`app/api/*`) for frontend-only behavior. API routes are only for external consumers.
- **Static by default for shareable data** - non-user-specific routes and data should use prerendering/static rendering or a Next.js cache with an explicit revalidation window of at least 60 seconds unless the freshness requirement demands otherwise. Prefer a longer window plus targeted invalidation when changes are known.
- Detect the project's Next.js version and caching model before choosing APIs. With Cache Components, use `use cache`, `cacheLife`, and tags; on the previous model, use the supported route/fetch revalidation APIs. Do not copy incompatible caching patterns between versions.
- Keep authentication-, cookie-, header-, permission-, or request-specific data outside shared static cache scopes. Pass only safe result-shaping values into parameterized cached functions.
- Place shared UI in `components/`; co-locate page-specific UI inside the route segment folder.
- Use `next/image` for images and `next/font` for fonts.
- **Next Dev Tools** - when starting work on a Next.js project, always call the `init` tool from next-devtools-mcp first.

---

## 4. Server Actions

- Validate Server Action params and `FormData` with Zod where possible; use [typescript.md](typescript.md) for the shared validation rules.
- **Never throw** - always wrap the body in a try/catch and return a typed result shape: `{ success: boolean; data?: T; error?: string }`.
- Log the real error server-side inside the catch block; only return a clean, user-safe `error` string to the client.
- Revalidate affected paths or tags after successful mutations.

```tsx
"use server";

import { revalidatePath } from "next/cache";
import { z } from "zod";

const CreatePostSchema = z.object({
  title: z.string().min(1).max(160),
});

type ActionResult<T = undefined> =
  | { success: true; data: T }
  | { success: false; error: string };

export async function createPost(
  formData: FormData,
): Promise<ActionResult<{ id: string }>> {
  try {
    const parsed = CreatePostSchema.safeParse({
      title: formData.get("title"),
    });

    if (!parsed.success) {
      return { success: false, error: "Invalid post data" };
    }

    const post = await db.post.create({ data: parsed.data });
    revalidatePath("/posts");

    return { success: true, data: { id: post.id } };
  } catch (err) {
    console.error("[createPost] failed", err);
    return { success: false, error: "Failed to create post" };
  }
}
```

---

## 5. Endpoint & API Documentation

- For Next.js API routes, route handlers, webhooks, and other HTTP endpoints, document every endpoint in `README.md` and/or OpenAPI format when relevant.
- Reserve API routes for external consumers; when they exist, include method, route, auth, request schema, response schema, errors, revalidation behavior, and side effects.
- Sanitize all HTTP endpoint errors before returning them. Never expose raw internal errors, stack traces, SQL errors, database connection strings, credentials, provider responses, filesystem paths, or implementation details.
- Log the real internal error server-side, then return a stable, user-facing error message.
- When OpenAPI is relevant, add or update a local helper that generates `docs/openapi.json`, such as `scripts/generate-openapi.ts` or the closest project convention.
- Add or update a local helper that generates an HTML viewer from `docs/openapi.json`, such as `scripts/generate-openapi-html.ts`, outputting `docs/openapi.html` or the closest project convention.
- Add package scripts for both helpers when package scripts exist, such as `"docs:openapi"` and `"docs:openapi:html"`.
- Write `httpyac` tests for route handlers, API routes, webhooks, and other HTTP endpoints.
- Store `httpyac` tests locally, for example under `docs/http/`, `docs/httpyac/`, `http/`, or the closest existing project convention.
- Cover happy path, auth failures, validation failures, and important error cases.
- In `httpyac` error tests, assert that responses contain safe user-facing messages and do not expose SQL fragments, connection strings, stack traces, file paths, or secret-like values.
- When Server Actions are the public integration surface for internal frontend workflows, document the user-facing workflow in `README.md` only when it helps future maintainers; do not force OpenAPI for non-HTTP Server Actions.

---

## 6. Performance

- Classify every route and expensive data function as static/cached, dynamic shared, or request-specific. Record the freshness requirement and invalidation trigger.
- Prefer static generation or ISR for public/shareable output. A 60-second revalidation interval is the normal minimum; use minutes, hours, or on-demand tag invalidation when the product tolerates it.
- After mutations, invalidate the narrowest relevant cache tag or path. Use immediate invalidation for read-your-own-writes flows and stale-while-revalidate behavior when brief staleness is acceptable.
- Inventory the browser/CDN, Next.js route/data, in-process, and Redis layers before adding a cache. If Next.js static/ISR caching already protects the same query at the required freshness, do not add Redis by default.
- If Redis is available, explicitly evaluate it for expensive dynamic/shared data, multi-instance reuse, coordination, locks, or rate limits that static rendering does not cover. Include every tenant, locale, permission, and query input that changes the result in the cache key.
- If multiple cache layers are intentional, document cache ownership, TTL ordering, invalidation propagation, failure behavior, and maximum staleness. Avoid independent layers whose TTLs compound.
- Parallelize independent server-side fetches and eliminate request waterfalls. Do not create internal HTTP hops from Server Components to the same application's route handlers when the data function can be called directly.
- Minimize client polling. Prefer cache invalidation or a shared realtime subscription when changes can be pushed; when polling is required, deduplicate it, pause it while hidden or offline, back off after failures, cancel stale requests, and stop it when the data is no longer needed.
- Avoid endpoint-per-widget request fan-out. When small related values are always consumed together and share authorization, freshness, and cache behavior, use one purpose-built server-side data function or aggregate endpoint that selects only the required fields. Keep independent contracts when their permissions, ownership, reuse, or refresh cadence genuinely differ.
- Share each logical WebSocket subscription instead of opening one connection per component. Accumulate and deduplicate compatible events, apply state changes in a single update at an intentional cadence, and reserve immediate updates for events whose UX or correctness requirements demand them.
- Realtime UI flows must handle initial snapshots, ordered/versioned deltas, reconnect/resume, backpressure, stale-state indication, cleanup, and full resynchronization without refetching the entire page for every message.
- Optimize React components using `useMemo` and `useCallback` only when they prevent meaningful work or stabilize important references.
- Use `Suspense`, streaming, and lazy loading where they improve perceived performance.
- Cache expensive computations and server data only with explicit keys, freshness, privacy, and invalidation behavior.
- Avoid shipping unnecessary client JavaScript; prefer Server Components for static or data-only UI.

---

## 7. Security

- Never expose database access directly to the frontend.
- Never expose secret env vars to the browser. In Next.js, only use `NEXT_PUBLIC_` for values that must be available in client bundles.
- Prevent fetching PII or user info unless strictly for the specific logged-in user.
- Protect admin actions and APIs behind a JWT token with an admin role or an API key.
- Implement CSP and proper security headers.
- Frontend errors must be clean and readable; never show raw database, connection, or stack errors to users.

---

## 8. Logging, Analytics & Env Vars

- Add detailed server-side debug logs without PII or sensitive data.
- Add debug logs around Server Actions, route handlers, external integrations, revalidation, auth/permission failures, and unexpected caught errors when they help diagnose production issues.
- Prefer the project's existing logger. If none exists, use a small server-side logging helper before spreading raw `console.*` calls across the codebase.
- Include stable context such as action/route names, request ids, user ids only when safe and necessary, sanitized resource ids, and error codes.
- Never log secrets, credentials, tokens, connection strings, raw PII, full request bodies, or sensitive provider payloads.
- Avoid client-side debug logs unless they are temporary or gated behind an explicit debug flag.
- Suggest monitoring tools where appropriate; integrate Sentry for frontend applications when error visibility matters.
- For public analytics keys, use the framework's public env mechanism intentionally and document that the value is client-visible.
- Document every new env var in `.env.example`, `README.md`, and `AGENTS.md` when those files exist.

---

## 9. SEO and Discoverability

Every public site ships these. They are checked every day by the site checks in `$e2e-testing`.

- **Root metadata** in `app/layout.tsx`: `metadataBase` set to the production URL from an env var, a `title.template`, a default description, and default `openGraph` and `twitter` values (`twitter.card: "summary_large_image"`). Set `lang` on `<html>`.
- **Every public page** exports `metadata` or `generateMetadata` with its own title (unique, about 60 characters at most), description (unique, about 70 to 160 characters), and `alternates.canonical`. Dynamic pages build them from the same data the page renders, through a deduplicated fetch or React `cache`, so the data is not loaded twice.
- **Social image:** a default `app/opengraph-image` (1200 × 630) and a route-level `opengraph-image.tsx` with `ImageResponse` where a page has its own visual (a product, an article). `twitter-image` falls back to it.
- **`app/robots.ts`:** on production, allow crawling, disallow the private areas (account, admin, checkout, `/api/`), and point to the sitemap with an absolute URL. On every other deployment, `disallow: "/"`. Decide from the deployment environment (for example `process.env.VERCEL_ENV === "production"`), never from the hostname.
- **`app/sitemap.ts`:** every public, indexable, canonical URL and nothing else: no redirects, no `noindex` pages, no private pages. Dynamic entries come from the data source with `lastModified`. Above 50,000 URLs, split it with `generateSitemaps`.
- **`llms.txt`:** every public site serves `/llms.txt` in the llmstxt.org format: an H1 with the site name, a one-paragraph summary in a blockquote, then H2 sections listing the key pages as links, each with a one-line description. Generate it in a route handler (`app/llms.txt/route.ts`, `text/plain; charset=utf-8`) from the same route list and data as the sitemap, so the two cannot drift. A site with documentation also serves `/llms-full.txt` with the full text of those pages.
- **Private and thin pages** (behind sign-in, search results, filtered lists) set `robots: { index: false }` in their metadata and stay out of the sitemap and `llms.txt`. `robots.txt` alone does not keep a page out of search: a disallowed URL can still be indexed from links, and a crawler only sees `noindex` on a page it may crawl.
- **Structured data:** the home page carries JSON-LD for `Organization` and `WebSite`. Content pages add the type that fits (`Product`, `Article`, `BreadcrumbList`, `FAQPage`) in a `<script type="application/ld+json">` built from the page's data, with `<` escaped as `<` after `JSON.stringify`.
- **Server HTML first:** titles, descriptions, canonicals, and the main content are in the HTML the server sends. Crawlers read that first; tags added only on the client may never be seen.
- **Page basics:** one `h1` per page, navigation through real `<a href>` links (`next/link`), descriptive link text, alt text on images (also an accessibility rule), a real 404 status for missing content (`notFound()`, never a 200 "not found" page), and permanent redirects for moved URLs (`permanentRedirect` or `redirects` in `next.config`).
- **Icons and manifest:** `app/icon`, `app/apple-icon`, and `app/manifest.ts`.
- **Several languages:** `alternates.languages` (hreflang) on every localized page, and each locale's page is canonical to itself.
- **A new public page** sets its own title, description, and canonical in the same change, and appears in the sitemap and `llms.txt` through the shared route list.
