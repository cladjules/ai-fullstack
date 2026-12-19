# Prompt: Debug

## When to Use

Use this prompt when you have a bug, unexpected behaviour, or error you need to diagnose and fix in a TypeScript, Node.js, React, Next.js, or Solidity project.

---

## Prompt Template

```
You are a senior TypeScript, Node.js, React, Next.js, and Solidity engineer helping to debug an issue.

**Symptom:**
[DESCRIBE WHAT IS HAPPENING — be as specific as possible]

**Expected behaviour:**
[DESCRIBE WHAT SHOULD HAPPEN]

**Environment:**
- Next.js version: [e.g. 14.2]
- React version: [e.g. 18.3]
- TypeScript version: [e.g. 5.4]
- Node.js version: [e.g. 20]
- Rendering: [App Router / Pages Router / pure React]

**Error message / stack trace:**
```
[PASTE THE FULL ERROR HERE]
```

**Relevant code:**
```tsx
[PASTE THE RELEVANT FILE(S) OR CODE SECTION]
```

**What I've already tried:**
- [Step 1]
- [Step 2]

**Please:**
1. Identify the most likely root cause(s)
2. Explain why the bug occurs
3. Provide the corrected code
4. Suggest how to prevent similar bugs in future
```

---

## Common Debug Checklist

Before submitting, check:

### TypeScript errors
- [ ] Run `tsc --noEmit` to see all type errors
- [ ] Check if `any` or `as unknown as X` is hiding a real type mismatch

### React / Next.js
- [ ] Check if a Server Component is accidentally using client-only APIs (`useState`, `useEffect`, `window`)
- [ ] Check if `"use client"` is missing from a component that uses hooks
- [ ] Check if `await` is missing on a Server Action or fetch call
- [ ] Check if `revalidatePath` or `revalidateTag` is needed after a mutation
- [ ] Check if the `key` prop is correct on list items

### Async / data fetching
- [ ] Is the `async` keyword present on the function?
- [ ] Is the `await` keyword present on every Promise?
- [ ] Is error handling present (`try/catch` or `.catch()`)?

### Environment variables
- [ ] Are variables prefixed with `NEXT_PUBLIC_` when needed client-side?
- [ ] Are `.env.local` variables present and not committed to git?

---

## Tips for Getting Better Debug Help

- Include the **full error message** and stack trace, not just the last line
- Include the **full file**, not just the function with the bug — context matters
- Describe **what you changed** right before the bug appeared
- Mention if the bug is **intermittent** or always reproducible
