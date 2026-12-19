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
