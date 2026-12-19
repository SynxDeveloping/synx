-- =====================================================================
-- SYNX — zdjęcia i komentarze w zadaniach
-- * documents.task_id — zdjęcia / pliki dołączone do zadania
-- * task_comments     — rozmowa pod zadaniem
-- Powiadomienie o komentarzu / zdjęciu dostaje osoba przypisana i autor zadania.
-- =====================================================================

alter table public.documents add column if not exists task_id uuid references public.tasks (id) on delete set null;
create index if not exists documents_task_idx on public.documents (task_id) where task_id is not null;

create table if not exists public.task_comments (
  id            uuid primary key default gen_random_uuid(),
  workspace_id  uuid not null references public.workspaces (id) on delete cascade,
  task_id       uuid not null references public.tasks (id) on delete cascade,
  author_id     uuid references auth.users (id) on delete set null default auth.uid(),
  body          text not null check (char_length(trim(body)) between 1 and 4000),
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now(),
  deleted_at    timestamptz
);
create index if not exists task_comments_task_idx on public.task_comments (task_id, created_at);
create index if not exists task_comments_sync_idx on public.task_comments (workspace_id, updated_at);

drop trigger if exists task_comments_updated_at on public.task_comments;
create trigger task_comments_updated_at before update on public.task_comments
  for each row execute function public.set_updated_at();
drop trigger if exists task_comments_same_ws on public.task_comments;
create trigger task_comments_same_ws before insert or update on public.task_comments
  for each row execute function public.check_same_workspace();

alter table public.task_comments enable row level security;
revoke all on public.task_comments from anon;
grant select, insert, update on public.task_comments to authenticated;
grant all on public.task_comments to service_role;

drop policy if exists task_comments_select on public.task_comments;
create policy task_comments_select on public.task_comments for select to authenticated
  using (public.is_workspace_member(workspace_id));
drop policy if exists task_comments_insert on public.task_comments;
create policy task_comments_insert on public.task_comments for insert to authenticated
  with check (public.can_write(workspace_id) and author_id = auth.uid());
-- Edycja / usunięcie (miękkie): autor; usunięcie także właściciel / administrator
drop policy if exists task_comments_update on public.task_comments;
create policy task_comments_update on public.task_comments for update to authenticated
  using (author_id = auth.uid()
         or public.has_workspace_role(workspace_id, array['owner','admin']::public.workspace_role[]))
  with check (public.is_workspace_member(workspace_id));

-- Autor komentarza nie zmienia się, a cudzego tekstu nie można edytować
create or replace function public.protect_comment()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.author_id is distinct from old.author_id or new.task_id is distinct from old.task_id
     or new.workspace_id is distinct from old.workspace_id then
    raise exception 'Nie można przenieść komentarza' using errcode = '42501';
  end if;
  if new.body is distinct from old.body and old.author_id is distinct from auth.uid() and auth.uid() is not null then
    raise exception 'Można edytować tylko własne komentarze' using errcode = '42501';
  end if;
  return new;
end $$;
drop trigger if exists task_comments_protect on public.task_comments;
create trigger task_comments_protect before update on public.task_comments
  for each row execute function public.protect_comment();

-- Powiadomienia: osoba przypisana + autor zadania (bez autora komentarza)
create or replace function public.notify_task_comment()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  t public.tasks%rowtype;
  who text := coalesce((select full_name from public.profiles where id = auth.uid()), 'Ktoś');
  title text;
  body text;
begin
  select * into t from public.tasks where id = new.task_id;
  if t.id is null or t.deleted_at is not null then return null; end if;
  if tg_table_name = 'task_comments' then
    title := who || ' skomentował(a): ' || left(t.title, 150);
    body := left(new.body, 200);
  else
    if new.task_id is null then return null; end if;
    title := who || ' dodał(a) ' || case when new.mime_type like 'image/%' then 'zdjęcie' else 'plik' end
             || ': ' || left(t.title, 150);
    body := new.name;
  end if;
  insert into public.notifications (workspace_id, user_id, type, title, body, entity_type, entity_id)
  select distinct t.workspace_id, u, 'task.comment', title, body, 'task', t.id
    from unnest(array[t.assignee_id, t.created_by]) u
   where u is not null and u is distinct from auth.uid()
     and exists (select 1 from public.workspace_members m
                  where m.workspace_id = t.workspace_id and m.user_id = u and m.approved)
     and public.wants_notification(u, 'deadlines');
  return null;
end $$;
drop trigger if exists task_comments_notify on public.task_comments;
create trigger task_comments_notify after insert on public.task_comments
  for each row execute function public.notify_task_comment();
drop trigger if exists documents_notify_task on public.documents;
create trigger documents_notify_task after insert on public.documents
  for each row execute function public.notify_task_comment();

-- Na żywo w aplikacji
do $$ begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime')
     and not exists (select 1 from pg_publication_tables
                      where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'task_comments') then
    alter publication supabase_realtime add table public.task_comments;
  end if;
end $$;
