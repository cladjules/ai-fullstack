# Skill: Web Testing

## Purpose

Give an AI assistant focused testing guidance for TypeScript, Node.js, React, and Next.js App Router projects. Use this for unit, component, integration, Server Action, API route, browser E2E, and functional regression tests. Load `$load-testing` for capacity or concurrency testing and `$regression-testing` for a dedicated regression plan.

---

## 1. Testing Mandate

- Tests are not optional. Every new function, hook, Server Action, component, or web feature must ship with a relevant test in the same turn.
- Always ask: "What test covers this?" If none exists, write it.
- Treat a failing or missing test as a blocker, not a follow-up.
- Every new feature must include an updated or added unit test. Integration tests, E2E tests, type checks, and builds are useful but do not replace the unit-test requirement.
- Every bug fix must include a regression test that fails for the reported scenario before or alongside the fix. Put it at the lowest stable layer that proves the broken invariant.

---

## 2. TypeScript and Node.js Unit Tests

Tooling: Vitest is preferred for ESM and Next.js projects. Use Jest only when the project already standardizes on it.

- Test pure functions with happy paths, edge cases, invalid input, and boundary values.
- Keep test files under the repository root `__tests__/` directory, mirroring source areas as needed: `src/utils/format.ts` -> `__tests__/utils/format.test.ts`.
- Use `describe` blocks to group related cases.
- Write `it` / `test` names as readable requirements.
- Mock databases, APIs, SDKs, queues, storage, and email providers at the module boundary with `vi.mock` / `jest.mock`.
- Never mock the module under test or logic it owns: a test that asserts what its own mock returns proves nothing.
- Assert the result or the stored effect. Asserting that a mock was called is the test only when the call is the behavior (an email sent, an event published), and then assert its arguments.
- Make each mock fail the way the real dependency can (an error, a timeout, an empty result) in at least one test, so the failure path is covered.
- A test with the database or queue mocked is a unit test. The integration test for that boundary runs against the real thing (a test database, a local queue).
- Keep tests deterministic. Avoid live network calls, uncontrolled `Date.now()`, `Math.random()`, timers, or shared state.

```ts
// utils/format.test.ts
import { describe, expect, it } from "vitest";
import { formatCurrency } from "./format";

describe("formatCurrency", () => {
  it("formats a positive integer in USD", () => {
    expect(formatCurrency(1000, "USD")).toBe("$1,000.00");
  });

  it("returns $0.00 for zero", () => {
    expect(formatCurrency(0, "USD")).toBe("$0.00");
  });

  it("handles negative amounts", () => {
    expect(formatCurrency(-50, "USD")).toBe("-$50.00");
  });
});
```

---

## 3. React Component Tests

Tooling: React Testing Library plus Vitest or Jest.

- Test behavior: what the user sees and does. Avoid asserting implementation details such as internal state or refs.
- Wrap components in required providers through a shared `renderWithProviders` helper.
- Prefer accessible queries: `screen.getByRole`, `getByLabelText`, `getByText`.
- Use `data-testid` sparingly, only where accessible queries are impractical.
- Simulate interactions with `userEvent`, not `fireEvent`.
- Cover loading, empty, error, disabled, permission-denied, and success states for data-fetching or workflow components.

```tsx
// components/Button.test.tsx
import { render, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { expect, it, vi } from "vitest";
import { Button } from "./Button";

it("calls onClick when clicked", async () => {
  const handleClick = vi.fn();
  render(<Button onClick={handleClick}>Submit</Button>);

  await userEvent.click(screen.getByRole("button", { name: /submit/i }));

  expect(handleClick).toHaveBeenCalledOnce();
});
```

---

## 4. Next.js Server Actions and API Routes

Tooling: Vitest plus `msw` for HTTP where useful. Use `httpyac` for HTTP endpoint request tests. Test Server Actions as direct async functions.

