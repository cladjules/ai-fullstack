# Skill: Drizzle ORM — TypeScript SQL with Optimized Queries

## Purpose

Give an AI assistant deep knowledge of Drizzle ORM for TypeScript: schema design, query optimization, index strategy, and migration best practices.

---

## 1. Schema Design

- Define schemas in dedicated files (e.g. `db/schema/users.ts`) using Drizzle's table builders.
- Export explicit TypeScript types inferred from the schema for use across the application.
- Use `$inferSelect` and `$inferInsert` instead of writing duplicate types by hand.
- Every Drizzle table must have explicit select and insert types exported from `types/`.
- Add relation variants for foreign-key-backed relationships with optional relation properties, for example `OrderWithRelations = Order & { user?: User }`.

```ts
import { pgTable, serial, text, timestamp } from "drizzle-orm/pg-core";

export const users = pgTable("users", {
  id: serial("id").primaryKey(),
  email: text("email").notNull().unique(),
  createdAt: timestamp("created_at").defaultNow().notNull(),
});

export type User = typeof users.$inferSelect;
export type NewUser = typeof users.$inferInsert;
```

---

## 2. Database Naming

- For Supabase/Postgres with Drizzle, use camelCase table, column, index, and field names.
- Do not use uppercase or snake_case database identifiers unless the existing schema already requires them.
- Enable RLS on every table. Add explicit policies only when the access model is known; do not add permissive policies by default.
- In application code, keep Drizzle field names camelCase (e.g. `userId`, `imageUrl`, `priceCents`).
- Prefer Drizzle schema as the source of truth for Postgres changes. Use Drizzle Kit commands instead of hand-writing migration SQL unless explicitly asked.

---

## 3. Query Optimization & Index Review

Every query must be reviewed against these rules before shipping:

- **Budget the database work** — for each affected request or job, record calls per operation, expected rate/concurrency, rows examined/returned, growth, latency target, and a low/medium/high risk weight. Use the weight to choose evidence depth; never invent timing estimates when a representative plan or measurement is unavailable.
- **Choose the read model first** — decide whether the request needs a live normalized query or should read a maintained aggregate/summary. Base the choice on read frequency, query cost, correctness, and acceptable staleness.
- **Index query patterns deliberately** — treat columns used in selective filters, joins, and ordering as index candidates, then account for table size, selectivity, existing composite indexes, and write cost. Verify important paths with a query plan instead of creating a single-column index for every predicate.
- **Bound collection reads** — apply `.limit()`, keyset pagination, or bounded batches to queries that can grow with table size. Unique lookups and aggregate-only queries do not need an artificial row limit.
- **Avoid unnecessary joins and fan-out** — do not join merely to retrieve a value already stored on the base row or to repeatedly calculate a hot aggregate. Consider a counter column or summary table when read savings justify its consistency cost.
- **Judge joins by plans, not a fixed count** — a selective indexed join may outperform multiple application queries. Split or precompute when `EXPLAIN` shows large intermediate results, repeated scans, poor cardinality, or costly sorts; do not create N+1 queries or inconsistent multi-query reads.
- **Select only needed columns** — avoid `select *` equivalents; use `.select({ id: users.id, email: users.email })` to reduce row size and enable index-only scans.
- **Composite indexes** — order columns to match equality prefixes, range predicates, ordering, and the database's left-prefix behavior. Selectivity alone is not a universal ordering rule.
- **Explain plans** — for non-trivial queries, note which index the planner should hit and flag sequential scans on large tables as risks. Use `EXPLAIN ANALYZE` only in a safe representative environment where executing the statement is acceptable.
- **Expose evidence when access is unavailable** — include the relevant Drizzle source and capture the generated statement and parameters with `.toSQL()` when that builder supports it, or with scoped test/logger instrumentation otherwise. Give the user sanitized SQL and a safe database-specific `EXPLAIN` command; do not guess at SQL that Drizzle has not actually generated.

```ts
// Good — indexed column, limited rows, only needed fields
const results = await db
  .select({ id: posts.id, title: posts.title })
  .from(posts)
  .where(eq(posts.userId, userId))
  .orderBy(desc(posts.createdAt))
  .limit(20);

// Bad — no limit, full row fetch
const all = await db.select().from(posts);
```

---

## 4. Proactive Index Planning

As each feature is built, update the Drizzle schema/source code and create the corresponding migration artifacts in the same change. Prefer the repository's migration generator, then review its SQL and metadata for scope and destructive statements.

