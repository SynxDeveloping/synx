-- Tryb jednej firmy (migracja 4): nowi użytkownicy dołączają jako pracownicy
\set ON_ERROR_STOP 1
update public.app_config set value = 'employee' where key = 'signup_mode';

insert into auth.users (id, email, raw_user_meta_data) values
 ('00000000-0000-0000-0000-0000000000c1', 'nowy@synx.test', '{"full_name":"Nowy","company_name":"Moja własna"}');

do $$
declare ws uuid := (select id from public.workspaces where is_main);
begin
  assert (select count(*) from public.workspaces where is_main) = 1, 'jedna główna firma';
  assert (select name from public.workspaces where is_main) = 'SYNX Developing', 'główna = najstarsza (Alana)';
  assert not exists (select 1 from public.workspaces where owner_id = '00000000-0000-0000-0000-0000000000c1'), 'brak własnej firmy';
  assert (select role from public.workspace_members where user_id = '00000000-0000-0000-0000-0000000000c1') = 'member';
  assert (select count(*) from public.workspace_members where user_id = '00000000-0000-0000-0000-0000000000c1') = 1;
  assert (select not approved from public.workspace_members where user_id = '00000000-0000-0000-0000-0000000000c1'), 'czeka na zatwierdzenie';
  assert (select email from public.workspace_members where user_id = '00000000-0000-0000-0000-0000000000c1') = 'nowy@synx.test';
  assert (select active_workspace_id from public.user_settings where id = '00000000-0000-0000-0000-0000000000c1') = ws;
  assert exists (select 1 from public.notifications where user_id = '00000000-0000-0000-0000-00000000000a' and type = 'team.pending');
  raise notice 'OK: nowa rejestracja = pracownik w głównej firmie, właściciel dostaje powiadomienie';
end $$;

-- Oczekujący nic nie widzi i nic nie zmienia (poza swoim wierszem członkostwa)
set role authenticated;
set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000c1';
do $$ begin
  assert (select count(*) from public.tasks) = 0, 'oczekujący widzi zadania';
  assert (select count(*) from public.events) = 0, 'oczekujący widzi wydarzenia';
  assert (select count(*) from public.projects) = 0, 'oczekujący widzi projekty';
  assert (select count(*) from public.workspaces) = 0, 'oczekujący widzi firmę';
  assert (select count(*) from public.profiles where id <> auth.uid()) = 0, 'oczekujący widzi profile';
  assert (select count(*) from public.workspace_members) = 1, 'oczekujący widzi tylko siebie';
  begin
    insert into public.tasks (workspace_id, title) values ((select workspace_id from public.workspace_members where user_id = auth.uid()), 'x');
    raise exception 'FAIL: oczekujący dodał zadanie';
  exception when insufficient_privilege then null;
  end;
  begin
    update public.profiles set full_name = 'Szef' where id = auth.uid();
    raise exception 'FAIL: sam zmienił imię';
  exception when insufficient_privilege then null;
  end;
  begin
    perform public.set_member_details((select id from public.workspace_members where user_id = auth.uid()), 'A', 'B', 'Szef');
    raise exception 'FAIL: sam się zatwierdził';
  exception when insufficient_privilege then null;
  end;
  raise notice 'OK: osoba oczekująca nie ma dostępu do danych i nie zatwierdzi się sama';
end $$;
reset role;

-- Alan zatwierdza: imię, nazwisko, stanowisko, rola
set role authenticated;
set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000a';
do $$
declare mid uuid := (select id from public.workspace_members where user_id = '00000000-0000-0000-0000-0000000000c1');
begin
  assert (select count(*) from public.workspace_members where not approved) >= 1, 'właściciel widzi oczekujących';
  begin
    perform public.set_member_details(mid, 'Jan', 'Kowalski', 'Magazynier', 'owner');
    raise exception 'FAIL: nadał właściciela';
  exception when insufficient_privilege then null;
  end;
  perform public.set_member_details(mid, ' Jan ', 'Kowalski', 'Magazynier', 'member');
  assert (select full_name from public.profiles where id = '00000000-0000-0000-0000-0000000000c1') = 'Jan Kowalski';
  assert (select approved and display_name = 'Jan Kowalski' and job_title = 'Magazynier'
            from public.workspace_members where id = mid);
  raise notice 'OK: właściciel zatwierdza i nadaje imię, nazwisko i stanowisko';
end $$;
reset role;