- Test Server Actions by calling them directly and asserting the typed result shape.
- Cover both `{ success: true }` and `{ success: false }` branches.
- Mock database calls with dependency injection or module mocks.
- Assert authentication, authorization, validation, and error sanitization.
- For API routes, use `NextRequest` / `NextResponse` directly or a lightweight test HTTP client.
- For HTTP endpoints, write `httpyac` tests that exercise the real request/response contract.
- Store `httpyac` files locally, for example under `docs/http/`, `docs/httpyac/`, `http/`, or the closest existing project convention.
- Cover happy path, auth failures, validation failures, and important error cases.
- For error responses, assert the body contains a safe user-facing message and does not include internal details such as stack traces, SQL fragments, database connection strings, filesystem paths, provider debug payloads, or secret-like values.
- Add a package script for running `httpyac` when package scripts exist, such as `"test:http"` or `"test:httpyac"`.
- Do not rely on UI tests to prove server-side authorization; test the server boundary itself.

---

## 5. End-to-End Tests

Tooling: Playwright.

- Cover every user journey with a spec: sign-up, login, onboarding, checkout, settings, core creation/editing flows, and admin-only paths. The daily runs a scored subset (see `../../testing/regression-testing/SKILL.md`, Daily And Manual Suites).
- Run E2E tests against a dedicated test environment with seeded data.
- Use accessible selectors: role, label, text. Use `data-testid` only when needed for stable non-accessible targets.
- Assert visible outcomes and persisted effects, not internal implementation details.
- Keep E2E tests independent: each test sets up and tears down its own state.
- Use Playwright workers and sharding to parallelize functional coverage, not as a substitute for a controlled load model. Give parallel workers unique accounts and mutable records.

```ts
// e2e/auth.spec.ts
import { expect, test } from "@playwright/test";

test("user can log in with valid credentials", async ({ page }) => {
  await page.goto("/login");
  await page.getByLabel("Email").fill("user@example.com");
  await page.getByLabel("Password").fill("password123");
  await page.getByRole("button", { name: /log in/i }).click();

  await expect(page).toHaveURL("/dashboard");
  await expect(page.getByText("Welcome back")).toBeVisible();
});
```

---

## 6. Regression Coverage

- Map each change to the existing behavior it could break: callers, contracts, schema/data, cache invalidation, background jobs, permissions, UI states, and deployment order.
- Prefer focused unit or integration regression tests over adding every historical bug to one slow E2E suite.
- Use Playwright for cross-boundary regression and critical user journeys. Add visual snapshots only for intentionally stable layouts and review every baseline update.
- For migrations, derived data, and backfills, test mixed old/new data, idempotent resume, reconciliation, partial completion, and rollback behavior.
- For performance-sensitive paths, cover them in the daily load smoke with explicit thresholds; use the load-testing skill for workload design.
- Treat flaky tests as defects. Do not hide them with unlimited retries or silently update snapshots.

---

## 7. Load-Test Boundary

- Functional E2E answers whether a journey works; load testing answers whether it remains correct and responsive at a defined workload.
- Use k6 for high-volume protocol traffic and a smaller Playwright cohort for real browser journeys under that traffic.
- Do not generate uncontrolled traffic or run stress/spike/soak tests against production without explicit approval.
- A changed hot path should trigger a load-impact decision: no load test needed, a place in the daily load smoke, or a manual average/stress/soak run before release, with rationale.

---

## 8. Coverage and CI

- Maintain at least 80% line coverage, with 90%+ on business-critical paths.
- Run `vitest --coverage` in CI when coverage is configured.
- Block merging PRs that introduce untested paths in critical modules.
- Keep test runs fast: mock heavy I/O and keep unit tests small and deterministic.
- CI should run tests, type-checking, linting, and formatting checks before merge.
- Keep PR regression suites fast and deterministic; schedule larger browser matrices, load baselines, stress, spike, and soak tests outside the critical PR path unless a high-risk change requires them.
