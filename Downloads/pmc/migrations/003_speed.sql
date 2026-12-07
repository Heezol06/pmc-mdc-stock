-- =====================================================================
-- PMC Medicine Stock Register — 003 speed (indexes only)
-- Run ONCE in Supabase → SQL Editor → New query → Run.
-- Safe to run again. Changes NO data — it only adds lookup indexes.
-- =====================================================================
-- Why: every saved entry runs a stock check (pmc_current_stock) that adds up
-- all entries of that medicine, and the medicine_stock view adds up every
-- entry. Without an index the database reads the WHOLE entries table each
-- time, which gets slower every day as the (permanent) history grows.

create index if not exists entries_medicine_id_idx on entries (medicine_id);
create index if not exists entries_created_at_idx  on entries (created_at, id);
create index if not exists activity_log_ts_idx     on activity_log (ts, id);

analyze entries;
analyze activity_log;

-- Quick check: should list the 3 indexes above.
select indexname from pg_indexes
where schemaname = 'public'
  and indexname in ('entries_medicine_id_idx','entries_created_at_idx','activity_log_ts_idx')
order by indexname;
