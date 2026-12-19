# Skill: TypeScript

## Purpose

Give an AI assistant deep, framework-agnostic TypeScript guidance for Node.js services, scripts, libraries, backend code, frontend-adjacent shared code, and any project that uses TypeScript.

---

## 1. Core TypeScript Principles

- **Strict mode** - always use `"strict": true` in `tsconfig.json`.
- **Type safety** - avoid `any` or `(as any)`; use `unknown` and narrow with type guards or schemas.
- **Prefer `type` over `interface`** for object shapes unless the shape must be extended through declaration merging or class-style implements patterns.
- **Immutability & Explicitness** - prefer `const`, `readonly`, explicit return types on public functions, and `let` only when mutation is required.
- **No `typeof` for known types** - never use `Parameters<typeof fn>[N]`, `ReturnType<typeof fn>`, or similar utility types when the actual type is known, importable, or can be named. Always import or define explicit named types. Reserve `typeof` only as a last resort for opaque third-party types with no exported equivalent.
- Create explicit types for each database schema, collection, API payload, config object, and domain model.
- **Centralized reusable types** - keep exported reusable/domain `type` and `interface` declarations in the project `types/` folder. Feature files, libraries, services, actions, and components should import those types directly from their owning `types/*` module instead of exporting duplicate type definitions. File-local, non-exported state/prop/helper types may stay colocated with their implementation.
- **Derive instead of duplicate** - if a feature type is the same as, or a subset/superset of, an existing domain type, reuse the domain type directly or derive it with `Pick`, `Omit`, intersections, or relation variants. Do not create parallel hand-written shapes when an existing domain type already models the data.
- **Direct imports - strict rule, no exceptions** - always import directly from the file that owns the symbol. Never import a symbol through a barrel (`index.ts`) or intermediate re-export file unless that barrel is the deliberate public API boundary.
- **Top-level imports** - keep all static `import` declarations at the top of the file. Never place imports inside functions, branches, callbacks, or other blocks; use dynamic `import()` only when lazy loading is explicitly needed.
- **Prefer `undefined` over `null`** - avoid `null` for absent optional values when possible. Prefer optional properties like `itemId?: string` over `itemId: string | null`, unless an external API, database schema, or protocol explicitly requires `null`.
- Export types alongside their implementations when the implementation owns the public type.

```ts
// Prefer type aliases for object shapes
type User = { id: string; email: string };

// Use discriminated unions for state machines
type RequestState<T> =
  | { status: "idle" }
  | { status: "loading" }
  | { status: "success"; data: T }
  | { status: "error"; error: Error };
```

---

## 2. Zod & Runtime Validation

- Use **Zod** for params validation as much as possible, especially at untrusted input boundaries.
- Validate request bodies, query params, route params, webhooks, form data, CLI args, environment variables, config files, and external API responses before passing data into core logic.
- Prefer `schema.safeParse(input)` at boundaries so failures can be returned as clean, typed errors instead of uncaught exceptions.
- Infer TypeScript types from Zod schemas with `z.infer<typeof Schema>` when the schema is the source of truth. Do not hand-write duplicate types for the same shape.
- Normalize and coerce values at the boundary with Zod where appropriate, then pass validated typed objects into internal functions.
- Keep core business functions typed and simple: they should accept already-validated values instead of repeatedly parsing the same payload.
- Avoid running Zod validation inside hot loops once data has already been validated.

```ts
import { z } from "zod";

const CreateUserParamsSchema = z.object({
  email: z.string().email(),
  name: z.string().min(1).max(120),
});

export type CreateUserParams = z.infer<typeof CreateUserParamsSchema>;

type ParseCreateUserParamsResult =
  | { success: true; data: CreateUserParams }
  | { success: false; error: string };

export function parseCreateUserParams(
  input: unknown,
): ParseCreateUserParamsResult {
  const parsed = CreateUserParamsSchema.safeParse(input);

  if (!parsed.success) {
    return { success: false, error: "Invalid user params" };
  }

  return { success: true, data: parsed.data };
}
```

