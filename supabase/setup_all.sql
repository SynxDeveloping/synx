-- SYNX — pełna instalacja bazy danych (wygenerowane z folderu migrations/).
-- Wklej całość w Supabase → SQL Editor → Run. Uruchamiaj tylko raz, na nowym projekcie.

-- ===== migrations/20261201000001_core_schema.sql =====
-- =====================================================================
-- SYNX — migracja 1: schemat podstawowy
-- Przestrzenie firmowe (workspaces), członkostwa i role, profile,
-- moduły: projekty, zadania, kalendarz, notatki, powiadomienia,
-- historia aktywności, dokumenty, urządzenia.
-- Każda tabela z danymi firmy ma kolumnę workspace_id — na niej opiera
-- się Row Level Security (RLS) i synchronizacja (PowerSync).
-- Identyfikatory: UUID generowane także na urządzeniu (praca offline).
-- =====================================================================

create extension if not exists pgcrypto;

-- ---------------------------------------------------------------------
-- Typy wyliczeniowe
-- ---------------------------------------------------------------------
create type public.workspace_role as enum ('owner', 'admin', 'member', 'viewer');
create type public.task_status    as enum ('todo', 'in_progress', 'done');
create type public.priority_level as enum ('low', 'medium', 'high', 'urgent');
create type public.project_status as enum ('planned', 'active', 'on_hold', 'completed', 'cancelled');
create type public.category_scope as enum ('task', 'event', 'note', 'project');
create type public.device_platform as enum ('android', 'ios', 'windows', 'macos', 'web');

-- ---------------------------------------------------------------------
-- Funkcje pomocnicze
-- ---------------------------------------------------------------------
create or replace function public.set_updated_at()
returns trigger language plpgsql as $$
begin
  new.updated_at := now();
  return new;
end $$;

-- ---------------------------------------------------------------------
-- Profile użytkowników (1:1 z auth.users)
-- ---------------------------------------------------------------------
create table public.profiles (
  id          uuid primary key references auth.users (id) on delete cascade,
  full_name   text check (char_length(full_name) <= 120),
  avatar_url  text,
  job_title   text check (char_length(job_title) <= 120),
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);

-- Ustawienia użytkownika (wygląd, język, powiadomienia)
create table public.user_settings (
  id                 uuid primary key references auth.users (id) on delete cascade,
  locale             text not null default 'pl' check (locale ~ '^[a-z]{2}(-[A-Z]{2})?$'),
  theme              text not null default 'dark' check (theme in ('dark', 'light', 'system')),
  week_starts_on     smallint not null default 1 check (week_starts_on between 0 and 6),
  notification_prefs jsonb not null default
    '{"events": true, "deadlines": true, "overdue": true, "projects": true, "push": true}'::jsonb,
  active_workspace_id uuid,
  updated_at         timestamptz not null default now()
);

-- ---------------------------------------------------------------------
-- Przestrzenie firmowe i członkostwa
-- ---------------------------------------------------------------------
create table public.workspaces (
  id          uuid primary key default gen_random_uuid(),
  name        text not null check (char_length(name) between 1 and 120),
  owner_id    uuid not null references auth.users (id) on delete restrict,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);

create table public.workspace_members (
  id            uuid primary key default gen_random_uuid(),
  workspace_id  uuid not null references public.workspaces (id) on delete cascade,
  user_id       uuid not null references auth.users (id) on delete cascade,
  role          public.workspace_role not null default 'member',
  display_name  text,   -- kopia imienia z profilu (do list osób i synchronizacji)
  created_at    timestamptz not null default now(),
  unique (workspace_id, user_id)
);
create index on public.workspace_members (user_id);

-- Imię członka kopiowane z profilu (przy dodaniu i przy zmianie profilu)
create or replace function public.member_display_name()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if tg_table_name = 'workspace_members' then
    new.display_name := (select full_name from public.profiles where id = new.user_id);
    return new;
  end if;
  update public.workspace_members set display_name = new.full_name where user_id = new.id;
  return null;
end $$;

-- Moduły włączone w danej przestrzeni (CRM, Finanse... włączane później)
create table public.workspace_modules (
  id            uuid primary key default gen_random_uuid(),
  workspace_id  uuid not null references public.workspaces (id) on delete cascade,
  module_key    text not null check (module_key ~ '^[a-z_]{2,40}$'),
  enabled       boolean not null default true,
  settings      jsonb not null default '{}'::jsonb,
  unique (workspace_id, module_key)
);

-- Funkcje uprawnień (SECURITY DEFINER, żeby uniknąć rekurencji RLS)
create or replace function public.is_workspace_member(ws uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from public.workspace_members m
    where m.workspace_id = ws and m.user_id = auth.uid()
  );
$$;

create or replace function public.has_workspace_role(ws uuid, roles public.workspace_role[])
returns boolean language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from public.workspace_members m
    where m.workspace_id = ws and m.user_id = auth.uid() and m.role = any (roles)
  );
$$;

