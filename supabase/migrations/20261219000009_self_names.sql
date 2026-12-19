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
