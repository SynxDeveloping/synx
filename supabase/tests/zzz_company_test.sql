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
    update public.profiles set job_title = 'Szef' where id = auth.uid();
    raise exception 'FAIL: sam nadał sobie stanowisko';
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

-- Imię i nazwisko z rejestracji, stanowisko od właściciela (migracja 9)
insert into auth.users (id, email, raw_user_meta_data) values
 ('00000000-0000-0000-0000-0000000000d1', 'ola.nowak@synx.test', '{"first_name":"Ola","last_name":"Nowak"}');
do $$ begin
  assert (select full_name from public.profiles where id = '00000000-0000-0000-0000-0000000000d1') = 'Ola Nowak';
  assert (select display_name from public.workspace_members where user_id = '00000000-0000-0000-0000-0000000000d1') = 'Ola Nowak';
  assert exists (select 1 from public.notifications where type = 'team.pending' and body like 'Ola Nowak%');
end $$;
set role authenticated;
set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000d1';
do $$ begin
  update public.profiles set first_name = 'Aleksandra', full_name = 'Aleksandra Nowak' where id = auth.uid();
  begin
    update public.profiles set job_title = 'Prezes' where id = auth.uid();
    raise exception 'FAIL: sama nadała stanowisko';
  exception when insufficient_privilege then null;
  end;
end $$;
reset role;
set role authenticated;
set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000a';
do $$ begin
  perform public.set_member_details((select id from public.workspace_members where user_id = '00000000-0000-0000-0000-0000000000d1'),
                                    null, null, 'Księgowa', 'member');
  assert (select full_name || '|' || job_title from public.profiles where id = '00000000-0000-0000-0000-0000000000d1') = 'Aleksandra Nowak|Księgowa';
  assert (select approved and job_title = 'Księgowa' and display_name = 'Aleksandra Nowak'
            from public.workspace_members where user_id = '00000000-0000-0000-0000-0000000000d1');
  raise notice 'OK: imię i nazwisko wpisuje pracownik, stanowisko nadaje właściciel';
end $$;
reset role;
\echo 'TESTY IMION I STANOWISK ZALICZONE'

-- Komentarze i zdjęcia w zadaniach (migracja 10)
set role authenticated;
set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000a';
do $$
declare ws uuid := (select id from public.workspaces where is_main); tid uuid;
begin
  insert into public.tasks (workspace_id, title, assignee_id)
  values (ws, 'Montaż bramy', '00000000-0000-0000-0000-0000000000d1') returning id into tid;
  perform set_config('synx.tid', tid::text, false);
end $$;
reset role;
set role authenticated;
set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000d1';
do $$
declare ws uuid := (select id from public.workspaces where is_main); tid uuid := current_setting('synx.tid')::uuid;
begin
  insert into public.task_comments (workspace_id, task_id, body) values (ws, tid, 'Brama zamontowana, zdjęcie w załączniku');
  insert into public.documents (workspace_id, task_id, name, storage_path, mime_type, size_bytes)
  values (ws, tid, 'brama.jpg', ws || '/' || gen_random_uuid() || '/brama.jpg', 'image/jpeg', 1000);
  begin
    insert into public.task_comments (workspace_id, task_id, author_id, body)
    values (ws, tid, '00000000-0000-0000-0000-00000000000a', 'podszywam się');
    raise exception 'FAIL: komentarz w cudzym imieniu';
  exception when insufficient_privilege then null;
  end;
end $$;
reset role;
do $$ begin
  assert (select count(*) from public.notifications
           where user_id = '00000000-0000-0000-0000-00000000000a' and type = 'task.comment') = 2,
         'autor zadania dostaje 2 powiadomienia (komentarz + zdjęcie)';
  assert not exists (select 1 from public.notifications
           where user_id = '00000000-0000-0000-0000-0000000000d1' and type = 'task.comment'), 'autor komentarza bez powiadomienia';