-- Może edytować dane (wszyscy poza "viewer")
create or replace function public.can_write(ws uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select public.has_workspace_role(ws, array['owner','admin','member']::public.workspace_role[]);
$$;

-- ---------------------------------------------------------------------
-- Kategorie i tagi (wspólne dla modułów)
-- ---------------------------------------------------------------------
create table public.categories (
  id            uuid primary key default gen_random_uuid(),
  workspace_id  uuid not null references public.workspaces (id) on delete cascade,
  scope         public.category_scope not null,
  name          text not null check (char_length(name) between 1 and 60),
  color         text not null default '#C6A45C' check (color ~ '^#[0-9A-Fa-f]{6}$'),
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now(),
  unique (workspace_id, scope, name)
);

create table public.tags (
  id            uuid primary key default gen_random_uuid(),
  workspace_id  uuid not null references public.workspaces (id) on delete cascade,
  name          text not null check (char_length(name) between 1 and 40),
  color         text not null default '#929292' check (color ~ '^#[0-9A-Fa-f]{6}$'),
  created_at    timestamptz not null default now(),
  unique (workspace_id, name)
);

-- ---------------------------------------------------------------------
-- Projekty
-- ---------------------------------------------------------------------
create table public.projects (
  id            uuid primary key default gen_random_uuid(),
  workspace_id  uuid not null references public.workspaces (id) on delete cascade,
  name          text not null check (char_length(name) between 1 and 160),
  description   text check (char_length(description) <= 20000),
  status        public.project_status not null default 'planned',
  priority      public.priority_level not null default 'medium',
  progress      smallint not null default 0 check (progress between 0 and 100),
  category_id   uuid references public.categories (id) on delete set null,
  start_date    date,
  due_date      date,
  created_by    uuid references auth.users (id) on delete set null default auth.uid(),
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now(),
  deleted_at    timestamptz,
  check (due_date is null or start_date is null or due_date >= start_date)
);
create index on public.projects (workspace_id, status);

-- ---------------------------------------------------------------------
-- Zadania
-- ---------------------------------------------------------------------
create table public.tasks (
  id            uuid primary key default gen_random_uuid(),
  workspace_id  uuid not null references public.workspaces (id) on delete cascade,
  project_id    uuid references public.projects (id) on delete set null,
  title         text not null check (char_length(title) between 1 and 300),
  description   text check (char_length(description) <= 20000),
  status        public.task_status not null default 'todo',
  priority      public.priority_level not null default 'medium',
  category_id   uuid references public.categories (id) on delete set null,
  assignee_id   uuid references auth.users (id) on delete set null,
  due_at        timestamptz,
  completed_at  timestamptz,
  position      double precision not null default 0,  -- kolejność w Kanbanie
  created_by    uuid references auth.users (id) on delete set null default auth.uid(),
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now(),
  deleted_at    timestamptz
);
create index on public.tasks (workspace_id, status, due_at);
create index on public.tasks (project_id);
create index on public.tasks (assignee_id);

create table public.task_tags (
  id            uuid primary key default gen_random_uuid(),
  workspace_id  uuid not null references public.workspaces (id) on delete cascade,
  task_id       uuid not null references public.tasks (id) on delete cascade,
  tag_id        uuid not null references public.tags (id) on delete cascade,
  unique (task_id, tag_id)
);

-- Automatyczne completed_at przy zmianie statusu
create or replace function public.tasks_completed_at()
returns trigger language plpgsql as $$
begin
  if new.status = 'done' and (tg_op = 'INSERT' or old.status <> 'done') then
    new.completed_at := coalesce(new.completed_at, now());
  elsif new.status <> 'done' then
    new.completed_at := null;
  end if;
  return new;
end $$;

-- ---------------------------------------------------------------------
-- Kalendarz
-- ---------------------------------------------------------------------
create table public.events (
  id            uuid primary key default gen_random_uuid(),
  workspace_id  uuid not null references public.workspaces (id) on delete cascade,
  title         text not null check (char_length(title) between 1 and 300),
  description   text check (char_length(description) <= 20000),
  location      text check (char_length(location) <= 300),
  starts_at     timestamptz not null,
  ends_at       timestamptz not null,
  all_day       boolean not null default false,
  is_important  boolean not null default false,
  category_id   uuid references public.categories (id) on delete set null,
  project_id    uuid references public.projects (id) on delete set null,
  task_id       uuid references public.tasks (id) on delete set null,
  created_by    uuid references auth.users (id) on delete set null default auth.uid(),
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now(),
  deleted_at    timestamptz,
  check (ends_at >= starts_at)
);
create index on public.events (workspace_id, starts_at);

-- ---------------------------------------------------------------------
-- Notatki
-- ---------------------------------------------------------------------
create table public.notes (
  id            uuid primary key default gen_random_uuid(),
  workspace_id  uuid not null references public.workspaces (id) on delete cascade,
  title         text not null check (char_length(title) between 1 and 300),
  content       text not null default '' check (char_length(content) <= 200000),
  category_id   uuid references public.categories (id) on delete set null,
  project_id    uuid references public.projects (id) on delete set null,
  is_pinned     boolean not null default false,
  created_by    uuid references auth.users (id) on delete set null default auth.uid(),
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now(),
  deleted_at    timestamptz
);
create index on public.notes (workspace_id, updated_at desc);

create table public.note_tags (
  id            uuid primary key default gen_random_uuid(),
  workspace_id  uuid not null references public.workspaces (id) on delete cascade,
  note_id       uuid not null references public.notes (id) on delete cascade,
  tag_id        uuid not null references public.tags (id) on delete cascade,
  unique (note_id, tag_id)
);

-- ---------------------------------------------------------------------
-- Przypomnienia (dla wydarzeń i zadań) i powiadomienia
-- ---------------------------------------------------------------------
create table public.reminders (
  id            uuid primary key default gen_random_uuid(),
  workspace_id  uuid not null references public.workspaces (id) on delete cascade,
  user_id       uuid not null references auth.users (id) on delete cascade default auth.uid(),
  entity_type   text not null check (entity_type in ('event', 'task')),
  entity_id     uuid not null,
  remind_at     timestamptz not null,
  sent_at       timestamptz,
  created_at    timestamptz not null default now()
);
create index on public.reminders (remind_at) where sent_at is null;

create table public.notifications (
  id            uuid primary key default gen_random_uuid(),
  workspace_id  uuid not null references public.workspaces (id) on delete cascade,
  user_id       uuid not null references auth.users (id) on delete cascade,
  type          text not null check (type ~ '^[a-z_.]{2,60}$'),
  title         text not null check (char_length(title) between 1 and 300),
  body          text check (char_length(body) <= 2000),
  entity_type   text,
  entity_id     uuid,
  is_important  boolean not null default false,
  read_at       timestamptz,
  created_at    timestamptz not null default now()
);
create index on public.notifications (user_id, created_at desc);

-- ---------------------------------------------------------------------
-- Historia aktywności (wypełniana automatycznie przez wyzwalacze)
-- ---------------------------------------------------------------------
create table public.activity_log (
  id            uuid primary key default gen_random_uuid(),
  workspace_id  uuid not null references public.workspaces (id) on delete cascade,
  actor_id      uuid references auth.users (id) on delete set null,
  entity_type   text not null,
  entity_id     uuid not null,
  project_id    uuid,
  action        text not null check (action in ('created', 'updated', 'deleted', 'status_changed', 'completed')),
  summary       text,
  created_at    timestamptz not null default now()
);
create index on public.activity_log (workspace_id, created_at desc);
create index on public.activity_log (project_id, created_at desc);

create or replace function public.log_activity()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  v_action  text;
  v_row     jsonb;
  v_old     jsonb;
  v_label   text;
  v_project uuid;
begin
  v_row := to_jsonb(case when tg_op = 'DELETE' then old else new end);
  v_old := case when tg_op = 'UPDATE' then to_jsonb(old) else null end;

  -- Pomijamy zmiany techniczne (np. automatyczny postęp projektu)
  if tg_op = 'UPDATE' and (v_row - 'progress' - 'updated_at' - 'completed_at')
                        = (v_old - 'progress' - 'updated_at' - 'completed_at') then
    return null;
  end if;

  if tg_op = 'INSERT' then
    v_action := 'created';
  elsif tg_op = 'DELETE' then
    v_action := 'deleted';
  elsif (v_row ->> 'deleted_at') is not null and (v_old ->> 'deleted_at') is null then
    v_action := 'deleted';
  elsif v_row ? 'status' and (v_row ->> 'status') is distinct from (v_old ->> 'status') then
    v_action := case when v_row ->> 'status' in ('done', 'completed') then 'completed' else 'status_changed' end;
  else
    v_action := 'updated';
  end if;

  v_label   := coalesce(v_row ->> 'title', v_row ->> 'name');
  v_project := case when tg_table_name = 'projects' then (v_row ->> 'id')::uuid
                    else (v_row ->> 'project_id')::uuid end;

  insert into public.activity_log (workspace_id, actor_id, entity_type, entity_id, project_id, action, summary)
  values ((v_row ->> 'workspace_id')::uuid, auth.uid(), tg_table_name, (v_row ->> 'id')::uuid,
          v_project, v_action, left(v_label, 300));
  return null;
end $$;

-- ---------------------------------------------------------------------
-- Dokumenty (metadane; pliki w Supabase Storage, kubełek "documents")
-- ---------------------------------------------------------------------
create table public.documents (
  id            uuid primary key default gen_random_uuid(),
  workspace_id  uuid not null references public.workspaces (id) on delete cascade,
  project_id    uuid references public.projects (id) on delete set null,
  name          text not null check (char_length(name) between 1 and 255),
  storage_path  text not null unique,   -- {workspace_id}/{uuid}/{nazwa}
  mime_type     text,
  size_bytes    bigint check (size_bytes >= 0 and size_bytes <= 104857600),
  uploaded_by   uuid references auth.users (id) on delete set null default auth.uid(),
  created_at    timestamptz not null default now(),
  deleted_at    timestamptz,
  check (split_part(storage_path, '/', 1) = workspace_id::text)
);

-- ---------------------------------------------------------------------
-- Urządzenia (tokeny push, lista zalogowanych urządzeń)
-- ---------------------------------------------------------------------
create table public.user_devices (
  id            uuid primary key default gen_random_uuid(),
  user_id       uuid not null references auth.users (id) on delete cascade default auth.uid(),
  platform      public.device_platform not null,
  device_name   text check (char_length(device_name) <= 120),
  push_token    text,
  app_version   text,
  last_seen_at  timestamptz not null default now(),
  created_at    timestamptz not null default now(),
  unique (user_id, push_token)
);

-- ---------------------------------------------------------------------
-- Wyzwalacze updated_at / completed_at / historia
-- ---------------------------------------------------------------------
do $$
declare t text;
begin
  foreach t in array array['profiles','user_settings','workspaces','categories','projects','tasks','events','notes'] loop
    execute format('create trigger %I before update on public.%I for each row execute function public.set_updated_at()', t || '_updated_at', t);
  end loop;
  foreach t in array array['projects','tasks','events','notes'] loop
    execute format('create trigger %I after insert or update or delete on public.%I for each row execute function public.log_activity()', t || '_activity', t);
  end loop;
end $$;

create trigger workspace_members_display_name before insert on public.workspace_members
  for each row execute function public.member_display_name();
create trigger profiles_sync_display_name after update of full_name on public.profiles
  for each row execute function public.member_display_name();

create trigger tasks_completed_at before insert or update of status on public.tasks
  for each row execute function public.tasks_completed_at();

-- Spójność: powiązany projekt / kategoria / osoba muszą należeć do tej samej przestrzeni
create or replace function public.check_same_workspace()
returns trigger language plpgsql security definer set search_path = public as $$
declare r jsonb := to_jsonb(new);
begin
  if r ? 'project_id' and (r ->> 'project_id') is not null and not exists (
       select 1 from public.projects p where p.id = (r ->> 'project_id')::uuid and p.workspace_id = new.workspace_id) then
    raise exception 'project_id należy do innej przestrzeni' using errcode = '23514';
  end if;
  if r ? 'category_id' and (r ->> 'category_id') is not null and not exists (
       select 1 from public.categories c where c.id = (r ->> 'category_id')::uuid and c.workspace_id = new.workspace_id) then
    raise exception 'category_id należy do innej przestrzeni' using errcode = '23514';
  end if;
  if r ? 'assignee_id' and (r ->> 'assignee_id') is not null and not exists (
       select 1 from public.workspace_members m where m.user_id = (r ->> 'assignee_id')::uuid and m.workspace_id = new.workspace_id) then
    raise exception 'assignee_id nie jest członkiem przestrzeni' using errcode = '23514';
  end if;
  if r ? 'task_id' and (r ->> 'task_id') is not null and not exists (
       select 1 from public.tasks x where x.id = (r ->> 'task_id')::uuid and x.workspace_id = new.workspace_id) then
    raise exception 'task_id należy do innej przestrzeni' using errcode = '23514';
  end if;
  if r ? 'tag_id' and not exists (
       select 1 from public.tags g where g.id = (r ->> 'tag_id')::uuid and g.workspace_id = new.workspace_id) then
    raise exception 'tag_id należy do innej przestrzeni' using errcode = '23514';
  end if;
  return new;
end $$;

do $$
declare t text;
begin
  foreach t in array array['projects','tasks','events','notes','documents','task_tags','note_tags'] loop
    execute format('create trigger %I before insert or update on public.%I for each row execute function public.check_same_workspace()', t || '_same_ws', t);
  end loop;
end $$;

-- ---------------------------------------------------------------------
-- Nowy użytkownik: profil, ustawienia, własna przestrzeń, moduły
-- ---------------------------------------------------------------------
create or replace function public.handle_new_user()
returns trigger language plpgsql security definer set search_path = public as $$
declare ws uuid;
begin
  insert into public.profiles (id, full_name)
  values (new.id, coalesce(new.raw_user_meta_data ->> 'full_name', split_part(new.email, '@', 1)));

  insert into public.workspaces (name, owner_id)
  values (coalesce(new.raw_user_meta_data ->> 'company_name', 'Moja firma'), new.id)
  returning id into ws;

  insert into public.workspace_members (workspace_id, user_id, role) values (ws, new.id, 'owner');
  insert into public.user_settings (id, active_workspace_id) values (new.id, ws);

  insert into public.workspace_modules (workspace_id, module_key)
  select ws, k from unnest(array['dashboard','calendar','tasks','projects','notes','notifications']) k;
  return new;
end $$;

create trigger on_auth_user_created after insert on auth.users
  for each row execute function public.handle_new_user();

-- Właściciel nie może zostać usunięty ani zdegradowany przez kogoś innego
create or replace function public.protect_owner()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if old.role = 'owner' and (tg_op = 'DELETE' or new.role <> 'owner') then
    if exists (select 1 from public.workspaces w where w.id = old.workspace_id) then
      raise exception 'Nie można usunąć ani zmienić roli właściciela przestrzeni' using errcode = '42501';
    end if;
  end if;
  return case when tg_op = 'DELETE' then old else new end;
end $$;
create trigger workspace_members_protect_owner before update or delete on public.workspace_members
  for each row execute function public.protect_owner();

-- =====================================================================
-- ROW LEVEL SECURITY
-- =====================================================================
alter table public.profiles          enable row level security;
alter table public.user_settings     enable row level security;
alter table public.workspaces        enable row level security;
alter table public.workspace_members enable row level security;
alter table public.workspace_modules enable row level security;
alter table public.categories        enable row level security;
alter table public.tags              enable row level security;
alter table public.projects          enable row level security;
alter table public.tasks             enable row level security;
alter table public.task_tags         enable row level security;
alter table public.events            enable row level security;
alter table public.notes             enable row level security;
alter table public.note_tags         enable row level security;
alter table public.reminders         enable row level security;
alter table public.notifications     enable row level security;
alter table public.activity_log      enable row level security;
alter table public.documents         enable row level security;
alter table public.user_devices      enable row level security;

-- Profile: widzę swój i osób z moich przestrzeni; edytuję tylko swój
create policy profiles_select on public.profiles for select to authenticated using (
  id = auth.uid() or exists (
    select 1 from public.workspace_members a
    join public.workspace_members b on a.workspace_id = b.workspace_id
    where a.user_id = auth.uid() and b.user_id = profiles.id));
create policy profiles_update on public.profiles for update to authenticated
  using (id = auth.uid()) with check (id = auth.uid());

-- Ustawienia: tylko własne
create policy user_settings_all on public.user_settings for all to authenticated
  using (id = auth.uid()) with check (id = auth.uid());

-- Przestrzenie
create policy workspaces_select on public.workspaces for select to authenticated
  using (public.is_workspace_member(id));
create policy workspaces_insert on public.workspaces for insert to authenticated
  with check (owner_id = auth.uid());
create policy workspaces_update on public.workspaces for update to authenticated
  using (public.has_workspace_role(id, array['owner','admin']::public.workspace_role[]))
  with check (public.has_workspace_role(id, array['owner','admin']::public.workspace_role[]));
create policy workspaces_delete on public.workspaces for delete to authenticated
  using (owner_id = auth.uid());

-- Członkowie: widzą członkowie; zarządzają owner/admin
create policy members_select on public.workspace_members for select to authenticated
  using (public.is_workspace_member(workspace_id));
create policy members_insert on public.workspace_members for insert to authenticated
  with check (
    public.has_workspace_role(workspace_id, array['owner','admin']::public.workspace_role[]) and role <> 'owner'
    or (user_id = auth.uid() and role = 'owner'
        and exists (select 1 from public.workspaces w where w.id = workspace_id and w.owner_id = auth.uid())));
create policy members_update on public.workspace_members for update to authenticated
  using (public.has_workspace_role(workspace_id, array['owner','admin']::public.workspace_role[]))
  with check (public.has_workspace_role(workspace_id, array['owner','admin']::public.workspace_role[]) and role <> 'owner');
create policy members_delete on public.workspace_members for delete to authenticated
  using (public.has_workspace_role(workspace_id, array['owner','admin']::public.workspace_role[]) or user_id = auth.uid());

-- Moduły
create policy modules_select on public.workspace_modules for select to authenticated
  using (public.is_workspace_member(workspace_id));
create policy modules_write on public.workspace_modules for all to authenticated
  using (public.has_workspace_role(workspace_id, array['owner','admin']::public.workspace_role[]))
  with check (public.has_workspace_role(workspace_id, array['owner','admin']::public.workspace_role[]));

-- Dane firmowe: czytają wszyscy członkowie, piszą owner/admin/member
do $$
declare t text;
begin
  foreach t in array array['categories','tags','projects','tasks','task_tags','events','notes','note_tags'] loop
    execute format('create policy %I on public.%I for select to authenticated using (public.is_workspace_member(workspace_id))', t || '_select', t);
    execute format('create policy %I on public.%I for insert to authenticated with check (public.can_write(workspace_id))', t || '_insert', t);
    execute format('create policy %I on public.%I for update to authenticated using (public.can_write(workspace_id)) with check (public.can_write(workspace_id))', t || '_update', t);
    execute format('create policy %I on public.%I for delete to authenticated using (public.can_write(workspace_id))', t || '_delete', t);
  end loop;
end $$;

-- Dokumenty: jak wyżej, ale usuwa tylko autor albo owner/admin
create policy documents_select on public.documents for select to authenticated
  using (public.is_workspace_member(workspace_id));
create policy documents_insert on public.documents for insert to authenticated
  with check (public.can_write(workspace_id) and uploaded_by = auth.uid());
create policy documents_update on public.documents for update to authenticated
  using (uploaded_by = auth.uid() or public.has_workspace_role(workspace_id, array['owner','admin']::public.workspace_role[]))
  with check (public.can_write(workspace_id));
create policy documents_delete on public.documents for delete to authenticated
  using (uploaded_by = auth.uid() or public.has_workspace_role(workspace_id, array['owner','admin']::public.workspace_role[]));

-- Przypomnienia: własne, w przestrzeniach do których należę
create policy reminders_all on public.reminders for all to authenticated
  using (user_id = auth.uid() and public.is_workspace_member(workspace_id))
  with check (user_id = auth.uid() and public.is_workspace_member(workspace_id));

-- Powiadomienia: widzę i oznaczam jako przeczytane tylko swoje.
-- Tworzy je serwer (wyzwalacze / Edge Functions z kluczem serwisowym).
create policy notifications_select on public.notifications for select to authenticated
  using (user_id = auth.uid());
create policy notifications_update on public.notifications for update to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy notifications_delete on public.notifications for delete to authenticated
  using (user_id = auth.uid());

-- Historia: tylko odczyt dla członków (zapisują wyzwalacze)
create policy activity_select on public.activity_log for select to authenticated
  using (public.is_workspace_member(workspace_id));

-- Urządzenia: tylko własne
create policy devices_all on public.user_devices for all to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());

