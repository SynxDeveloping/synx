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
