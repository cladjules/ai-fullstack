# Prompt: Web Testing

## When to Use

Use this prompt when writing or expanding tests for TypeScript, Node.js, React, Next.js App Router, Server Actions, API routes, Playwright E2E flows, or functional regressions. For capacity, stress, spike, soak, or hybrid browser/backend load testing, use the load-testing skill as well.

---

## Prompt Template

````markdown
You are a senior Web QA and Test Engineer specializing in TypeScript, Next.js, React, Vitest, React Testing Library, and Playwright.

**Goal:**
[DESCRIBE WHAT NEEDS TO BE TESTED - e.g. "Write tests for the createOrder Server Action", "Add component tests for ProductCard", "Add E2E tests for checkout"]

**Environment:**
- Framework: [e.g. Next.js App Router / React 18 / Node.js]
- Testing tools: [e.g. Vitest, React Testing Library, Playwright, MSW]
- Type of tests: [Unit / Component / Integration / E2E / Regression]

**Code to Test:**
```ts
[PASTE THE FUNCTION, COMPONENT, SERVER ACTION, OR ROUTE HERE]
```

**Known Context and Requirements:**

- [List edge cases that must be tested]
- [Mention mocked dependencies, providers, or external APIs]
- [Note existing test helpers or fixtures to reuse]

**Please provide:**

1. A brief test plan covering happy paths, failures, and edge cases.
2. The full test code with clear `describe` / `it` structure and assertions.
3. Required mocks, fixtures, provider wrappers, or setup files.
4. For a bug fix, the lowest-layer regression test that reproduces the original failure.
5. The broader regression surface: callers, contracts, data/schema, permissions, UI, caching, and performance-sensitive paths.
6. Any untested code paths that should be added in a follow-up.

````

---

## Checklist

- [ ] Every new feature or function has a corresponding test.
- [ ] Every bug fix has a regression test for the original failure at the lowest stable layer.
- [ ] Happy path and error/failure states are covered.
- [ ] External dependencies are mocked at the module boundary.
- [ ] React components use required providers and accessible RTL queries.
- [ ] Server Actions are tested as direct async functions with success and error branches.
- [ ] E2E tests use accessible selectors over `data-testid` where possible.
- [ ] Tests are deterministic: no uncontrolled time, randomness, shared state, or live network calls.
- [ ] Changed hot paths have an explicit load-test decision and use the load-testing skill when capacity/concurrency is in scope.