-- ---------------------------------------------------------------------
-- Uprawnienia do API (Supabase od X 2026 nie nadaje ich automatycznie)
-- ---------------------------------------------------------------------
revoke all on all tables in schema public from anon;
grant usage on schema public to authenticated;
grant select, insert, update, delete on
  public.profiles, public.user_settings, public.workspaces, public.workspace_members,
  public.workspace_modules, public.categories, public.tags, public.projects, public.tasks,
  public.task_tags, public.events, public.notes, public.note_tags, public.reminders,
  public.documents, public.user_devices
  to authenticated;
grant select, update, delete on public.notifications to authenticated;
grant select on public.activity_log to authenticated;
revoke insert, delete on public.profiles from authenticated;  -- profil tworzy wyzwalacz
grant all on all tables in schema public to service_role;

grant execute on function public.is_workspace_member(uuid) to authenticated;
grant execute on function public.has_workspace_role(uuid, public.workspace_role[]) to authenticated;
grant execute on function public.can_write(uuid) to authenticated;
revoke execute on function public.handle_new_user() from public, anon, authenticated;

-- ===== migrations/20261201000002_storage.sql =====
-- =====================================================================
-- SYNX — migracja 2: bezpieczne przechowywanie plików
-- Prywatny kubełek "documents". Ścieżka pliku: {workspace_id}/{uuid}/{nazwa}
-- Dostęp mają tylko członkowie danej przestrzeni; pobieranie przez
-- krótkotrwałe podpisane linki (signed URLs), nigdy publiczne adresy.
-- =====================================================================