```sql
-- Index included in the generated migration after review
CREATE INDEX CONCURRENTLY idx_posts_user_id ON posts(user_id);
CREATE INDEX CONCURRENTLY idx_posts_created_at ON posts(created_at DESC);
```

Document the rationale next to every index so future reviewers understand when it is safe to drop.

---

## 5. Aggregates, Ingestion & Backfills

- When a hot read repeatedly joins or aggregates stable historical data, compare the live query with storing the derived value on the owning table or in a dedicated summary table.
- Maintain derived data from webhooks, RPC/event consumers, or normal writes when the update is deterministic, inexpensive, and can be made idempotent. Use stable event identities to prevent duplicate updates.
- Use a cron/worker for expensive aggregation, slower freshness requirements, periodic provider sync, or reconciliation. Use bounded batches, durable cursors, locking, retries, and observability.
- Define the source of truth and consistency model for every derived value. Account for duplicates, out-of-order data, partial failure, concurrent writers, and hot-row contention.
- Any new or changed derived field requires an idempotent, resumable, rate-limited backfill plus reconciliation before reads switch to it.
- Keep backfill and cron work out of request handlers and short user-facing transactions.

---

## 6. Migrations

- Always create and commit the migration files required by an in-scope schema change. Use the repository's Drizzle generation command when available so SQL, journal, and snapshots stay consistent.
- A migration that is only on an open pull request's branch and has never run on a database (a preview deploy that does not run migrations never runs it) is still a draft. When the schema changes again before merge, delete that migration's SQL file, its snapshot, and its journal entry, merge the base branch, and generate again, so the pull request carries one migration in its final shape. A migration that has run on any database (merged into a branch that deploys, or applied by hand) is fixed: never edit, regenerate, or delete it; change the schema with a new migration.
- `drizzle-kit generate` asks whether a column, table, or enum was renamed when one diff both removes and adds them (columns in the same table). The question needs a terminal and has no flag or config answer, so a run without one fails on it ("Interactive prompts require a TTY terminal"). Never fake a terminal (`script`, `expect`, piped keystrokes): it answers blind. Generate in two steps instead: first with the new columns added beside the old ones, then with the old ones removed. Each diff only adds or only removes, so neither asks. A real rename, keeping the data under a new name, needs a person at a terminal to answer the question.
- Never use `drizzle-kit push` in a repository that keeps migration files; it bypasses the generated, reviewable migration history.
- Never apply a migration (`drizzle-kit migrate`, `npm run db:migrate`, or equivalents) unless the user explicitly authorizes that exact database mutation in the current turn.
- Do not hand-write migration SQL when the project generator is available. If generation is unavailable, follow the repository's existing migration format exactly and state the limitation.
- Review every generated migration for accidental `DROP`, destructive alteration, unrelated drift, unsafe locks, and missing indexes before committing it.
- Run migrations in CI against a test database before deploying to production.
- Use `CREATE INDEX CONCURRENTLY` for large tables to avoid locking.

---

## 7. Relations & Joins

- Declare relations with `relations()` for type-safe eager loading.
- Use `with` in `db.query.*` only for 1–2 levels deep; beyond that, split into separate queries.
- For each join, verify join-key indexes, expected one-to-one/one-to-many cardinality, row multiplication, selected columns, and whether an aggregate/read model would be cheaper for the required freshness.

```ts
import { relations } from "drizzle-orm";

export const usersRelations = relations(users, ({ many }) => ({
  posts: many(posts),
}));

// Safe eager load (shallow)
const user = await db.query.users.findFirst({
  where: eq(users.id, userId),
  with: { posts: { limit: 10, orderBy: desc(posts.createdAt) } },
});
```

---

## 8. Transactions

- Wrap multi-step mutations in `db.transaction()` to guarantee atomicity.
- Keep transactions short; do not perform external I/O (HTTP calls, file writes) inside a transaction block.

```ts
await db.transaction(async (tx) => {
  const [order] = await tx.insert(orders).values(orderData).returning();
  await tx
    .insert(orderItems)
    .values(items.map((i) => ({ ...i, orderId: order.id })));
});
```

---

## 9. Connection & Pool Management

- Use a singleton `db` instance (e.g. via `db/index.ts`) to avoid creating multiple pools.
- Configure pool size appropriate for the deployment environment (serverless vs. long-running server).
- Use `drizzle-orm/neon-serverless` or `drizzle-orm/postgres-js` matching the runtime; do not mix adapters.
