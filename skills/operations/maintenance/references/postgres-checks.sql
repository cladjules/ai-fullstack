-- Postgres maintenance checks (Postgres 13 or later).
--
-- Read-only: every query reads statistics or the system catalog, never a table's rows.
-- Guided mode: run one numbered block at a time in the provider's SQL console or psql, and paste the result back.
-- Automated mode: ../scripts/runDbChecks.sh --execute --out maintenance-output.txt (finds the connection and runs this file read-only)
-- By hand, in one batch: psql "<connection>" -X -v ON_ERROR_ROLLBACK=on -c 'BEGIN READ ONLY' -f postgres-checks.sql -c 'ROLLBACK' > maintenance-output.txt
--
-- The table and index checks look at the 'public' schema. Change it where your tables live elsewhere.
-- Query text from pg_stat_statements is normalized ($1 placeholders), but an app that builds SQL with inlined
-- values can leave emails or addresses in it: check before pasting it anywhere.

-- 0. Can the numbers be trusted? How old are the statistics, and is pg_stat_statements installed?
SELECT current_database() AS database,
       current_setting('server_version') AS server_version,
       (SELECT stats_reset FROM pg_stat_database WHERE datname = current_database()) AS stats_since,
       pg_postmaster_start_time() AS server_started,
       EXISTS (SELECT 1 FROM pg_extension WHERE extname = 'pg_stat_statements') AS has_pg_stat_statements;

-- 1. Where the database spends its time: the 20 queries with the most total execution time.
SELECT queryid,
       calls,
       round(total_exec_time) AS total_ms,
       round(mean_exec_time::numeric, 1) AS mean_ms,
       round(rows::numeric / NULLIF(calls, 0), 1) AS rows_per_call,
       round(100.0 * shared_blks_hit / NULLIF(shared_blks_hit + shared_blks_read, 0), 1) AS cache_hit_pct,
       left(regexp_replace(query, '\s+', ' ', 'g'), 200) AS query
FROM pg_stat_statements
WHERE dbid = (SELECT oid FROM pg_database WHERE datname = current_database())
ORDER BY total_exec_time DESC
LIMIT 20;

-- 2. The most frequent queries. A cheap query called far more often than its operation runs, returning
--    about one row per call, is usually an N+1: one query per item in a loop.
SELECT queryid,
       calls,
       round(rows::numeric / NULLIF(calls, 0), 1) AS rows_per_call,
       round(mean_exec_time::numeric, 2) AS mean_ms,
       left(regexp_replace(query, '\s+', ' ', 'g'), 200) AS query
FROM pg_stat_statements
WHERE dbid = (SELECT oid FROM pg_database WHERE datname = current_database())
ORDER BY calls DESC
LIMIT 20;

-- 3. Indexes never scanned since the statistics were reset. Primary keys, unique indexes and indexes that back
--    a constraint are left out: they enforce rules even when no query reads them.
SELECT s.relname AS table_name,
       s.indexrelname AS index_name,
       s.idx_scan,
       pg_size_pretty(pg_relation_size(s.indexrelid)) AS index_size
FROM pg_stat_user_indexes s
JOIN pg_index i ON i.indexrelid = s.indexrelid
WHERE s.schemaname = 'public'
  AND s.idx_scan = 0
  AND NOT i.indisunique
  AND NOT i.indisprimary
  AND NOT EXISTS (SELECT 1 FROM pg_constraint c WHERE c.conindid = s.indexrelid)
ORDER BY pg_relation_size(s.indexrelid) DESC;

-- 4a. Exact duplicate indexes: same table, columns, operator classes, expressions and predicate.
SELECT t.relname AS table_name,
       array_agg(x.relname ORDER BY x.relname) AS duplicate_indexes
FROM pg_index i
JOIN pg_class t ON t.oid = i.indrelid
JOIN pg_class x ON x.oid = i.indexrelid
JOIN pg_namespace n ON n.oid = t.relnamespace
WHERE n.nspname = 'public'
GROUP BY t.relname, i.indkey::text, i.indclass::text,
         coalesce(i.indexprs::text, ''), coalesce(i.indpred::text, '')
HAVING count(*) > 1;

-- 4b. Every index with its definition, to spot overlap: an index whose columns are the leading columns of
--     another index on the same table is usually redundant.
SELECT tablename AS table_name,
       indexname AS index_name,
       indexdef
FROM pg_indexes
WHERE schemaname = 'public'
ORDER BY tablename, indexname;

-- 5. Foreign keys with no index starting with their columns. Deleting or updating a parent row then scans
--    the whole child table.
SELECT c.conrelid::regclass AS table_name,
       c.conname AS foreign_key,
       pg_get_constraintdef(c.oid) AS definition
FROM pg_constraint c
JOIN pg_namespace n ON n.oid = c.connamespace
WHERE c.contype = 'f'
  AND n.nspname = 'public'
  AND NOT EXISTS (
    SELECT 1
    FROM pg_index i
    WHERE i.indrelid = c.conrelid
      AND (string_to_array(i.indkey::text, ' ')::int2[])[1:array_length(c.conkey, 1)] @> c.conkey
  )
ORDER BY 1, 2;

-- 6. Large tables read mostly by full scans. Many rows per full scan on a big table means some query is
--    missing an index; find it in check 1.
SELECT relname AS table_name,
       n_live_tup AS live_rows,
       seq_scan AS full_scans,
       seq_tup_read AS rows_read_by_full_scans,
       coalesce(idx_scan, 0) AS index_scans,
       seq_tup_read / NULLIF(seq_scan, 0) AS rows_per_full_scan
FROM pg_stat_user_tables
WHERE schemaname = 'public'
  AND n_live_tup > 10000
ORDER BY seq_tup_read DESC
LIMIT 20;

-- 7. Dead rows waiting for vacuum. A high share with an old last_autovacuum means autovacuum is falling behind.
SELECT relname AS table_name,
       n_live_tup AS live_rows,
       n_dead_tup AS dead_rows,
       round(100.0 * n_dead_tup / NULLIF(n_live_tup + n_dead_tup, 0), 1) AS dead_pct,
       last_autovacuum,
       last_autoanalyze
FROM pg_stat_user_tables
WHERE schemaname = 'public'
ORDER BY n_dead_tup DESC
LIMIT 20;

-- 8. One index after it ships (index eval, step 3). Replace the name before running.
SELECT indexrelname AS index_name,
       idx_scan,
       idx_tup_read,
       pg_size_pretty(pg_relation_size(indexrelid)) AS index_size
FROM pg_stat_user_indexes
WHERE indexrelname = 'replace_with_index_name';

-- 9. Table and index sizes, largest first, to compare with the growth each SQL budget assumed.
SELECT c.relname AS table_name,
       c.reltuples::bigint AS estimated_rows,
       pg_size_pretty(pg_table_size(c.oid)) AS table_size,
       pg_size_pretty(pg_indexes_size(c.oid)) AS indexes_size
FROM pg_class c
JOIN pg_namespace n ON n.oid = c.relnamespace
WHERE n.nspname = 'public'
  AND c.relkind = 'r'
ORDER BY pg_total_relation_size(c.oid) DESC
LIMIT 20;
