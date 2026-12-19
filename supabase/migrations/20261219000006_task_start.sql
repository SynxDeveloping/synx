-- =====================================================================
-- SYNX — zadania „od … do …”
-- Opcjonalny początek pracy przy zadaniu (termin due_at to „do”).
-- =====================================================================
alter table public.tasks add column if not exists start_at timestamptz;

do $$ begin
  if not exists (select 1 from pg_constraint where conname = 'tasks_start_before_due') then
    alter table public.tasks add constraint tasks_start_before_due
      check (start_at is null or due_at is null or start_at <= due_at);
  end if;
end $$;
