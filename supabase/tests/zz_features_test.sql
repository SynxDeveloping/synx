-- Testy funkcji z migracji 3 (uruchamiane po rls_test.sql na tych samych danych)
\set ON_ERROR_STOP 1
select id as alan_ws from public.workspaces where owner_id = '00000000-0000-0000-0000-00000000000a' and name = 'SYNX Developing' \gset
set synx.alan_ws = :'alan_ws';

-- ===== Zespół =====
set role authenticated;
set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000a';
do $$
declare ws uuid := current_setting('synx.alan_ws')::uuid;
begin
  perform public.add_workspace_member(ws, 'OBCY@synx.test', 'viewer');
  assert (select role from public.workspace_members where workspace_id = ws
          and user_id = '00000000-0000-0000-0000-00000000000b') = 'viewer', 'dodano po e-mailu';
  begin
    perform public.add_workspace_member(ws, 'nikt@nigdzie.pl', 'member');
    raise exception 'FAIL: nieistniejący e-mail';
  exception when no_data_found then null;
  end;
  begin
    perform public.add_workspace_member(ws, 'ewa@synx.test', 'owner');
    raise exception 'FAIL: nadanie ownera';
  exception when insufficient_privilege then null;
  end;
  raise notice 'OK: właściciel dodaje osoby po e-mailu, bez nadawania roli właściciela';
end $$;

set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000e';
do $$ begin
  begin
    perform public.add_workspace_member(current_setting('synx.alan_ws')::uuid, 'ola@synx.test', 'admin');
    raise exception 'FAIL: członek zarządza zespołem';
  exception when insufficient_privilege then null;
  end;
  assert (select count(*) from public.notifications where type = 'task.assigned') = 1, 'Ewa dostała powiadomienie o przypisaniu';
  raise notice 'OK: zwykły członek nie zarządza zespołem; przypisanie zadania tworzy powiadomienie';
end $$;

set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000b';
do $$
declare ws uuid;
begin
  ws := public.create_workspace('Druga firma');
  assert (select role from public.workspace_members where workspace_id = ws and user_id = auth.uid()) = 'owner';
  assert (select count(*) from public.workspace_modules where workspace_id = ws) = 6;
  assert (select count(*) from public.notifications where type = 'team.added') = 1, 'obcy dostał info o dodaniu';
  raise notice 'OK: tworzenie kolejnej firmy';
end $$;

-- ===== Postęp projektu =====
set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000a';
do $$
declare ws uuid := current_setting('synx.alan_ws')::uuid;
        p uuid := '20000000-0000-0000-0000-000000000001';
        acts int;
begin
  insert into public.tasks (workspace_id, project_id, title, status) values (ws, p, 'Domena', 'done');
  insert into public.tasks (workspace_id, project_id, title) values (ws, p, 'Hosting');
  insert into public.tasks (workspace_id, project_id, title) values (ws, p, 'Treści');
  -- 1 z 4 zadań zakończone (Logo jest "w trakcie")
  assert (select progress from public.projects where id = p) = 25, 'postęp 25%';
  update public.tasks set status = 'done' where project_id = p and title = 'Hosting';
  assert (select progress from public.projects where id = p) = 50, 'postęp 50%';
  update public.tasks set deleted_at = now() where project_id = p and title = 'Treści';
  assert (select progress from public.projects where id = p) = 67, 'postęp po usunięciu 67%';
  select count(*) into acts from public.activity_log where entity_type = 'projects' and action = 'updated';
  assert acts = 0, 'automatyczny postęp nie zaśmieca historii';
  raise notice 'OK: postęp projektu liczy się sam z zadań';
end $$;

-- Zmiana statusu projektu -> powiadomienia dla innych członków
update public.projects set status = 'on_hold' where id = '20000000-0000-0000-0000-000000000001';
reset role;
do $$ begin
  assert (select count(*) from public.notifications where type = 'project.status') = 3,
    'Ewa, Ola i Obcy (członkowie poza Alanem) dostali info o projekcie';
  assert (select count(*) from public.notifications where type = 'project.status'
          and user_id = '00000000-0000-0000-0000-00000000000a') = 0, 'autor zmiany nie dostaje powiadomienia';
  raise notice 'OK: zmiana statusu projektu powiadamia zespół';
end $$;

-- ===== Generator powiadomień o terminach =====
insert into public.tasks (workspace_id, title, due_at, created_by)
values (:'alan_ws', 'Faktura VAT', now() - interval '1 day', '00000000-0000-0000-0000-00000000000a');
insert into public.events (workspace_id, title, starts_at, ends_at, created_by)
values (:'alan_ws', 'Telefon do księgowej', now() + interval '30 minutes', now() + interval '45 minutes',
        '00000000-0000-0000-0000-00000000000a');
insert into public.reminders (workspace_id, user_id, entity_type, entity_id, remind_at)
select :'alan_ws', '00000000-0000-0000-0000-00000000000a', 'event', id, now() - interval '1 minute'
  from public.events where title = 'Telefon do księgowej';
update public.user_settings set notification_prefs = notification_prefs || '{"deadlines": false}'::jsonb
 where id = '00000000-0000-0000-0000-00000000000e';

do $$
declare first int; second int;
begin
  first := public.generate_due_notifications();
  second := public.generate_due_notifications();
  assert first = 3, format('3 powiadomienia (zaległe, wydarzenie, przypomnienie), jest %s', first);
  assert second = 0, 'drugie uruchomienie nie dubluje';
  assert (select count(*) from public.notifications where type = 'task.due_soon') = 0,
    'Ewa wyłączyła powiadomienia o terminach';
  assert (select sent_at is not null from public.reminders limit 1), 'przypomnienie oznaczone jako wysłane';
  raise notice 'OK: powiadomienia o terminach, wydarzeniach i przypomnieniach (bez duplikatów, wg preferencji)';
end $$;

-- ===== Konfiguracja aplikacji =====
set role authenticated;
set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000f';
do $$ begin
  assert (select value from public.app_config where key = 'min_version') = '1.0.0';
  begin
    update public.app_config set value = '9.9.9' where key = 'min_version';
    raise exception 'FAIL: zmiana konfiguracji';
  exception when insufficient_privilege then null;
  end;
  raise notice 'OK: konfigurację aplikacji można czytać, ale nie zmieniać';
end $$;
reset role;
\echo 'TESTY FUNKCJI ZALICZONE'
