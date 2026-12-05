-- Testy bezpieczeństwa i logiki bazy SYNX. Uruchomienie: psql -v ON_ERROR_STOP=1 -f rls_test.sql
-- Każdy blok kończy się NOTICE "OK: ..." albo przerywa test błędem.
\set ON_ERROR_STOP 1
set client_min_messages = notice;

-- Te testy sprawdzają izolację wielu firm, więc włączamy tryb „własna firma”
update public.app_config set value = 'own_workspace' where key = 'signup_mode';

-- Użytkownicy testowi (rejestracja tworzy im profil i własną przestrzeń)
insert into auth.users (id, email, raw_user_meta_data) values
 ('00000000-0000-0000-0000-00000000000a', 'alan@synx.test', '{"full_name":"Alan","company_name":"SYNX Developing"}'),
 ('00000000-0000-0000-0000-00000000000e', 'ewa@synx.test',  '{"full_name":"Ewa"}'),
 ('00000000-0000-0000-0000-00000000000f', 'ola@synx.test',  '{"full_name":"Ola"}'),
 ('00000000-0000-0000-0000-00000000000b', 'obcy@synx.test', '{"full_name":"Obcy"}');

do $$ begin
  assert (select count(*) from public.workspaces) = 4, 'każdy użytkownik dostaje przestrzeń';
  assert (select count(*) from public.workspace_modules) = 24, 'domyślne moduły';
  assert (select name from public.workspaces where owner_id = '00000000-0000-0000-0000-00000000000a') = 'SYNX Developing';
  raise notice 'OK: rejestracja tworzy profil, ustawienia, przestrzeń i moduły';
end $$;

-- Zapamiętaj id przestrzeni Alana
select id as alan_ws from public.workspaces where owner_id = '00000000-0000-0000-0000-00000000000a' \gset
set synx.alan_ws = :'alan_ws';

-- ===== Alan (właściciel) =====
set role authenticated;
set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000a';

insert into public.workspace_members (workspace_id, user_id, role) values
  (:'alan_ws', '00000000-0000-0000-0000-00000000000e', 'member'),
  (:'alan_ws', '00000000-0000-0000-0000-00000000000f', 'viewer');

insert into public.categories (id, workspace_id, scope, name) values
  ('10000000-0000-0000-0000-000000000001', :'alan_ws', 'task', 'Sprzedaż');
insert into public.projects (id, workspace_id, name, status, start_date, due_date) values
  ('20000000-0000-0000-0000-000000000001', :'alan_ws', 'Strona SYNX', 'active', '2026-12-01', '2027-01-31');
insert into public.tasks (id, workspace_id, project_id, title, priority, category_id, assignee_id, due_at) values
  ('30000000-0000-0000-0000-000000000001', :'alan_ws', '20000000-0000-0000-0000-000000000001', 'Logo SYNX', 'high',
   '10000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-00000000000e', now() + interval '1 day');
insert into public.events (workspace_id, title, starts_at, ends_at, task_id) values
  (:'alan_ws', 'Spotkanie z klientem', now() + interval '2 hours', now() + interval '3 hours', '30000000-0000-0000-0000-000000000001');
insert into public.notes (workspace_id, title, content, project_id) values
  (:'alan_ws', 'Pomysły', 'Moduł CRM w Q2', '20000000-0000-0000-0000-000000000001');
insert into public.tags (id, workspace_id, name) values ('40000000-0000-0000-0000-000000000001', :'alan_ws', 'pilne');
insert into public.task_tags (workspace_id, task_id, tag_id) values
  (:'alan_ws', '30000000-0000-0000-0000-000000000001', '40000000-0000-0000-0000-000000000001');

update public.tasks set status = 'done' where id = '30000000-0000-0000-0000-000000000001';
do $$ begin
  assert (select completed_at is not null from public.tasks where id = '30000000-0000-0000-0000-000000000001'), 'completed_at';
  assert (select count(*) from public.activity_log where action = 'completed') = 1, 'historia: ukończenie';
  assert (select count(*) from public.activity_log where project_id = '20000000-0000-0000-0000-000000000001') >= 3, 'historia projektu';
  raise notice 'OK: właściciel tworzy dane; status, completed_at i historia działają';
end $$;
update public.tasks set status = 'in_progress' where id = '30000000-0000-0000-0000-000000000001';
do $$ begin
  assert (select completed_at is null from public.tasks where id = '30000000-0000-0000-0000-000000000001'), 'reset completed_at';
end $$;

-- Walidacja: koniec wydarzenia przed początkiem
do $$ begin
  begin
    insert into public.events (workspace_id, title, starts_at, ends_at)
    values ((select id from public.workspaces limit 1), 'Zły', now(), now() - interval '1 hour');
    raise exception 'FAIL: walidacja dat';
  exception when check_violation then raise notice 'OK: walidacja dat wydarzenia';
  end;
end $$;