insert into storage.buckets (id, name, public, file_size_limit)
values ('documents', 'documents', false, 104857600)  -- 100 MB
on conflict (id) do nothing;

create policy documents_read on storage.objects for select to authenticated
  using (bucket_id = 'documents'
         and public.is_workspace_member(((storage.foldername(name))[1])::uuid));

create policy documents_upload on storage.objects for insert to authenticated
  with check (bucket_id = 'documents'
              and public.can_write(((storage.foldername(name))[1])::uuid));

create policy documents_remove on storage.objects for delete to authenticated
  using (bucket_id = 'documents'
         and (owner = auth.uid()
              or public.has_workspace_role(((storage.foldername(name))[1])::uuid,
                                           array['owner','admin']::public.workspace_role[])));

-- ===== migrations/20261201000003_features.sql =====
-- =====================================================================
-- SYNX — migracja 3: funkcje aplikacji
--  * zespół: dodawanie osób po e-mailu, tworzenie kolejnych firm
--  * automatyczny postęp projektu
--  * powiadomienia: przypisania, zmiany projektów, terminy, zaległe
--    zadania, nadchodzące wydarzenia, przypomnienia (co 5 minut, pg_cron)
--  * konfiguracja aplikacji (wersje, link do pobrania)
--  * synchronizacja w czasie rzeczywistym (Supabase Realtime)
-- =====================================================================

-- ---------------------------------------------------------------------
-- Dokumenty: znacznik zmian (synchronizacja przyrostowa)
-- ---------------------------------------------------------------------
alter table public.documents add column if not exists updated_at timestamptz not null default now();
create trigger documents_updated_at before update on public.documents
  for each row execute function public.set_updated_at();

-- ---------------------------------------------------------------------
-- Projekty: postęp liczony automatycznie z zadań (można wyłączyć)
-- ---------------------------------------------------------------------
alter table public.projects add column if not exists auto_progress boolean not null default true;

create or replace function public.recalc_project_progress(p uuid)
returns void language plpgsql security definer set search_path = public as $$
declare total int; done int;
begin
  if p is null then return; end if;
  select count(*), count(*) filter (where status = 'done')
    into total, done
    from public.tasks where project_id = p and deleted_at is null;
  update public.projects
     set progress = case when total = 0 then 0 else round(100.0 * done / total) end
   where id = p and auto_progress
     and progress is distinct from (case when total = 0 then 0 else round(100.0 * done / total) end);
end $$;

create or replace function public.tasks_project_progress()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if tg_op in ('INSERT', 'UPDATE') then perform public.recalc_project_progress(new.project_id); end if;
  if tg_op in ('UPDATE', 'DELETE') and (tg_op = 'DELETE' or old.project_id is distinct from new.project_id) then
    perform public.recalc_project_progress(old.project_id);
  end if;
  return null;
end $$;
create trigger tasks_project_progress after insert or update or delete on public.tasks
  for each row execute function public.tasks_project_progress();

-- ---------------------------------------------------------------------
-- Zespół
-- ---------------------------------------------------------------------
-- Dodaje istniejącego użytkownika SYNX do przestrzeni (tylko owner/admin)
create or replace function public.add_workspace_member(p_workspace uuid, p_email text, p_role public.workspace_role default 'member')
returns uuid language plpgsql security definer set search_path = public as $$
declare v_user uuid; v_id uuid;
begin
  if not public.has_workspace_role(p_workspace, array['owner','admin']::public.workspace_role[]) then
    raise exception 'Brak uprawnień do zarządzania zespołem' using errcode = '42501';
  end if;
  if p_role = 'owner' then
    raise exception 'Nie można nadać roli właściciela' using errcode = '42501';
  end if;
  select id into v_user from auth.users where lower(email) = lower(trim(p_email));
  if v_user is null then
    raise exception 'Osoba o adresie % nie ma jeszcze konta SYNX. Poproś ją o rejestrację.', p_email using errcode = 'P0002';
  end if;
  insert into public.workspace_members (workspace_id, user_id, role)
  values (p_workspace, v_user, p_role)
  on conflict (workspace_id, user_id) do update set role = excluded.role
  returning id into v_id;

  insert into public.notifications (workspace_id, user_id, type, title, body, entity_type, entity_id)
  select p_workspace, v_user, 'team.added', 'Dodano Cię do firmy ' || w.name,
         'Masz teraz dostęp do danych tej firmy w SYNX.', 'workspace', p_workspace
    from public.workspaces w where w.id = p_workspace;
  return v_id;
end $$;

-- Tworzy kolejną firmę (przestrzeń) zalogowanego użytkownika
create or replace function public.create_workspace(p_name text)
returns uuid language plpgsql security definer set search_path = public as $$
declare ws uuid;
begin
  if auth.uid() is null then raise exception 'Wymagane logowanie' using errcode = '42501'; end if;
  insert into public.workspaces (name, owner_id) values (trim(p_name), auth.uid()) returning id into ws;
  insert into public.workspace_members (workspace_id, user_id, role) values (ws, auth.uid(), 'owner');
  insert into public.workspace_modules (workspace_id, module_key)
  select ws, k from unnest(array['dashboard','calendar','tasks','projects','notes','notifications']) k;
  return ws;
end $$;

grant execute on function public.add_workspace_member(uuid, text, public.workspace_role) to authenticated;
grant execute on function public.create_workspace(text) to authenticated;

-- ---------------------------------------------------------------------
-- Powiadomienia
-- ---------------------------------------------------------------------
create index if not exists notifications_entity_idx on public.notifications (entity_id, type, user_id);

-- Czy użytkownik chce dany rodzaj powiadomień (domyślnie tak)
create or replace function public.wants_notification(p_user uuid, p_kind text)
returns boolean language sql stable security definer set search_path = public as $$
  select coalesce((select (s.notification_prefs ->> p_kind)::boolean from public.user_settings s where s.id = p_user), true);
$$;

-- Przypisanie zadania innej osobie
create or replace function public.notify_task_assigned()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.assignee_id is not null and new.deleted_at is null
     and new.assignee_id is distinct from auth.uid()
     and (tg_op = 'INSERT' or new.assignee_id is distinct from old.assignee_id)
     and public.wants_notification(new.assignee_id, 'deadlines') then
    insert into public.notifications (workspace_id, user_id, type, title, body, entity_type, entity_id)
    values (new.workspace_id, new.assignee_id, 'task.assigned', 'Nowe zadanie: ' || left(new.title, 200),
            coalesce((select 'Przypisał(a): ' || p.full_name from public.profiles p where p.id = auth.uid()), null),
            'task', new.id);
  end if;
  return null;
end $$;
create trigger tasks_notify_assigned after insert or update of assignee_id on public.tasks
  for each row execute function public.notify_task_assigned();

-- Zmiana statusu projektu — informacja dla pozostałych członków
create or replace function public.notify_project_change()
returns trigger language plpgsql security definer set search_path = public as $$
declare label text;
begin
  if new.status is distinct from old.status and new.deleted_at is null then
    label := case new.status when 'planned' then 'Planowany' when 'active' then 'W realizacji'
             when 'on_hold' then 'Wstrzymany' when 'completed' then 'Zakończony' else 'Anulowany' end;
    insert into public.notifications (workspace_id, user_id, type, title, body, entity_type, entity_id)
    select new.workspace_id, m.user_id, 'project.status', 'Projekt „' || left(new.name, 150) || '”: ' || label,
           null, 'project', new.id
      from public.workspace_members m
     where m.workspace_id = new.workspace_id
       and m.user_id is distinct from auth.uid()
       and public.wants_notification(m.user_id, 'projects');
  end if;
  return null;
end $$;
create trigger projects_notify_change after update of status on public.projects
  for each row execute function public.notify_project_change();

