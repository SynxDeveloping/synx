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
