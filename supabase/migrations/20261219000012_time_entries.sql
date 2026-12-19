-- =====================================================================
-- SYNX — ewidencja czasu pracy
-- Każdy wpis: kto, od kiedy, do kiedy (puste = trwa), opcjonalnie zadanie i notatka.
-- Pracownik widzi i poprawia swoje wpisy; właściciel / administrator — wszystkie.
-- Jednocześnie może trwać tylko jeden licznik na osobę.
-- =====================================================================

create table if not exists public.time_entries (
  id            uuid primary key default gen_random_uuid(),
  workspace_id  uuid not null references public.workspaces (id) on delete cascade,
  user_id       uuid not null references auth.users (id) on delete cascade default auth.uid(),
  task_id       uuid references public.tasks (id) on delete set null,
  started_at    timestamptz not null,
  ended_at      timestamptz,
  note          text check (char_length(note) <= 500),
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now(),
  deleted_at    timestamptz,
  check (ended_at is null or ended_at >= started_at),
  check (ended_at is null or ended_at - started_at <= interval '24 hours')
);
create index if not exists time_entries_user_idx on public.time_entries (workspace_id, user_id, started_at desc);
create index if not exists time_entries_sync_idx on public.time_entries (workspace_id, updated_at);
create unique index if not exists time_entries_one_running
  on public.time_entries (user_id) where ended_at is null and deleted_at is null;

drop trigger if exists time_entries_updated_at on public.time_entries;
create trigger time_entries_updated_at before update on public.time_entries
  for each row execute function public.set_updated_at();
drop trigger if exists time_entries_same_ws on public.time_entries;
create trigger time_entries_same_ws before insert or update on public.time_entries
  for each row execute function public.check_same_workspace();

alter table public.time_entries enable row level security;
revoke all on public.time_entries from anon;
grant select, insert, update on public.time_entries to authenticated;
grant all on public.time_entries to service_role;

drop policy if exists time_entries_select on public.time_entries;
create policy time_entries_select on public.time_entries for select to authenticated using (
  (user_id = auth.uid() and public.is_workspace_member(workspace_id))
  or public.has_workspace_role(workspace_id, array['owner','admin']::public.workspace_role[]));
drop policy if exists time_entries_insert on public.time_entries;
create policy time_entries_insert on public.time_entries for insert to authenticated
  with check (user_id = auth.uid() and public.can_write(workspace_id));
drop policy if exists time_entries_update on public.time_entries;
create policy time_entries_update on public.time_entries for update to authenticated
  using ((user_id = auth.uid() and public.can_write(workspace_id))
         or public.has_workspace_role(workspace_id, array['owner','admin']::public.workspace_role[]))
  with check (public.is_workspace_member(workspace_id));

-- Wpisu nie da się przepisać na inną osobę
create or replace function public.protect_time_entry()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.user_id is distinct from old.user_id or new.workspace_id is distinct from old.workspace_id then
    raise exception 'Nie można przenieść wpisu czasu pracy' using errcode = '42501';
  end if;
  return new;
end $$;
drop trigger if exists time_entries_protect on public.time_entries;
create trigger time_entries_protect before update on public.time_entries
  for each row execute function public.protect_time_entry();

do $$ begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime')
     and not exists (select 1 from pg_publication_tables
                      where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'time_entries') then
    alter publication supabase_realtime add table public.time_entries;
  end if;
end $$;