-- Generator przypomnień: uruchamiany co 5 minut przez pg_cron.
-- Każde powiadomienie powstaje tylko raz (sprawdzamy, czy już istnieje).
create or replace function public.generate_due_notifications()
returns integer language plpgsql security definer set search_path = public as $$
declare n integer := 0; c integer;
begin
  -- Zadania z terminem w ciągu 24 godzin
  insert into public.notifications (workspace_id, user_id, type, title, body, entity_type, entity_id, is_important)
  select t.workspace_id, coalesce(t.assignee_id, t.created_by), 'task.due_soon',
         'Zbliża się termin: ' || left(t.title, 200),
         'Termin: ' || to_char(t.due_at at time zone 'Europe/Warsaw', 'DD.MM.YYYY HH24:MI'),
         'task', t.id, t.priority in ('high', 'urgent')
    from public.tasks t
   where t.deleted_at is null and t.status <> 'done'
     and t.due_at between now() and now() + interval '24 hours'
     and coalesce(t.assignee_id, t.created_by) is not null
     and public.wants_notification(coalesce(t.assignee_id, t.created_by), 'deadlines')
     and not exists (select 1 from public.notifications x
                      where x.entity_id = t.id and x.type = 'task.due_soon'
                        and x.user_id = coalesce(t.assignee_id, t.created_by));
  get diagnostics c = row_count; n := n + c;

  -- Zaległe zadania
  insert into public.notifications (workspace_id, user_id, type, title, body, entity_type, entity_id, is_important)
  select t.workspace_id, coalesce(t.assignee_id, t.created_by), 'task.overdue',
         'Zaległe zadanie: ' || left(t.title, 200),
         'Termin minął ' || to_char(t.due_at at time zone 'Europe/Warsaw', 'DD.MM.YYYY HH24:MI'),
         'task', t.id, true
    from public.tasks t
   where t.deleted_at is null and t.status <> 'done' and t.due_at < now()
     and coalesce(t.assignee_id, t.created_by) is not null
     and public.wants_notification(coalesce(t.assignee_id, t.created_by), 'overdue')
     and not exists (select 1 from public.notifications x
                      where x.entity_id = t.id and x.type = 'task.overdue'
                        and x.user_id = coalesce(t.assignee_id, t.created_by));
  get diagnostics c = row_count; n := n + c;

  -- Wydarzenia zaczynające się w ciągu godziny (dla autora)
  insert into public.notifications (workspace_id, user_id, type, title, body, entity_type, entity_id, is_important)
  select e.workspace_id, e.created_by, 'event.upcoming',
         'Za chwilę: ' || left(e.title, 200),
         'Początek: ' || to_char(e.starts_at at time zone 'Europe/Warsaw', 'HH24:MI'),
         'event', e.id, e.is_important
    from public.events e
   where e.deleted_at is null and not e.all_day and e.created_by is not null
     and e.starts_at between now() and now() + interval '60 minutes'
     and public.wants_notification(e.created_by, 'events')
     and not exists (select 1 from public.notifications x
                      where x.entity_id = e.id and x.type = 'event.upcoming' and x.user_id = e.created_by);
  get diagnostics c = row_count; n := n + c;

  -- Własne przypomnienia ustawione w aplikacji
  with due as (
    update public.reminders r set sent_at = now()
     where r.sent_at is null and r.remind_at <= now()
    returning r.*
  )
  insert into public.notifications (workspace_id, user_id, type, title, body, entity_type, entity_id, is_important)
  select d.workspace_id, d.user_id, 'reminder',
         'Przypomnienie: ' || coalesce(
           (select left(e.title, 200) from public.events e where d.entity_type = 'event' and e.id = d.entity_id),
           (select left(t.title, 200) from public.tasks t where d.entity_type = 'task' and t.id = d.entity_id),
           'element SYNX'),
         null, d.entity_type, d.entity_id, true
    from due d;
  get diagnostics c = row_count; n := n + c;
  return n;
end $$;
revoke execute on function public.generate_due_notifications() from public, anon, authenticated;

-- Harmonogram co 5 minut (pg_cron jest dostępny w Supabase)
do $$
begin
  if exists (select 1 from pg_available_extensions where name = 'pg_cron') then
    create extension if not exists pg_cron with schema pg_catalog;
    perform cron.schedule('synx-due-notifications', '*/5 * * * *', 'select public.generate_due_notifications()');
  else
    raise notice 'pg_cron niedostępny — uruchom supabase/enable_cron.sql po włączeniu rozszerzenia';
  end if;
exception when others then
  raise notice 'Nie udało się włączyć pg_cron (%). Włącz rozszerzenie pg_cron w panelu Supabase i uruchom supabase/enable_cron.sql', sqlerrm;
end $$;

-- ---------------------------------------------------------------------
-- Konfiguracja aplikacji (sprawdzanie aktualizacji)
-- ---------------------------------------------------------------------
create table public.app_config (
  key        text primary key,
  value      text not null,
  updated_at timestamptz not null default now()
);
alter table public.app_config enable row level security;
create policy app_config_read on public.app_config for select to authenticated using (true);
grant select on public.app_config to authenticated;
insert into public.app_config (key, value) values
  ('latest_version', '1.0.0'),
  ('min_version', '1.0.0'),
  ('download_url', ''),
  ('release_notes', 'Pierwsza wersja SYNX.');

-- ---------------------------------------------------------------------
-- Realtime: zmiany w tych tabelach od razu trafiają do aplikacji
-- ---------------------------------------------------------------------
do $$
declare t text;
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    foreach t in array array['workspaces','workspace_members','workspace_modules','categories','tags',
                             'projects','tasks','task_tags','events','notes','note_tags','reminders',
                             'notifications','activity_log','documents','profiles','user_settings'] loop
      if not exists (select 1 from pg_publication_tables
                      where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = t) then
        execute format('alter publication supabase_realtime add table public.%I', t);
      end if;
    end loop;
  end if;
end $$;

-- ===== migrations/20261205000004_company_mode.sql =====
-- =====================================================================
-- SYNX — tryb jednej firmy
-- Każda nowa rejestracja trafia do GŁÓWNEJ firmy jako pracownik (member).
-- Tylko pierwsza osoba w pustej bazie zakłada firmę i zostaje właścicielem.
-- Właściciela nadaje się wyłącznie z Supabase → SQL Editor:
--   select public.make_owner('adres@email.pl');
-- Tryb można przełączyć:  update public.app_config set value = 'own_workspace' where key = 'signup_mode';
-- =====================================================================

alter table public.workspaces add column if not exists is_main boolean not null default false;
create unique index if not exists workspaces_one_main on public.workspaces (is_main) where is_main;

-- Najstarsza istniejąca firma staje się główną (jeśli żadna jeszcze nie jest)
update public.workspaces set is_main = true
 where id = (select id from public.workspaces order by created_at, owner_id, id limit 1)
   and not exists (select 1 from public.workspaces where is_main);

insert into public.app_config (key, value) values ('signup_mode', 'employee')
on conflict (key) do nothing;

-- Konta założone przy włączonym „Confirm email” (link nie działał) — potwierdź je
do $$ begin
  if exists (select 1 from information_schema.columns
              where table_schema = 'auth' and table_name = 'users' and column_name = 'email_confirmed_at') then
    execute 'update auth.users set email_confirmed_at = now() where email_confirmed_at is null';
  end if;
end $$;

-- ---------------------------------------------------------------------
-- Nowy użytkownik
-- ---------------------------------------------------------------------
create or replace function public.handle_new_user()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  ws   uuid;
  mode text := coalesce((select value from public.app_config where key = 'signup_mode'), 'employee');
  who  text := coalesce(new.raw_user_meta_data ->> 'full_name', split_part(new.email, '@', 1));
begin
  insert into public.profiles (id, full_name) values (new.id, who);

  if mode = 'employee' then
    select id into ws from public.workspaces where is_main limit 1;
    if ws is null then
      -- Brak oznaczonej głównej firmy: główną staje się najstarsza istniejąca
      select id into ws from public.workspaces order by created_at, owner_id, id limit 1;
      update public.workspaces set is_main = true where id = ws;
    end if;
  end if;

  if ws is null then
    -- Pusta baza (albo tryb „własna firma”): zakładamy firmę, użytkownik jest właścicielem
    insert into public.workspaces (name, owner_id, is_main)
    values (coalesce(new.raw_user_meta_data ->> 'company_name', 'Moja firma'), new.id,
            mode = 'employee' and not exists (select 1 from public.workspaces where is_main))
    returning id into ws;
    insert into public.workspace_members (workspace_id, user_id, role) values (ws, new.id, 'owner');
    insert into public.workspace_modules (workspace_id, module_key)
    select ws, k from unnest(array['dashboard','calendar','tasks','projects','notes','notifications']) k;
  else
    -- Firma już istnieje: nowa osoba dołącza jako pracownik
    insert into public.workspace_members (workspace_id, user_id, role) values (ws, new.id, 'member');
    insert into public.notifications (workspace_id, user_id, type, title, body, entity_type, entity_id)
    select ws, m.user_id, 'team.joined', 'Nowy pracownik: ' || who,
           coalesce(new.email, '') || ' zarejestrował(a) się w SYNX i dołączył(a) do firmy jako pracownik.',
           'workspace', ws
      from public.workspace_members m
     where m.workspace_id = ws and m.role in ('owner', 'admin');
  end if;

  insert into public.user_settings (id, active_workspace_id) values (new.id, ws);
  return new;
end $$;
revoke execute on function public.handle_new_user() from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- Nowe firmy mogą zakładać tylko właściciele
-- ---------------------------------------------------------------------
create or replace function public.create_workspace(p_name text)
returns uuid language plpgsql security definer set search_path = public as $$
declare ws uuid;
begin
  if auth.uid() is null then raise exception 'Wymagane logowanie' using errcode = '42501'; end if;
  if coalesce((select value from public.app_config where key = 'signup_mode'), 'employee') = 'employee'
     and not exists (select 1 from public.workspace_members where user_id = auth.uid() and role = 'owner') then
    raise exception 'Tylko właściciel może tworzyć nowe firmy' using errcode = '42501';
  end if;
  insert into public.workspaces (name, owner_id) values (trim(p_name), auth.uid()) returning id into ws;
  insert into public.workspace_members (workspace_id, user_id, role) values (ws, auth.uid(), 'owner');
  insert into public.workspace_modules (workspace_id, module_key)
  select ws, k from unnest(array['dashboard','calendar','tasks','projects','notes','notifications']) k;
  return ws;