end $$;
-- Alan nie edytuje cudzego tekstu, ale może usunąć komentarz
set role authenticated;
set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000a';
do $$ begin
  begin
    update public.task_comments set body = 'zmienione' where task_id = current_setting('synx.tid')::uuid;
    raise exception 'FAIL: edycja cudzego komentarza';
  exception when insufficient_privilege then null;
  end;
  update public.task_comments set deleted_at = now() where task_id = current_setting('synx.tid')::uuid;
  assert (select count(*) from public.task_comments where deleted_at is not null) = 1;
  raise notice 'OK: komentarze, zdjęcia i powiadomienia w zadaniach';
end $$;
reset role;
\echo 'TESTY KOMENTARZY ZALICZONE'

-- Ewidencja czasu pracy (migracje 12–13)
set role authenticated;
set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000d1';
do $$
declare ws uuid := (select id from public.workspaces where is_main);
begin
  -- Start licznika: czas podany przez telefon jest zastępowany czasem serwera
  insert into public.time_entries (workspace_id, started_at) values (ws, now() - interval '5 hours');
  assert (select started_at from public.time_entries where ended_at is null) = now(), 'start = czas serwera';
  begin
    insert into public.time_entries (workspace_id, started_at) values (ws, now());
    raise exception 'FAIL: dwa liczniki naraz';
  exception when unique_violation then null;
  end;
  -- Ręczny wpis pracownika zamienia się w zwykły start (bez końca) — i tu blokuje go unikalność
  begin
    insert into public.time_entries (workspace_id, started_at, ended_at) values (ws, now() - interval '9 hours', now());
    raise exception 'FAIL: ręczny wpis pracownika';
  exception when unique_violation then null;
  end;
  begin
    update public.time_entries set started_at = now() - interval '8 hours' where ended_at is null;
    raise exception 'FAIL: pracownik przesunął start';
  exception when insufficient_privilege then null;
  end;
  update public.time_entries set ended_at = now() + interval '3 hours' where ended_at is null;
  assert (select ended_at from public.time_entries limit 1) = now(), 'koniec = czas serwera';
  begin
    update public.time_entries set ended_at = now() + interval '1 hour';
    raise exception 'FAIL: poprawka zakończonego wpisu';
  exception when insufficient_privilege then null;
  end;
  begin
    update public.time_entries set deleted_at = now();
    raise exception 'FAIL: pracownik usunął godziny';
  exception when insufficient_privilege then null;
  end;
  begin
    insert into public.time_entries (workspace_id, user_id, started_at) values (ws, '00000000-0000-0000-0000-00000000000a', now());
    raise exception 'FAIL: wpis za kogoś innego';
  exception when insufficient_privilege then null;
  end;
  assert (select count(*) from public.time_entries) = 1, 'pracownik widzi swoje wpisy';
end $$;
reset role;
-- Inny pracownik nie widzi cudzych godzin
insert into auth.users (id, email, raw_user_meta_data) values
 ('00000000-0000-0000-0000-0000000000d2', 'piotr.t@synx.test', '{"first_name":"Piotr","last_name":"T"}');
update public.workspace_members set approved = true where user_id = '00000000-0000-0000-0000-0000000000d2';
set role authenticated;
set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000d2';
do $$ begin
  assert (select count(*) from public.time_entries) = 0, 'pracownik nie widzi cudzych godzin';
end $$;
reset role;
-- Właściciel: widzi, dodaje za pracownika, poprawia, usuwa
set role authenticated;
set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000a';
do $$
declare ws uuid := (select id from public.workspaces where is_main);
begin
  assert (select count(*) from public.time_entries) = 1, 'właściciel widzi godziny zespołu';
  insert into public.time_entries (workspace_id, user_id, started_at, ended_at, note)
  values (ws, '00000000-0000-0000-0000-0000000000d1', now() - interval '1 day 8 hours', now() - interval '1 day', 'Dopisane przez szefa');
  assert (select ended_at - started_at from public.time_entries where note = 'Dopisane przez szefa') = interval '8 hours';
  update public.time_entries set ended_at = started_at + interval '7 hours' where note = 'Dopisane przez szefa';
  update public.time_entries set deleted_at = now() where note = 'Dopisane przez szefa';
  begin
    update public.time_entries set user_id = auth.uid();
    raise exception 'FAIL: przepisanie godzin';
  exception when insufficient_privilege then null;
  end;
  begin
    insert into public.time_entries (workspace_id, user_id, started_at, ended_at)
    values (ws, '00000000-0000-0000-0000-0000000000e9', now() - interval '1 hour', now());
    raise exception 'FAIL: wpis dla obcej osoby';
  exception when check_violation or foreign_key_violation then null;
  end;
  raise notice 'OK: ewidencja czasu pracy — poprawki tylko właściciel / administrator';
