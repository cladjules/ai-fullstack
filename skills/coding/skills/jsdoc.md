# Skill: JSDoc

## Purpose

Use this skill when adding or reviewing JSDoc comments in TypeScript codebases.

## Rules

- Add JSDoc only when it explains behavior, defaults, caveats, or usage that the TypeScript signature does not already convey.
- Prefer property-level comments for exported config, options, API payloads, and domain types.
- Keep comments concise and focused on what the code means operationally.
- Use `@default`, `@example`, `@note`, and `@deprecated` when they add real value.
- Use `@see` sparingly for stable references.
- Do not use `@param`, `@returns`, `@type`, or `@typedef`; TypeScript already covers those.
- Do not document obvious functions, simple getters, or code whose name and type are already clear.

## Tag Order

1. Description
2. `@default`
3. `@example`
4. `@note`
5. `@deprecated`
6. `@see`

## Examples

```ts
export type Options = {
  /**
   * Directory where generated files are written.
   * @default "dist"
   */
  outDir?: string;
};
```

```ts
/**
 * Convert an OpenAPI path to a JavaScript template string.
 * @example
 * `/users/{id}` becomes `` `/users/${id}` ``
 */
function toTemplatePath(path: string): string {
  return path.replaceAll("{", "${");
}
```