end $$;
grant execute on function public.create_workspace(text) to authenticated;

-- ---------------------------------------------------------------------
-- Nadanie roli właściciela w głównej firmie — TYLKO z SQL Editora
-- ---------------------------------------------------------------------
create or replace function public.make_owner(p_email text)
returns text language plpgsql security definer set search_path = public as $$
declare v_user uuid; ws uuid;
begin
  select id into v_user from auth.users where lower(email) = lower(trim(p_email));
  if v_user is null then
    raise exception 'Nie ma konta z adresem %. Ta osoba musi się najpierw zarejestrować w SYNX.', p_email;
  end if;
  select id into ws from public.workspaces where is_main limit 1;
  if ws is null then raise exception 'Brak głównej firmy'; end if;

  insert into public.workspace_members (workspace_id, user_id, role) values (ws, v_user, 'owner')
  on conflict (workspace_id, user_id) do update set role = 'owner';

  insert into public.notifications (workspace_id, user_id, type, title, body, entity_type, entity_id)
  values (ws, v_user, 'team.added', 'Jesteś teraz właścicielem',
          'Otrzymałeś pełne uprawnienia właściciela w firmie.', 'workspace', ws);
  return 'OK: ' || p_email || ' jest teraz właścicielem';
end $$;
revoke execute on function public.make_owner(text) from public, anon, authenticated;

-- ===== migrations/20261214000005_approval.sql =====
-- =====================================================================
-- SYNX — zatwierdzanie pracowników
-- Rejestracja = tylko e-mail i hasło. Nowa osoba czeka na zatwierdzenie
-- i do tego czasu nie widzi ani nie zmienia żadnych danych firmy.
-- Właściciel (lub administrator) nadaje imię, nazwisko, stanowisko i rolę
-- — dopiero to otwiera dostęp. Pracownik nie zmieni sam swoich danych.
-- =====================================================================

alter table public.workspace_members add column if not exists approved  boolean not null default true;
alter table public.workspace_members add column if not exists email     text;
alter table public.workspace_members add column if not exists job_title text check (char_length(job_title) <= 120);
alter table public.profiles add column if not exists first_name text check (char_length(first_name) <= 60);
alter table public.profiles add column if not exists last_name  text check (char_length(last_name) <= 60);

update public.workspace_members m set email = u.email
  from auth.users u where u.id = m.user_id and m.email is null;
update public.workspace_members m set job_title = p.job_title
  from public.profiles p where p.id = m.user_id and m.job_title is null;

-- ---------------------------------------------------------------------
-- Uprawnienia: liczą się tylko zatwierdzone członkostwa
-- ---------------------------------------------------------------------
create or replace function public.is_workspace_member(ws uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from public.workspace_members m
    where m.workspace_id = ws and m.user_id = auth.uid() and m.approved
  );
$$;

create or replace function public.has_workspace_role(ws uuid, roles public.workspace_role[])
returns boolean language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from public.workspace_members m
    where m.workspace_id = ws and m.user_id = auth.uid() and m.approved and m.role = any (roles)
  );
$$;

-- Osoba oczekująca widzi tylko swój wiersz członkostwa (żeby wiedzieć, że czeka)
drop policy if exists members_select_self on public.workspace_members;
create policy members_select_self on public.workspace_members for select to authenticated
  using (user_id = auth.uid());

-- Profile: widzą je tylko zatwierdzeni członkowie tej samej firmy
drop policy if exists profiles_select on public.profiles;
create policy profiles_select on public.profiles for select to authenticated using (
  id = auth.uid() or exists (
    select 1 from public.workspace_members a
    join public.workspace_members b on a.workspace_id = b.workspace_id
    where a.user_id = auth.uid() and a.approved and b.user_id = profiles.id));

-- Imię, nazwisko i stanowisko zmienia tylko właściciel / administrator
create or replace function public.protect_profile_identity()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is not null and auth.uid() = new.id
     and (new.full_name  is distinct from old.full_name
       or new.first_name is distinct from old.first_name
       or new.last_name  is distinct from old.last_name
       or new.job_title  is distinct from old.job_title)
     and not exists (select 1 from public.workspace_members m
                      where m.user_id = auth.uid() and m.approved and m.role in ('owner', 'admin')) then
    raise exception 'Imię, nazwisko i stanowisko nadaje właściciel firmy' using errcode = '42501';
  end if;
  return new;
end $$;
drop trigger if exists profiles_protect_identity on public.profiles;
create trigger profiles_protect_identity before update on public.profiles
  for each row execute function public.protect_profile_identity();

-- Imię i e-mail członka kopiowane automatycznie
create or replace function public.member_display_name()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if tg_table_name = 'workspace_members' then
    new.display_name := (select full_name from public.profiles where id = new.user_id);
    new.email := coalesce(new.email, (select email from auth.users where id = new.user_id));
    return new;
  end if;
  update public.workspace_members set display_name = new.full_name where user_id = new.id;
  return null;
end $$;

-- ---------------------------------------------------------------------
-- Rejestracja: tylko e-mail i hasło
-- ---------------------------------------------------------------------
create or replace function public.handle_new_user()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  ws   uuid;
  mode text := coalesce((select value from public.app_config where key = 'signup_mode'), 'employee');
begin
  insert into public.profiles (id, full_name) values (new.id, nullif(trim(new.raw_user_meta_data ->> 'full_name'), ''));

  if mode = 'employee' then
    select id into ws from public.workspaces where is_main limit 1;
    if ws is null then
      select id into ws from public.workspaces order by created_at, owner_id, id limit 1;
      update public.workspaces set is_main = true where id = ws;
    end if;
  end if;

  if ws is null then
    -- Pierwsza osoba w pustej bazie (albo tryb „własna firma”): zakłada firmę i jest właścicielem
    update public.profiles set full_name = coalesce(full_name, split_part(new.email, '@', 1)) where id = new.id;
    insert into public.workspaces (name, owner_id, is_main)
    values (coalesce(new.raw_user_meta_data ->> 'company_name', 'Moja firma'), new.id,
            mode = 'employee' and not exists (select 1 from public.workspaces where is_main))
    returning id into ws;
    insert into public.workspace_members (workspace_id, user_id, role, approved, email)
    values (ws, new.id, 'owner', true, new.email);
    insert into public.workspace_modules (workspace_id, module_key)
    select ws, k from unnest(array['dashboard','calendar','tasks','projects','notes','notifications']) k;
  else
    -- Firma istnieje: nowa osoba czeka na zatwierdzenie przez właściciela
    insert into public.workspace_members (workspace_id, user_id, role, approved, email)
    values (ws, new.id, 'member', false, new.email);
    insert into public.notifications (workspace_id, user_id, type, title, body, entity_type, entity_id)
    select ws, m.user_id, 'team.pending', 'Nowa osoba czeka na zatwierdzenie',
           coalesce(new.email, '') || ' założył(a) konto. Nadaj imię, nazwisko i stanowisko w Ustawienia → Zespół.',
           'workspace', ws
      from public.workspace_members m
     where m.workspace_id = ws and m.approved and m.role in ('owner', 'admin');
  end if;

  insert into public.user_settings (id, active_workspace_id) values (new.id, ws);
  return new;
end $$;
revoke execute on function public.handle_new_user() from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- Zatwierdzenie / zmiana danych pracownika (właściciel lub administrator)
-- ---------------------------------------------------------------------
create or replace function public.set_member_details(
  p_member uuid, p_first text, p_last text, p_job text, p_role public.workspace_role default null)
returns void language plpgsql security definer set search_path = public as $$
declare m public.workspace_members%rowtype;
begin
  select * into m from public.workspace_members where id = p_member;
  if m.id is null then raise exception 'Nie znaleziono osoby' using errcode = 'P0002'; end if;
  if not public.has_workspace_role(m.workspace_id, array['owner','admin']::public.workspace_role[]) then
    raise exception 'Tylko właściciel lub administrator może nadawać dane pracownikom' using errcode = '42501';
  end if;
  if m.role = 'owner' and m.user_id <> auth.uid()
     and not public.has_workspace_role(m.workspace_id, array['owner']::public.workspace_role[]) then
    raise exception 'Danych właściciela nie może zmienić administrator' using errcode = '42501';
  end if;
  if p_role = 'owner' then
    raise exception 'Rolę właściciela nadaje się tylko z panelu Supabase' using errcode = '42501';
  end if;
  if coalesce(trim(p_first), '') = '' or coalesce(trim(p_last), '') = '' then
    raise exception 'Podaj imię i nazwisko' using errcode = '23514';
  end if;

  update public.profiles
     set first_name = trim(p_first), last_name = trim(p_last),
         full_name  = trim(p_first) || ' ' || trim(p_last),
         job_title  = nullif(trim(coalesce(p_job, '')), '')
   where id = m.user_id;

  update public.workspace_members
     set job_title = nullif(trim(coalesce(p_job, '')), ''),
         approved  = true,
         role      = case when m.role = 'owner' then m.role else coalesce(p_role, m.role) end
   where id = m.id;

  if not m.approved then
    insert into public.notifications (workspace_id, user_id, type, title, body, entity_type, entity_id)
    select m.workspace_id, m.user_id, 'team.approved', 'Witaj w firmie ' || w.name || '!',
           'Twoje konto zostało zatwierdzone. Masz już dostęp do SYNX.', 'workspace', m.workspace_id
      from public.workspaces w where w.id = m.workspace_id;
  end if;