end $$;
reset role;
\echo 'TESTY CZASU PRACY ZALICZONE'

-- Listy kontrolne i zadania powtarzalne (migracja 14)
set role authenticated;
set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000d1';
do $$
declare ws uuid := (select id from public.workspaces where is_main); tid uuid; nid uuid;
begin
  insert into public.tasks (workspace_id, title, due_at, start_at, recurrence)
  values (ws, 'Przegląd auta', '2026-01-09 16:00+01', '2026-01-09 08:00+01', 'weekdays') returning id into tid;  -- piątek
  insert into public.task_checklist_items (workspace_id, task_id, title, position) values
    (ws, tid, 'Olej', 1), (ws, tid, 'Opony', 2);
  update public.task_checklist_items set done = true where task_id = tid and title = 'Olej';
  assert (select done_by from public.task_checklist_items where title = 'Olej' and task_id = tid) = auth.uid(), 'kto odhaczył';

  update public.tasks set status = 'done' where id = tid;
  select recurrence_next_id into nid from public.tasks where id = tid;
  assert nid is not null, 'powstało kolejne zadanie';
  -- piątek + dzień roboczy = poniedziałek (bo zadanie dawno po terminie → najbliższy przyszły dzień roboczy)
  assert extract(isodow from (select due_at from public.tasks where id = nid) at time zone 'Europe/Warsaw') between 1 and 5;
  assert (select due_at - start_at from public.tasks where id = nid) = interval '8 hours', 'zachowane godziny';
  assert (select status from public.tasks where id = nid) = 'todo';
  assert (select count(*) from public.task_checklist_items where task_id = nid and not done) = 2, 'lista skopiowana i odznaczona';

  -- Ponowne odhaczenie nie tworzy duplikatu
  update public.tasks set status = 'todo' where id = tid;
  update public.tasks set status = 'done' where id = tid;
  assert (select count(*) from public.tasks where title = 'Przegląd auta') = 2, 'bez duplikatów';
  raise notice 'OK: listy kontrolne i zadania powtarzalne';
end $$;
reset role;
-- Obserwator nie odhacza
do $$ begin
  assert public.next_occurrence('2026-01-31 10:00+01', 'monthly') = '2026-02-28 10:00+01', 'miesiąc: koniec lutego';
end $$;
\echo 'TESTY LIST I POWTARZANIA ZALICZONE'

-- Finanse (migracja 15): tylko właściciel / administrator
set role authenticated;
set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000a';
do $$
declare ws uuid := (select id from public.workspaces where is_main);
begin
  insert into public.finance_entries (workspace_id, kind, amount, title, category)
  values (ws, 'income', 12500.50, 'Faktura 1/2026', 'Usługi'),
         (ws, 'expense', 3200, 'Materiały', 'Materiały');
  begin
    insert into public.finance_entries (workspace_id, kind, amount, title) values (ws, 'expense', -5, 'x');
    raise exception 'FAIL: ujemna kwota';
  exception when check_violation then null;
  end;
  assert (select sum(case kind when 'income' then amount else -amount end) from public.finance_entries) = 9300.50;
end $$;
reset role;
set role authenticated;
set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000d2';
do $$
declare ws uuid := (select id from public.workspaces where is_main);
begin
  assert (select count(*) from public.finance_entries) = 0, 'pracownik nie widzi finansów';
  begin
    insert into public.finance_entries (workspace_id, kind, amount, title) values (ws, 'expense', 10, 'x');
    raise exception 'FAIL: pracownik dodał wydatek';
  exception when insufficient_privilege then null;
  end;
  raise notice 'OK: finanse tylko dla właściciela / administratora';
end $$;
reset role;
\echo 'TESTY FINANSÓW ZALICZONE'
