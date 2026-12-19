# Accessibility

Loaded by `coding` when a change builds or changes UI, and by `code-review` for diffs that touch UI. The automated checks (axe, keyboard, zoom, reduced motion) live in each journey's E2E spec (`e2e-testing`); the manual audit below is run when the user asks for an accessibility audit or a WCAG review.

Read the project's stack profile (`docs/stack.md`) before choosing tools. When it is missing or does not cover this area, run `project-setup` for that area rather than guessing.

## Goal

Make the UI usable by people who rely on keyboards, screen readers, magnification, and reduced motion, at the target WCAG level (default WCAG 2.2 AA). This skill holds the rules to build to and the manual audit. Do not change code unless asked. When `coding` loads this skill for a change in progress, building to these rules is part of the task.

## Where The Automated Checks Live

The automated checks run inside each journey's E2E spec, at every page and state the journey reaches: axe with the WCAG 2.2 AA tags, keyboard reachability and focus return, visible focus, a 320 px reflow check, and reduced motion. `../../testing/e2e-testing/SKILL.md` owns how they are written, and they follow the same daily and manual tiers as the rest of the suite (see `../../testing/regression-testing/SKILL.md`, Daily And Manual Suites).

Automated checks catch roughly 30–40% of issues. They are a floor, never proof of conformance, and they cannot judge whether a label or an alt text makes sense or how a screen reader reads the page. That is what the manual audit is for.

## WCAG Rules To Build To

Apply these while building UI, and check them in the manual audit.

**Keyboard & focus**
- Every interactive control is reachable and operable by keyboard; no keyboard traps (2.1.1, 2.1.2).
- Focus order is logical; a visible focus indicator meets contrast and is never removed (2.4.3, 2.4.7, 2.4.11).
- Custom widgets expose correct roles, states, and keyboard interaction per the WAI-ARIA Authoring Practices.

**Screen reader & semantics**
- Native HTML first; use ARIA only to fill gaps and never in a way that contradicts the element (4.1.2).
- Images have appropriate alt text; decorative images are hidden; icon-only buttons have accessible names (1.1.1).
- A control's accessible name contains its visible label, so voice-control users can say what they see (2.5.3).
- Headings, lists, landmarks, and tables are structurally correct; one `h1`; no skipped heading levels (1.3.1, 2.4.6).
- Dynamic updates use live regions where appropriate; client route changes move or announce focus (4.1.3).
- An open dialog hides the page behind it from screen readers and from the keyboard together, never one without the other.

**Forms**
- Every input has a programmatic label; errors are identified in text and associated with their field; required state and format are conveyed without relying on color alone (1.3.1, 3.3.1, 3.3.2, 3.3.3).

**Visual**
- Text contrast ≥ 4.5:1 (≥ 3:1 for large text); UI components and focus states ≥ 3:1 (1.4.3, 1.4.11).
- Content reflows at 320px width / 400% zoom without loss of content or function (1.4.10); nothing relies on color alone (1.4.1).
- Target sizes meet 2.5.8; content works in both orientations (1.3.4).

**Motion & media**
- `prefers-reduced-motion` is respected; no auto-playing motion longer than 5s without a pause control (2.3.3, 2.2.2); nothing flashes more than three times per second (2.3.1).
- Audio/video has captions and/or transcripts where applicable (1.2.x).

## Manual Audit

A person runs it on demand: before a big launch, when a client or a legal requirement asks for it, or about quarterly for a product with real users.

- **Scope:** the pages, flows, and components in scope, the target level (default WCAG 2.2 AA), and the stack (framework, component library, design system).
- **Start from the automated results:** read the latest E2E accessibility results and their warnings first, so the audit spends its time on what automation cannot see.
- **Screen reader:** walk the critical journeys with VoiceOver or NVDA. Check that names, roles, states, headings, errors, and live updates are announced and make sense in order.
- **Judgment:** check that alt text, labels, headings, link text, and error messages say something meaningful, not just that they exist.
- **Zoom and motion:** read through at 200% and 400% zoom, and with reduced motion turned on in the operating system.
- **Quick scans:** Lighthouse or pa11y can add a per-page view when the E2E specs do not reach a page.

## Output

Report findings first, ordered by severity (blocker → critical → serious → minor). Each finding includes:

- The WCAG success criterion and level, e.g. `1.4.3 Contrast (Minimum) — AA`.
- The component or page and a narrow selector / location.
- Who it affects and how (keyboard-only, screen reader, low vision, …).
- The concrete fix (semantic / ARIA / CSS change) and the method that found it (E2E check, screen reader, manual review).

Separate confirmed failures from items that still need manual verification, and list what could not be checked (for example, "no screen-reader pass was run"). Include a short conformance summary by criterion. When a finding can be caught automatically, propose adding the check to the journey's E2E spec so it cannot come back.