end $$;
grant execute on function public.set_member_details(uuid, text, text, text, public.workspace_role) to authenticated;

-- Właściciel z panelu Supabase (zatwierdza od razu)
create or replace function public.make_owner(p_email text)
returns text language plpgsql security definer set search_path = public as $$
declare v_user uuid; ws uuid;
begin
  select id into v_user from auth.users where lower(email) = lower(trim(p_email));
  if v_user is null then
    raise exception 'Nie ma konta z adresem %. Ta osoba musi się najpierw zarejestrować w SYNX.', p_email;
  end if;
  select id into ws from public.workspaces where is_main limit 1;
  if ws is null then raise exception 'Brak głównej firmy'; end if;

  insert into public.workspace_members (workspace_id, user_id, role, approved) values (ws, v_user, 'owner', true)
  on conflict (workspace_id, user_id) do update set role = 'owner', approved = true;

  insert into public.notifications (workspace_id, user_id, type, title, body, entity_type, entity_id)
  values (ws, v_user, 'team.added', 'Jesteś teraz właścicielem',
          'Otrzymałeś pełne uprawnienia właściciela w firmie.', 'workspace', ws);
  return 'OK: ' || p_email || ' jest teraz właścicielem';
end $$;
revoke execute on function public.make_owner(text) from public, anon, authenticated;

-- Powiadomienia o projektach tylko dla zatwierdzonych
create or replace function public.notify_project_change()
returns trigger language plpgsql security definer set search_path = public as $$
declare label text;
begin
  if new.status is distinct from old.status and new.deleted_at is null then
    label := case new.status when 'planned' then 'Planowany' when 'active' then 'W realizacji'
             when 'on_hold' then 'Wstrzymany' when 'completed' then 'Zakończony' else 'Anulowany' end;
    insert into public.notifications (workspace_id, user_id, type, title, body, entity_type, entity_id)
    select new.workspace_id, m.user_id, 'project.status', 'Projekt „' || left(new.name, 150) || '”: ' || label,
           null, 'project', new.id
      from public.workspace_members m
     where m.workspace_id = new.workspace_id and m.approved
       and m.user_id is distinct from auth.uid()
       and public.wants_notification(m.user_id, 'projects');
  end if;
  return null;
end $$;

-- ===== migrations/20261219000006_task_start.sql =====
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

-- ===== migrations/20261219000007_founder.sql =====
-- =====================================================================
-- SYNX — Właściciel i współwłaściciele
-- Właściciel = osoba wpisana jako owner_id firmy (tylko ona może usunąć firmę).
-- Pozostałe osoby z rolą „owner” aplikacja pokazuje jako „Współwłaściciel”.
-- =====================================================================

-- Właściciela firmy (owner_id) może przekazać tylko on sam albo panel Supabase
create or replace function public.protect_workspace_founder()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.owner_id is distinct from old.owner_id
     and auth.uid() is not null and auth.uid() is distinct from old.owner_id then
    raise exception 'Właściciela firmy może zmienić tylko on sam' using errcode = '42501';
  end if;
  return new;
end $$;
drop trigger if exists workspaces_protect_founder on public.workspaces;
create trigger workspaces_protect_founder before update on public.workspaces
  for each row execute function public.protect_workspace_founder();

-- Nadanie współwłaściciela z panelu Supabase:  select public.make_owner('adres@email.pl');
create or replace function public.make_owner(p_email text)
returns text language plpgsql security definer set search_path = public as $$
declare v_user uuid; ws uuid;
begin
  select id into v_user from auth.users where lower(email) = lower(trim(p_email));
  if v_user is null then
    raise exception 'Nie ma konta z adresem %. Ta osoba musi się najpierw zarejestrować w SYNX.', p_email;
  end if;
  select id into ws from public.workspaces where is_main limit 1;
  if ws is null then raise exception 'Brak głównej firmy'; end if;

  insert into public.workspace_members (workspace_id, user_id, role, approved) values (ws, v_user, 'owner', true)
  on conflict (workspace_id, user_id) do update set role = 'owner', approved = true;

  insert into public.notifications (workspace_id, user_id, type, title, body, entity_type, entity_id)
  values (ws, v_user, 'team.added', 'Jesteś teraz współwłaścicielem',
          'Otrzymałeś pełne uprawnienia współwłaściciela firmy.', 'workspace', ws);
  return 'OK: ' || p_email || ' jest teraz współwłaścicielem';
end $$;
revoke execute on function public.make_owner(text) from public, anon, authenticated;

-- Właściciel głównej firmy z panelu Supabase:  select public.set_founder('adres@email.pl');
create or replace function public.set_founder(p_email text)
returns text language plpgsql security definer set search_path = public as $$
declare v_user uuid; ws uuid;
begin
  select id into v_user from auth.users where lower(email) = lower(trim(p_email));
  if v_user is null then raise exception 'Nie ma konta z adresem %', p_email; end if;
  select id into ws from public.workspaces where is_main limit 1;
  insert into public.workspace_members (workspace_id, user_id, role, approved) values (ws, v_user, 'owner', true)
  on conflict (workspace_id, user_id) do update set role = 'owner', approved = true;
  update public.workspaces set owner_id = v_user where id = ws;
  return 'OK: ' || p_email || ' jest Właścicielem firmy';
end $$;
revoke execute on function public.set_founder(text) from public, anon, authenticated;

-- ===== migrations/20261219000008_single_company.sql =====
-- =====================================================================
-- SYNX — jedna firma
-- Nikt (także właściciel) nie zakłada w aplikacji dodatkowych firm.
-- Każda rejestracja trafia do SYNX (główna firma) i czeka na zatwierdzenie.
-- =====================================================================
update public.app_config set value = 'employee' where key = 'signup_mode';
insert into public.app_config (key, value) values ('signup_mode', 'employee') on conflict (key) do nothing;

create or replace function public.create_workspace(p_name text)
returns uuid language plpgsql security definer set search_path = public as $$
declare ws uuid;
begin
  if auth.uid() is null then raise exception 'Wymagane logowanie' using errcode = '42501'; end if;
  if coalesce((select value from public.app_config where key = 'signup_mode'), 'employee') = 'employee' then
    raise exception 'SYNX działa w trybie jednej firmy — nowych firm nie można tworzyć' using errcode = '42501';
  end if;
  insert into public.workspaces (name, owner_id) values (trim(p_name), auth.uid()) returning id into ws;
  insert into public.workspace_members (workspace_id, user_id, role) values (ws, auth.uid(), 'owner');
  insert into public.workspace_modules (workspace_id, module_key)
  select ws, k from unnest(array['dashboard','calendar','tasks','projects','notes','notifications']) k;
  return ws;
end $$;
grant execute on function public.create_workspace(text) to authenticated;

-- ===== migrations/20261219000009_self_names.sql =====
-- =====================================================================
-- SYNX — imię i nazwisko wpisuje pracownik, stanowisko nadaje właściciel
-- Rejestracja: imię, nazwisko, e-mail, hasło. Dostęp po zatwierdzeniu,
-- przy którym właściciel / administrator nadaje stanowisko i rolę.
-- =====================================================================

create or replace function public.handle_new_user()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  ws   uuid;
  mode text := coalesce((select value from public.app_config where key = 'signup_mode'), 'employee');