---

## 3. Environment Variables & Config

- Validate environment variables and runtime config through a Zod schema during startup or module initialization.
- Export a typed `env` or `config` object and use that throughout the codebase instead of reading `process.env` in many places.
- Never expose secret values through client-public environment variables or generated frontend bundles.
- Whenever a new env var is introduced, update `.env.example`, `README.md`, and `AGENTS.md` when those files exist.
- The code and `.env.example` must always use the same variable name; mismatches cause silent runtime failures.

```ts
import { z } from "zod";

const EnvSchema = z.object({
  NODE_ENV: z.enum(["development", "test", "production"]).default("development"),
  DATABASE_URL: z.string().url(),
});

export const env = EnvSchema.parse(process.env);
```

---

## 4. Endpoint & API Documentation

- When adding or changing HTTP endpoints, webhooks, RPC handlers, SDK-facing functions, or public API surfaces, document them in `README.md` and/or OpenAPI format when relevant.
- For all HTTP endpoints, including Express, Fastify, Hono, Node HTTP handlers, webhooks, and RPC-over-HTTP handlers, sanitize error responses before returning them.
- Never expose raw internal errors, stack traces, SQL errors, database connection strings, credentials, provider responses, filesystem paths, or implementation details in HTTP responses.
- Log the real internal error server-side, then return a stable, user-facing error message such as `"Something went wrong"` or a domain-specific safe message.
- Prefer OpenAPI for HTTP APIs consumed outside the codebase or by multiple clients.
- Keep endpoint docs close to the implementation source when practical, but also generate local repository artifacts for consumers.
- When OpenAPI is relevant, add or update a local helper that generates `docs/openapi.json`, such as `scripts/generate-openapi.ts` or the closest project convention.
- Add or update a local helper that generates an HTML viewer from `docs/openapi.json`, such as `scripts/generate-openapi-html.ts`, outputting `docs/openapi.html` or the closest project convention.
- Add package scripts for both helpers when package scripts exist, such as `"docs:openapi"` and `"docs:openapi:html"`.
- Document method, path, auth, params, request body, response shape, errors, and side effects.
- Write `httpyac` tests for HTTP endpoints and store them locally, for example under `docs/http/`, `docs/httpyac/`, `http/`, or the closest existing project convention.
- Cover at least the happy path and important auth, validation, and error cases in `httpyac` files.
- In `httpyac` error tests, assert that responses contain safe user-facing messages and do not contain internal details such as SQL fragments, connection strings, stack traces, file paths, or secret-like values.
- Add a package script for running `httpyac` when package scripts exist, such as `"test:http"` or `"test:httpyac"`.
- If Zod schemas define endpoint inputs or outputs, reuse those schemas as the source for validation and OpenAPI JSON generation where practical.

---

## 5. Logging & Debugging

- Add debug logs where they help diagnose real behavior: request entry points, validation failures, branch decisions, external API calls, database operations, background jobs, retries, and caught errors.
- Prefer the project's existing logger. If none exists, use a small local logging helper before spreading raw `console.*` calls across the codebase.
- Include stable context such as operation names, resource ids, correlation/request ids, and sanitized error codes.
- Never log secrets, credentials, tokens, connection strings, raw PII, full request bodies, or sensitive provider payloads.
- Keep logs structured when the project logger supports it.
- Do not add noisy logs inside hot loops or high-frequency render paths unless they are gated behind an explicit debug flag.

---

## 6. Tooling & CI

- Install and configure `eslint`, `prettier`, and `husky` in every TypeScript project.
- Configure `husky` pre-commit hooks to run `npm run type-check`, `npm run lint`, and `npm run pretty`; only skip `type-check` when the repository has no `.ts` or `.tsx` files.
- Ensure `package.json` exposes `lint`, `pretty`, and `type-check` scripts so local hooks and CI run the same commands.
- Add a GitHub Actions workflow named `PR checks` that runs on `pull_request` for every branch and executes `npm i`, `npm run lint`, `npm run pretty`, and `npm run type-check`.
