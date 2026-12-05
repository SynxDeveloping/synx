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
  assert (select active_workspace_id from public.user_settings where id = '00000000-0000-0000-0000-0000000000c1') = ws;
  assert exists (select 1 from public.notifications where user_id = '00000000-0000-0000-0000-00000000000a' and type = 'team.joined');
  raise notice 'OK: nowa rejestracja = pracownik w głównej firmie, właściciel dostaje powiadomienie';
end $$;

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

-- Nowy właściciel może tworzyć firmy
set role authenticated;
set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000c1';
do $$ begin
  perform public.create_workspace('Druga firma Nowego');
  raise notice 'OK: właściciel może utworzyć kolejną firmę';
end $$;
reset role;
\echo 'TESTY TRYBU FIRMY ZALICZONE'