set role authenticated;
set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000c1';
do $$ begin
  assert (select count(*) from public.workspaces) = 1, 'po zatwierdzeniu widzi firmę';
  assert exists (select 1 from public.notifications where user_id = auth.uid() and type = 'team.approved');
  insert into public.tasks (workspace_id, title) values ((select id from public.workspaces where is_main), 'Pierwsze zadanie');
  begin
    update public.profiles set job_title = 'Prezes' where id = auth.uid();
    raise exception 'FAIL: sam zmienił stanowisko';
  exception when insufficient_privilege then null;
  end;
  raise notice 'OK: po zatwierdzeniu pracownik pracuje, ale nie zmienia swoich danych';
end $$;
reset role;

-- Pracownik nie może się sam awansować ani tworzyć firm
set role authenticated;
set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000c1';
do $$ begin
  begin
    perform public.create_workspace('Moja');
    raise exception 'FAIL: pracownik utworzył firmę';
  exception when insufficient_privilege then null;
  end;
  begin
    perform public.make_owner('nowy@synx.test');
    raise exception 'FAIL: pracownik wywołał make_owner';
  exception when insufficient_privilege then null;
  end;
  begin
    update public.workspace_members set role = 'owner' where user_id = auth.uid();
    if (select role from public.workspace_members where user_id = auth.uid()) = 'owner' then
      raise exception 'FAIL: samoawans';
    end if;
  exception when insufficient_privilege then null;
  end;
  raise notice 'OK: pracownik nie tworzy firm i nie nadaje sobie właściciela';
end $$;
reset role;

-- Właściciel z SQL Editora
do $$ begin
  assert public.make_owner('NOWY@synx.test') like 'OK:%';
  assert (select role from public.workspace_members where user_id = '00000000-0000-0000-0000-0000000000c1'
            and workspace_id = (select id from public.workspaces where is_main)) = 'owner';
  begin
    perform public.make_owner('brak@synx.test');
    raise exception 'FAIL: nieistniejący adres';
  exception when raise_exception then
    if sqlerrm like 'FAIL%' then raise; end if;
  end;
  raise notice 'OK: make_owner nadaje właściciela w głównej firmie';
end $$;

-- Tryb jednej firmy: nawet właściciel nie tworzy nowych firm
set role authenticated;
set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000c1';
do $$ begin
  begin
    perform public.create_workspace('Druga firma Nowego');
    raise exception 'FAIL: utworzono drugą firmę';
  exception when insufficient_privilege then null;
  end;
  raise notice 'OK: w trybie jednej firmy nie powstają nowe firmy';
end $$;
reset role;
\echo 'TESTY TRYBU FIRMY ZALICZONE'

-- Zadanie od–do (migracja 6)
do $$
declare ws uuid := (select id from public.workspaces where is_main);
begin
  insert into public.tasks (workspace_id, title, start_at, due_at)
  values (ws, 'Malowanie hali', '2026-01-12 08:00+01', '2026-01-15 17:00+01');
  begin
    insert into public.tasks (workspace_id, title, start_at, due_at)
    values (ws, 'Zły zakres', '2026-01-15 08:00+01', '2026-01-12 17:00+01');
    raise exception 'FAIL: „do” przed „od”';
  exception when check_violation then null;
  end;
  raise notice 'OK: zadanie od–do zapisane, odwrotny zakres odrzucony';
end $$;
\echo 'TESTY ZADAŃ OD–DO ZALICZONE'

-- Właściciel / współwłaściciel (migracja 7) — jak w panelu Supabase (bez zalogowanego użytkownika)
reset request.jwt.claim.sub;
do $$ begin
  assert public.set_founder('nowy@synx.test') like 'OK:%';
  assert (select owner_id from public.workspaces where is_main) = '00000000-0000-0000-0000-0000000000c1';
  perform public.set_founder('alan@synx.test');
end $$;
set role authenticated;
set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000c1';
do $$ begin
  begin
    update public.workspaces set owner_id = auth.uid() where is_main;
    raise exception 'FAIL: współwłaściciel przejął firmę';
  exception when insufficient_privilege then null;
  end;
  begin
    perform public.set_founder('nowy@synx.test');
    raise exception 'FAIL: wywołał set_founder';
  exception when insufficient_privilege then null;
  end;
  raise notice 'OK: współwłaściciel nie przejmie roli Właściciela';
end $$;
reset role;
\echo 'TESTY WŁAŚCICIELA ZALICZONE'
