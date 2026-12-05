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
