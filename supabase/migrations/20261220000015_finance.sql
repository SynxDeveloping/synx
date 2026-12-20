-- =====================================================================
-- SYNX — Finanse: przychody, wydatki, koszty projektów, podsumowania
-- Widoczne i edytowalne wyłącznie dla właściciela, współwłaściciela
-- i administratora. Pracownicy nie widzą finansów firmy.
-- =====================================================================

create table if not exists public.finance_entries (
  id            uuid primary key default gen_random_uuid(),
  workspace_id  uuid not null references public.workspaces (id) on delete cascade,
  kind          text not null check (kind in ('income', 'expense')),
  amount        numeric(14, 2) not null check (amount > 0 and amount < 1000000000),
  currency      text not null default 'PLN' check (currency ~ '^[A-Z]{3}$'),
  occurred_on   date not null default current_date,
  title         text not null check (char_length(trim(title)) between 1 and 200),
  category      text check (char_length(category) <= 60),
  project_id    uuid references public.projects (id) on delete set null,
  counterparty  text check (char_length(counterparty) <= 120),
  paid          boolean not null default true,
  due_on        date,
  note          text check (char_length(note) <= 1000),
  created_by    uuid references auth.users (id) on delete set null default auth.uid(),
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now(),
  deleted_at    timestamptz
);
create index if not exists finance_ws_date_idx on public.finance_entries (workspace_id, occurred_on desc);
create index if not exists finance_sync_idx on public.finance_entries (workspace_id, updated_at);
create index if not exists finance_project_idx on public.finance_entries (project_id) where project_id is not null;

drop trigger if exists finance_updated_at on public.finance_entries;
create trigger finance_updated_at before update on public.finance_entries
  for each row execute function public.set_updated_at();
drop trigger if exists finance_same_ws on public.finance_entries;
create trigger finance_same_ws before insert or update on public.finance_entries
  for each row execute function public.check_same_workspace();

alter table public.finance_entries enable row level security;
revoke all on public.finance_entries from anon;
grant select, insert, update on public.finance_entries to authenticated;
grant all on public.finance_entries to service_role;

drop policy if exists finance_select on public.finance_entries;
create policy finance_select on public.finance_entries for select to authenticated
  using (public.has_workspace_role(workspace_id, array['owner','admin']::public.workspace_role[]));
drop policy if exists finance_insert on public.finance_entries;
create policy finance_insert on public.finance_entries for insert to authenticated
  with check (public.has_workspace_role(workspace_id, array['owner','admin']::public.workspace_role[]));
drop policy if exists finance_update on public.finance_entries;
create policy finance_update on public.finance_entries for update to authenticated
  using (public.has_workspace_role(workspace_id, array['owner','admin']::public.workspace_role[]))
  with check (public.has_workspace_role(workspace_id, array['owner','admin']::public.workspace_role[]));

-- Moduł „Finanse” włączony w każdej firmie (wyłącza się w Ustawienia → Firma → Moduły)
insert into public.workspace_modules (workspace_id, module_key)
select id, 'finance' from public.workspaces
on conflict (workspace_id, module_key) do nothing;

do $$ begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime')
     and not exists (select 1 from pg_publication_tables
                      where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'finance_entries') then
    alter publication supabase_realtime add table public.finance_entries;
  end if;
end $$;
