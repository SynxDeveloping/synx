-- =====================================================================
-- SYNX — jedna firma
-- Nikt (także właściciel) nie zakłada w aplikacji dodatkowych firm.
-- Każda rejestracja trafia do SYNX (główna firma) i czeka na zatwierdzenie.
-- =====================================================================
update public.app_config set value = 'employee' where key = 'signup_mode';
insert into public.app_config (key, value) values ('signup_mode', 'employee') on conflict (key) do nothing;

create or replace function public.create_workspace(p_name text)
returns uuid language plpgsql security definer set search_path = public as $$
declare ws uuid;
begin
  if auth.uid() is null then raise exception 'Wymagane logowanie' using errcode = '42501'; end if;
  if coalesce((select value from public.app_config where key = 'signup_mode'), 'employee') = 'employee' then
    raise exception 'SYNX działa w trybie jednej firmy — nowych firm nie można tworzyć' using errcode = '42501';
  end if;
  insert into public.workspaces (name, owner_id) values (trim(p_name), auth.uid()) returning id into ws;
  insert into public.workspace_members (workspace_id, user_id, role) values (ws, auth.uid(), 'owner');
  insert into public.workspace_modules (workspace_id, module_key)
  select ws, k from unnest(array['dashboard','calendar','tasks','projects','notes','notifications']) k;
  return ws;
end $$;
grant execute on function public.create_workspace(text) to authenticated;