begin
  insert into public.profiles (id, first_name, last_name, full_name)
  values (new.id,
          left(nullif(trim(new.raw_user_meta_data ->> 'first_name'), ''), 60),
          left(nullif(trim(new.raw_user_meta_data ->> 'last_name'), ''), 60),
          nullif(trim(coalesce(new.raw_user_meta_data ->> 'full_name',
                 concat_ws(' ', new.raw_user_meta_data ->> 'first_name', new.raw_user_meta_data ->> 'last_name'))), ''));

  if mode = 'employee' then
    select id into ws from public.workspaces where is_main limit 1;
    if ws is null then
      select id into ws from public.workspaces order by created_at, owner_id, id limit 1;
      update public.workspaces set is_main = true where id = ws;
    end if;
  end if;

  if ws is null then
    -- Pierwsza osoba w pustej bazie (albo tryb „własna firma”): zakłada firmę i jest właścicielem
    update public.profiles set full_name = coalesce(full_name, split_part(new.email, '@', 1)) where id = new.id;
    insert into public.workspaces (name, owner_id, is_main)
    values (coalesce(new.raw_user_meta_data ->> 'company_name', 'Moja firma'), new.id,
            mode = 'employee' and not exists (select 1 from public.workspaces where is_main))
    returning id into ws;
    insert into public.workspace_members (workspace_id, user_id, role, approved, email)
    values (ws, new.id, 'owner', true, new.email);
    insert into public.workspace_modules (workspace_id, module_key)
    select ws, k from unnest(array['dashboard','calendar','tasks','projects','notes','notifications']) k;
  else
    -- Firma istnieje: nowa osoba czeka na zatwierdzenie przez właściciela
    insert into public.workspace_members (workspace_id, user_id, role, approved, email)
    values (ws, new.id, 'member', false, new.email);
    insert into public.notifications (workspace_id, user_id, type, title, body, entity_type, entity_id)
    select ws, m.user_id, 'team.pending', 'Nowa osoba czeka na zatwierdzenie',
           coalesce(nullif(trim(concat_ws(' ', new.raw_user_meta_data ->> 'first_name', new.raw_user_meta_data ->> 'last_name')), ''), new.email, '')
             || ' założył(a) konto. Nadaj stanowisko w Ustawienia → Zespół i uprawnienia.',
           'workspace', ws
      from public.workspace_members m
     where m.workspace_id = ws and m.approved and m.role in ('owner', 'admin');
  end if;

  insert into public.user_settings (id, active_workspace_id) values (new.id, ws);
  return new;
end $$;
revoke execute on function public.handle_new_user() from public, anon, authenticated;

-- Każdy zmienia swoje imię i nazwisko; stanowisko — tylko właściciel / administrator
create or replace function public.protect_profile_identity()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is not null and auth.uid() = new.id
     and new.job_title is distinct from old.job_title
     and not exists (select 1 from public.workspace_members m
                      where m.user_id = auth.uid() and m.approved and m.role in ('owner', 'admin')) then
    raise exception 'Stanowisko nadaje właściciel firmy' using errcode = '42501';
  end if;
  return new;
end $$;

-- Zatwierdzenie: stanowisko i rola (imię i nazwisko opcjonalnie — tylko gdy podane)
create or replace function public.set_member_details(
  p_member uuid, p_first text, p_last text, p_job text, p_role public.workspace_role default null)
returns void language plpgsql security definer set search_path = public as $$
declare m public.workspace_members%rowtype;
begin
  select * into m from public.workspace_members where id = p_member;
  if m.id is null then raise exception 'Nie znaleziono osoby' using errcode = 'P0002'; end if;
  if not public.has_workspace_role(m.workspace_id, array['owner','admin']::public.workspace_role[]) then
    raise exception 'Tylko właściciel lub administrator może zatwierdzać pracowników' using errcode = '42501';
  end if;
  if m.role = 'owner' and m.user_id <> auth.uid()
     and not public.has_workspace_role(m.workspace_id, array['owner']::public.workspace_role[]) then
    raise exception 'Danych właściciela nie może zmienić administrator' using errcode = '42501';
  end if;
  if p_role = 'owner' then
    raise exception 'Rolę współwłaściciela nadaje się tylko z panelu Supabase' using errcode = '42501';
  end if;

  if coalesce(trim(p_first), '') <> '' and coalesce(trim(p_last), '') <> '' then
    update public.profiles
       set first_name = trim(p_first), last_name = trim(p_last), full_name = trim(p_first) || ' ' || trim(p_last)
     where id = m.user_id;
  end if;
  update public.profiles set job_title = nullif(trim(coalesce(p_job, '')), '') where id = m.user_id;

  update public.workspace_members
     set job_title = nullif(trim(coalesce(p_job, '')), ''),
         approved  = true,
         role      = case when m.role = 'owner' then m.role else coalesce(p_role, m.role) end
   where id = m.id;

  if not m.approved then
    insert into public.notifications (workspace_id, user_id, type, title, body, entity_type, entity_id)
    select m.workspace_id, m.user_id, 'team.approved', 'Witaj w firmie ' || w.name || '!',
           'Twoje konto zostało zatwierdzone. Masz już dostęp do SYNX.', 'workspace', m.workspace_id
      from public.workspaces w where w.id = m.workspace_id;
  end if;
end $$;
grant execute on function public.set_member_details(uuid, text, text, text, public.workspace_role) to authenticated;

-- ===== migrations/20261219000010_task_comments.sql =====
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

-- ===== migrations/20261219000011_push.sql =====
-- =====================================================================
-- SYNX — powiadomienia push (telefon / przeglądarka, także przy zamkniętej aplikacji)
-- Każde nowe powiadomienie w tabeli notifications wywołuje funkcję
-- Edge „synx-push”, która wysyła je na urządzenia odbiorcy.
-- Wymaga rozszerzenia pg_net (w Supabase: Database → Extensions → pg_net).
-- =====================================================================

alter table public.notifications add column if not exists pushed_at timestamptz;

insert into public.app_config (key, value)
values ('push_url', 'https://yaqzurziuppvhneixqcj.supabase.co/functions/v1/synx-push')
on conflict (key) do nothing;

do $$ begin
  create extension if not exists pg_net with schema extensions;
exception when others then
  raise notice 'pg_net niedostępny — włącz go w Database → Extensions, potem uruchom ten plik ponownie';
end $$;

create or replace function public.push_notification()
returns trigger language plpgsql security definer set search_path = public as $$
declare url text := (select value from public.app_config where key = 'push_url');
begin
  if url is null or url = '' then return null; end if;
  begin
    perform net.http_post(
      url := url,
      body := jsonb_build_object('id', new.id),
      headers := '{"Content-Type": "application/json"}'::jsonb,
      timeout_milliseconds := 5000
    );
  exception when others then
    null;  -- brak pg_net / błąd sieci nie może blokować zapisu powiadomienia
  end;
  return null;
end $$;
revoke execute on function public.push_notification() from public, anon, authenticated;

drop trigger if exists notifications_push on public.notifications;
create trigger notifications_push after insert on public.notifications
  for each row execute function public.push_notification();

-- ===== migrations/20261219000012_time_entries.sql =====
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

-- ===== migrations/20261219000013_time_managers_only.sql =====
-- =====================================================================
-- SYNX — czas pracy: poprawki tylko dla właściciela / administratora
-- Pracownik może wyłącznie włączyć i wyłączyć licznik (godzina = czas serwera)
-- oraz oglądać swoje godziny. Dodawanie ręczne, poprawki i usuwanie —
-- tylko właściciel, współwłaściciel i administrator (także za pracowników).
-- =====================================================================

drop policy if exists time_entries_insert on public.time_entries;
create policy time_entries_insert on public.time_entries for insert to authenticated with check (
  (user_id = auth.uid() and public.can_write(workspace_id))
  or public.has_workspace_role(workspace_id, array['owner','admin']::public.workspace_role[]));

drop policy if exists time_entries_update on public.time_entries;
create policy time_entries_update on public.time_entries for update to authenticated
  using ((user_id = auth.uid() and public.can_write(workspace_id))
         or public.has_workspace_role(workspace_id, array['owner','admin']::public.workspace_role[]))
  with check (public.is_workspace_member(workspace_id));

create or replace function public.guard_time_entry()
returns trigger language plpgsql security definer set search_path = public as $$
declare manager boolean;
begin
  manager := auth.uid() is null  -- panel Supabase / zadania serwera
             or public.has_workspace_role(new.workspace_id, array['owner','admin']::public.workspace_role[]);

  if tg_op = 'INSERT' then
    if not exists (select 1 from public.workspace_members m
                    where m.workspace_id = new.workspace_id and m.user_id = new.user_id and m.approved) then
      raise exception 'Ta osoba nie należy do firmy' using errcode = '23514';
    end if;
    if not manager then
      -- Pracownik: tylko start licznika, o czasie serwera
      new.started_at := now();
      new.ended_at := null;
      new.deleted_at := null;
    end if;
    return new;
  end if;

  -- UPDATE
  if new.user_id is distinct from old.user_id or new.workspace_id is distinct from old.workspace_id then
    raise exception 'Nie można przenieść wpisu czasu pracy' using errcode = '42501';
  end if;
  if not manager then
    -- Pracownik: tylko zatrzymanie własnego, trwającego licznika
    if old.ended_at is not null or new.ended_at is null
       or new.started_at is distinct from old.started_at
       or new.task_id is distinct from old.task_id
       or new.note is distinct from old.note
       or new.deleted_at is distinct from old.deleted_at then
      raise exception 'Godziny poprawia właściciel lub administrator' using errcode = '42501';
    end if;
    new.ended_at := least(now(), old.started_at + interval '24 hours');
  end if;
  return new;
end $$;

drop trigger if exists time_entries_protect on public.time_entries;
drop trigger if exists time_entries_guard on public.time_entries;
create trigger time_entries_guard before insert or update on public.time_entries
  for each row execute function public.guard_time_entry();

-- ===== migrations/20261219000014_checklist_recurring.sql =====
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

-- ===== migrations/20261220000015_finance.sql =====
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
