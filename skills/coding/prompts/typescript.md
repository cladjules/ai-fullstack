# Prompt: TypeScript - Feature Implementation

## When to Use

Use this prompt when building a new TypeScript feature, module, script, library, Node.js service, shared package, or typed integration that is not primarily a React/Next.js UI task.

---

## Prompt Template

````
You are a senior TypeScript engineer.

**Task:**
[DESCRIBE THE FEATURE OR MODULE YOU WANT TO BUILD IN DETAIL]

**Environment:**
- Runtime: [e.g. Node.js 20 / Bun / browser / library]
- Package manager: [e.g. pnpm / npm / yarn / bun]
- Frameworks or libraries: [e.g. none / Express / Fastify / CLI]

**Requirements:**
- [Requirement 1]
- [Requirement 2]

**Existing Context (if any):**
```ts
[PASTE RELEVANT TYPES, SCHEMAS, OR EXISTING CODE HERE]
````

**Please:**

1. Briefly outline the architecture and which files will be created or modified.
2. Identify untrusted input boundaries and validate params with Zod wherever practical.
3. Provide the complete implementation with strict TypeScript and no `any` types.
4. For endpoints or public API surfaces, update README and/or OpenAPI docs. When OpenAPI is relevant, generate `docs/openapi.json` and add/update a script that generates an HTML viewer from it.
5. For HTTP endpoints, sanitize all error responses so users never see internal errors, stack traces, SQL details, connection strings, credentials, or implementation details.
6. Add debug logs where relevant, using the existing logger when available and avoiding secrets, PII, tokens, connection strings, and sensitive payloads.
7. For HTTP endpoints, add or update local `httpyac` tests.
8. Include or update tests for the changed behavior.

```

---

## Checklist

- [ ] No `any` types; all inputs and outputs are strictly typed.
- [ ] Untrusted params, config, env vars, or external payloads are validated with Zod where practical.
- [ ] Zod schemas are reused as the source of truth with `z.infer` when appropriate.
- [ ] Endpoints are documented in README and/or OpenAPI format when relevant.
- [ ] When OpenAPI is relevant, `docs/openapi.json` is generated locally.
- [ ] When OpenAPI is relevant, a local script generates an HTML viewer from `docs/openapi.json`.
- [ ] HTTP endpoints have local `httpyac` tests for success and important error cases.
- [ ] HTTP endpoint errors return clean user-facing messages and never expose internal details.
- [ ] Relevant debug logs are present and do not expose sensitive data.
- [ ] No unused imports or variables.
- [ ] No hardcoded secrets or API keys.
- [ ] Tests cover happy paths, invalid input, and edge cases.
```
