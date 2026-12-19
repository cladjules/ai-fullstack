# Prompt: Drizzle ORM — Query Implementation & Index Review

## When to Use

Use this prompt when writing or reviewing Drizzle ORM queries, designing schemas and their generated migration artifacts, or investigating slow queries in a TypeScript project.

---

## Prompt Template

````markdown
You are a senior TypeScript backend engineer specialising in Drizzle ORM and SQL query optimization.

**Task:**
[DESCRIBE WHAT YOU NEED — e.g. "Write a paginated query for posts filtered by userId and tag", "Review this query for performance", "Design the schema for an orders table"]

**Database:** [e.g. PostgreSQL 16 / MySQL 8 / SQLite]
**Drizzle adapter:** [e.g. drizzle-orm/postgres-js / drizzle-orm/neon-serverless]

**Existing Schema (if any):**
```ts
[PASTE YOUR DRIZZLE TABLE DEFINITIONS HERE]
```

**Query or developer-provided migration to review (if any):**

```ts
[PASTE EXISTING QUERY OR MIGRATION HERE]
```

**Please:**

1. Write or refactor the query using Drizzle ORM's type-safe query builder.
2. Decide whether the result should be queried live or maintained as a derived aggregate/read model based on cost, freshness, and correctness.
3. Review query count, cardinality, join fan-out, selected columns, bounds, and representative query plans. Do not split or reject joins based on count alone.
4. Identify indexes that match real filter/join/order patterns, accounting for selectivity, existing composite indexes, ordering, and write cost.
5. Create the migration artifacts for schema changes with the repository's generator, review all generated SQL and metadata, and include justified indexes. Do not apply the migration to a database.
6. If derived data is appropriate, choose write/ingestion-time or cron maintenance and include idempotency, reconciliation, rollout, and a resumable batched backfill.

````

---

## Checklist

- [ ] Important filter, join, and ordering patterns have justified indexes and representative plans when practical.
- [ ] Collection reads are bounded with a limit, keyset pagination, or batched cursor.
- [ ] Only required columns are selected (no `SELECT *` equivalent).
- [ ] Join cardinality and intermediate row counts were evaluated; no N+1 query pattern was introduced.
- [ ] Live query versus stored aggregate/read model was decided from freshness, cost, and consistency requirements.
- [ ] Derived data has an idempotent ingestion/cron update path, reconciliation, and resumable backfill when applicable.
- [ ] Multi-step mutations are wrapped in `db.transaction()`.
- [ ] Schema types use `$inferSelect` / `$inferInsert` — no duplicate type definitions.
- [ ] Every schema change includes its generated SQL, journal, and snapshot artifacts when the repository uses them.
- [ ] Generated migrations were reviewed for accidental `DROP` statements, unrelated drift, unsafe locks, and missing indexes.
- [ ] No schema-push command was used; applying a generated migration requires explicit authorization for that database mutation.