-- ===== Ewa (member) =====
set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000e';
do $$ begin
  assert (select count(*) from public.tasks) = 1, 'Ewa widzi zadanie firmy';
  assert (select count(*) from public.workspaces) = 2, 'Ewa widzi swoją i firmową przestrzeń';
  assert (select count(*) from public.profiles) = 3, 'Ewa widzi profile osób z przestrzeni (Alan, Ewa, Ola)';
  update public.profiles set full_name = 'Ewa Nowak' where id = auth.uid();
  assert (select display_name from public.workspace_members where user_id = auth.uid()
          and workspace_id = current_setting('synx.alan_ws')::uuid) = 'Ewa Nowak', 'imię skopiowane do członkostwa';
  update public.tasks set title = 'Logo SYNX v2' where id = '30000000-0000-0000-0000-000000000001';
  assert found, 'Ewa może edytować';
  -- Ewa nie może dodać członka ani nadać sobie admina
  begin
    update public.workspace_members set role = 'admin' where user_id = '00000000-0000-0000-0000-00000000000e'
      and workspace_id = (select id from public.workspaces where owner_id = '00000000-0000-0000-0000-00000000000a');
    if found then raise exception 'FAIL: eskalacja uprawnień'; end if;
  end;
  raise notice 'OK: członek widzi i edytuje dane firmy, nie może podnieść sobie uprawnień';
end $$;

-- ===== Ola (viewer) =====
set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000f';
do $$ begin
  assert (select count(*) from public.tasks) = 1, 'Ola widzi zadanie';
  update public.tasks set title = 'hack';
  assert not found, 'viewer nie edytuje';
  begin
    insert into public.notes (workspace_id, title)
    values ((select id from public.workspaces where owner_id = '00000000-0000-0000-0000-00000000000a'), 'x');
    raise exception 'FAIL: viewer zapisał notatkę';
  exception when insufficient_privilege then null;
  end;
  raise notice 'OK: obserwator (viewer) tylko czyta';
end $$;

-- ===== Obcy =====
set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000b';
do $$ begin
  assert (select count(*) from public.tasks) = 0, 'obcy nie widzi zadań';
  assert (select count(*) from public.projects) = 0, 'obcy nie widzi projektów';
  assert (select count(*) from public.notes) = 0, 'obcy nie widzi notatek';
  assert (select count(*) from public.activity_log) = 0, 'obcy nie widzi historii';
  assert (select count(*) from public.profiles) = 1, 'obcy widzi tylko swój profil';
  delete from public.tasks; assert not found, 'obcy nie usuwa';
  begin
    insert into public.tasks (workspace_id, title)
    values ('00000000-0000-0000-0000-000000000000', 'x');
    raise exception 'FAIL: obcy zapisał';
  exception when insufficient_privilege or foreign_key_violation then null;
  end;
  -- Obcy nie może podpiąć swojego zadania pod cudzy projekt
  begin
    insert into public.tasks (workspace_id, title, project_id)
    values ((select id from public.workspaces limit 1), 'x', '20000000-0000-0000-0000-000000000001');
    raise exception 'FAIL: powiązanie między przestrzeniami';
  exception when check_violation then null;
  end;
  -- Obcy nie może dopisać się do firmy Alana
  begin
    insert into public.workspace_members (workspace_id, user_id, role)
    values (current_setting('synx.alan_ws')::uuid, auth.uid(), 'member');
    raise exception 'FAIL: dopisanie';
  exception when insufficient_privilege then null;
  end;
  begin
    insert into public.workspace_members (workspace_id, user_id, role)
    values (current_setting('synx.alan_ws')::uuid, auth.uid(), 'owner');
    raise exception 'FAIL: dopisanie jako owner';
  exception when insufficient_privilege then null;
  end;
  raise notice 'OK: osoba spoza firmy nic nie widzi i nic nie zmieni';
end $$;

-- ===== Pliki (Storage) =====
set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000e';
insert into storage.objects (bucket_id, name) values ('documents', :'alan_ws' || '/abc/umowa.pdf');
set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000b';
do $$ begin
  assert (select count(*) from storage.objects) = 0, 'obcy nie widzi pliku';
  begin
    insert into storage.objects (bucket_id, name)
    values ('documents', (select id::text from public.workspaces where owner_id <> auth.uid() limit 1) || '/x/a.pdf');
    raise exception 'FAIL: upload do cudzej firmy';
  exception when insufficient_privilege or not_null_violation or invalid_text_representation then null;
  end;
  raise notice 'OK: pliki dostępne tylko dla członków przestrzeni';
end $$;

-- ===== Niezalogowany (anon) =====
reset role;
set role anon;
do $$ begin
  begin
    perform 1 from public.tasks;
    raise exception 'FAIL: anon czyta';
  exception when insufficient_privilege then raise notice 'OK: niezalogowany nie ma dostępu do danych';
  end;
end $$;

-- ===== Ochrona właściciela =====
reset role;
set role authenticated;
set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000a';
do $$ begin
  begin
    delete from public.workspace_members where role = 'owner'
      and workspace_id = (select id from public.workspaces where owner_id = auth.uid());
    raise exception 'FAIL: usunięto właściciela';
  exception when insufficient_privilege then raise notice 'OK: właściciela nie da się usunąć z firmy';
  end;
end $$;
reset role;
\echo 'TESTY BEZPIECZEŃSTWA ZALICZONE'
