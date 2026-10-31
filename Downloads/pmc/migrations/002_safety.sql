-- =====================================================================
-- PMC Medicine Stock Register — 002 safety rules
-- Run ONCE in Supabase → SQL Editor → New query → Run.
-- Safe to run again (everything is "if not exists" / "create or replace").
-- Run this BEFORE deploying the new index.html.
-- =====================================================================

-- 1) New columns -------------------------------------------------------
alter table medicines    add column if not exists archived     boolean not null default false;
alter table entries      add column if not exists device       text;
alter table entries      add column if not exists target_stock integer;
alter table activity_log add column if not exists device       text;

-- 2) Current stock of one medicine (same maths as the medicine_stock view)
create or replace function pmc_current_stock(p_med text)
returns integer
language sql
stable
as $$
  select (coalesce(m.opening_stock, 0)
          + coalesce((select sum(case when e.type = 'in' then e.qty else -e.qty end)
                      from entries e where e.medicine_id = m.id), 0))::integer
  from medicines m
  where m.id = p_med;
$$;

-- 3) Guard every new / edited / deleted entry -------------------------
--    * stock can never go below zero (checked on the server, so two
--      phones working at the same time cannot both take the last box)
--    * a stock adjustment stores the TARGET stock; the server works out
--      the difference itself, so saving the same adjustment twice cannot
--      add the stock twice (the "Zif CI 80 → 150" bug)
--    * re-sending an entry that is already saved is ignored
create or replace function pmc_entries_guard()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  cur integer;
  delta integer;
begin
  if tg_op = 'INSERT' then
    -- same entry sent twice (bad internet retry) → let ON CONFLICT ignore it
    if exists (select 1 from entries where id = new.id) then
      return new;
    end if;

    -- one medicine at a time: blocks two phones changing it at the same moment
    perform 1 from medicines where id = new.medicine_id for update;
    if not found then
      raise exception 'PMC_NO_MEDICINE: medicine % does not exist', new.medicine_id;
    end if;
    cur := pmc_current_stock(new.medicine_id);

    if coalesce(new.adjust, false) and new.target_stock is not null then
      if new.target_stock < 0 then
        raise exception 'PMC_NEGATIVE_TARGET: stock cannot be set below 0';
      end if;
      if new.target_stock = cur then
        return null;                -- already at the target: nothing to save
      end if;
      new.type := case when new.target_stock > cur then 'in' else 'out' end;
      new.qty  := abs(new.target_stock - cur);
    end if;

    if new.qty is null or new.qty <= 0 then
      raise exception 'PMC_BAD_QTY: quantity must be more than 0';
    end if;
    delta := case when new.type = 'in' then new.qty else -new.qty end;
    if cur + delta < 0 then
      raise exception 'PMC_NEGATIVE_STOCK: % has only % in stock', new.med_name, cur;
    end if;
    return new;

  elsif tg_op = 'UPDATE' then
    if new.qty is distinct from old.qty or new.type is distinct from old.type then
      if new.qty is null or new.qty <= 0 then
        raise exception 'PMC_BAD_QTY: quantity must be more than 0';
      end if;
      perform 1 from medicines where id = new.medicine_id for update;
      cur := pmc_current_stock(new.medicine_id)
             - (case when old.type = 'in' then old.qty else -old.qty end)
             + (case when new.type = 'in' then new.qty else -new.qty end);
      if cur < 0 then
        raise exception 'PMC_NEGATIVE_STOCK: % would go below 0', new.med_name;
      end if;
    end if;
    return new;

  elsif tg_op = 'DELETE' then
    if old.type = 'in' then
      perform 1 from medicines where id = old.medicine_id for update;
      cur := pmc_current_stock(old.medicine_id) - old.qty;
      if cur < 0 then
        raise exception 'PMC_NEGATIVE_STOCK: removing this In would make % go below 0', old.med_name;
      end if;
    end if;
    return old;
  end if;
  return null;
end;
$$;

drop trigger if exists pmc_entries_guard_ins on entries;
drop trigger if exists pmc_entries_guard_upd on entries;
drop trigger if exists pmc_entries_guard_del on entries;
create trigger pmc_entries_guard_ins before insert on entries
  for each row execute function pmc_entries_guard();
create trigger pmc_entries_guard_upd before update on entries
  for each row execute function pmc_entries_guard();
create trigger pmc_entries_guard_del before delete on entries
  for each row execute function pmc_entries_guard();

-- 4) The activity log is permanent (the old app deleted the oldest row on
--    every action once it had 2000 rows). Medicines are archived, never
--    deleted (deleting used to wipe their whole history).
create or replace function pmc_block_delete()
returns trigger
language plpgsql
as $$
begin
  raise exception 'PMC_NO_DELETE: rows in % cannot be deleted', tg_table_name;
end;
$$;

drop trigger if exists pmc_no_delete_log on activity_log;
create trigger pmc_no_delete_log before delete on activity_log
  for each row execute function pmc_block_delete();

drop trigger if exists pmc_no_delete_med on medicines;
create trigger pmc_no_delete_med before delete on medicines
  for each row execute function pmc_block_delete();

-- 5) Quick check (should show 4 rows: archived, device, target_stock, device)
select table_name, column_name
from information_schema.columns
where table_schema = 'public'
  and ((table_name = 'medicines'    and column_name = 'archived')
    or (table_name = 'entries'      and column_name in ('device','target_stock'))
    or (table_name = 'activity_log' and column_name = 'device'))
order by table_name, column_name;
