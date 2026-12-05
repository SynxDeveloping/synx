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
