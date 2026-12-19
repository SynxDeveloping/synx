-- =====================================================================
-- SYNX — listy kontrolne w zadaniach i zadania powtarzalne
-- * task_checklist_items — punkty do odhaczenia w zadaniu
-- * tasks.recurrence     — powtarzanie: daily / weekdays / weekly / biweekly / monthly
--   Po oznaczeniu zadania jako „zrobione” baza sama tworzy kolejne
--   (z przesuniętym terminem, tymi samymi tagami i odznaczoną listą kontrolną).
-- =====================================================================

create table if not exists public.task_checklist_items (
  id            uuid primary key default gen_random_uuid(),
  workspace_id  uuid not null references public.workspaces (id) on delete cascade,
  task_id       uuid not null references public.tasks (id) on delete cascade,
  title         text not null check (char_length(trim(title)) between 1 and 300),
  done          boolean not null default false,
  position      double precision not null default 0,
  done_by       uuid references auth.users (id) on delete set null,
  done_at       timestamptz,
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now(),
  deleted_at    timestamptz
);
create index if not exists checklist_task_idx on public.task_checklist_items (task_id, position);
create index if not exists checklist_sync_idx on public.task_checklist_items (workspace_id, updated_at);

drop trigger if exists checklist_updated_at on public.task_checklist_items;
create trigger checklist_updated_at before update on public.task_checklist_items
  for each row execute function public.set_updated_at();
drop trigger if exists checklist_same_ws on public.task_checklist_items;
create trigger checklist_same_ws before insert or update on public.task_checklist_items
  for each row execute function public.check_same_workspace();

-- Kto i kiedy odhaczył
create or replace function public.checklist_done_meta()
returns trigger language plpgsql set search_path = public as $$
begin
  if new.done and (tg_op = 'INSERT' or not old.done) then
    new.done_by := coalesce(auth.uid(), new.done_by);
    new.done_at := now();
  elsif not new.done then
    new.done_by := null;
    new.done_at := null;
  end if;
  return new;
end $$;
drop trigger if exists checklist_done on public.task_checklist_items;
create trigger checklist_done before insert or update of done on public.task_checklist_items
  for each row execute function public.checklist_done_meta();

alter table public.task_checklist_items enable row level security;
revoke all on public.task_checklist_items from anon;
grant select, insert, update on public.task_checklist_items to authenticated;
grant all on public.task_checklist_items to service_role;

drop policy if exists checklist_select on public.task_checklist_items;
create policy checklist_select on public.task_checklist_items for select to authenticated
  using (public.is_workspace_member(workspace_id));
drop policy if exists checklist_insert on public.task_checklist_items;
create policy checklist_insert on public.task_checklist_items for insert to authenticated
  with check (public.can_write(workspace_id));
drop policy if exists checklist_update on public.task_checklist_items;
create policy checklist_update on public.task_checklist_items for update to authenticated
  using (public.can_write(workspace_id)) with check (public.can_write(workspace_id));

do $$ begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime')
     and not exists (select 1 from pg_publication_tables
                      where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'task_checklist_items') then
    alter publication supabase_realtime add table public.task_checklist_items;
  end if;
end $$;

-- ---------------------------------------------------------------------
-- Zadania powtarzalne
-- ---------------------------------------------------------------------
alter table public.tasks add column if not exists recurrence text
  check (recurrence in ('daily', 'weekdays', 'weekly', 'biweekly', 'monthly'));
alter table public.tasks add column if not exists recurrence_next_id uuid;

create or replace function public.next_occurrence(p_at timestamptz, p_rule text)
returns timestamptz language plpgsql stable as $$
declare r timestamptz;
begin
  if p_at is null then return null; end if;
  r := case p_rule
         when 'daily'    then p_at + interval '1 day'
         when 'weekdays' then p_at + interval '1 day'
         when 'weekly'   then p_at + interval '7 days'
         when 'biweekly' then p_at + interval '14 days'
         when 'monthly'  then p_at + interval '1 month'
       end;
  if p_rule = 'weekdays' then
    -- sobota / niedziela → poniedziałek (dzień tygodnia wg czasu polskiego)
    while extract(isodow from r at time zone 'Europe/Warsaw') > 5 loop
      r := r + interval '1 day';
    end loop;
  end if;
  return r;
end $$;

create or replace function public.spawn_recurring_task()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  nid uuid := gen_random_uuid();
  base timestamptz := coalesce(new.due_at, new.start_at);
  nxt timestamptz;
  shift interval;
begin
  if new.recurrence is null or new.deleted_at is not null or new.recurrence_next_id is not null
     or new.status <> 'done' or old.status = 'done' or base is null then
    return null;
  end if;
  nxt := public.next_occurrence(base, new.recurrence);
  -- Gdy zadanie zrobiono z dużym opóźnieniem — kolejny termin nie w przeszłości
  while nxt < now() - interval '1 day' loop
    nxt := public.next_occurrence(nxt, new.recurrence);
  end loop;
  shift := nxt - base;

  insert into public.tasks (id, workspace_id, title, description, status, priority, project_id, category_id,
                            assignee_id, start_at, due_at, position, created_by, recurrence)
  values (nid, new.workspace_id, new.title, new.description, 'todo', new.priority, new.project_id, new.category_id,
          new.assignee_id, new.start_at + shift, new.due_at + shift, new.position, new.created_by, new.recurrence);

  insert into public.task_tags (workspace_id, task_id, tag_id)
  select workspace_id, nid, tag_id from public.task_tags where task_id = new.id;

  insert into public.task_checklist_items (workspace_id, task_id, title, position)
  select workspace_id, nid, title, position from public.task_checklist_items
   where task_id = new.id and deleted_at is null;

  -- Bez rekurencji wywołań: oznaczamy, że następne już istnieje
  update public.tasks set recurrence_next_id = nid where id = new.id;
  return null;
end $$;

drop trigger if exists tasks_recurring on public.tasks;
create trigger tasks_recurring after update of status on public.tasks
  for each row execute function public.spawn_recurring_task();
