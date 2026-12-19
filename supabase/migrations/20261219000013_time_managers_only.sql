-- =====================================================================
-- SYNX — czas pracy: poprawki tylko dla właściciela / administratora
-- Pracownik może wyłącznie włączyć i wyłączyć licznik (godzina = czas serwera)
-- oraz oglądać swoje godziny. Dodawanie ręczne, poprawki i usuwanie —
-- tylko właściciel, współwłaściciel i administrator (także za pracowników).
-- =====================================================================

drop policy if exists time_entries_insert on public.time_entries;
create policy time_entries_insert on public.time_entries for insert to authenticated with check (
  (user_id = auth.uid() and public.can_write(workspace_id))
  or public.has_workspace_role(workspace_id, array['owner','admin']::public.workspace_role[]));

drop policy if exists time_entries_update on public.time_entries;
create policy time_entries_update on public.time_entries for update to authenticated
  using ((user_id = auth.uid() and public.can_write(workspace_id))
         or public.has_workspace_role(workspace_id, array['owner','admin']::public.workspace_role[]))
  with check (public.is_workspace_member(workspace_id));

create or replace function public.guard_time_entry()
returns trigger language plpgsql security definer set search_path = public as $$
declare manager boolean;
begin
  manager := auth.uid() is null  -- panel Supabase / zadania serwera
             or public.has_workspace_role(new.workspace_id, array['owner','admin']::public.workspace_role[]);

  if tg_op = 'INSERT' then
    if not exists (select 1 from public.workspace_members m
                    where m.workspace_id = new.workspace_id and m.user_id = new.user_id and m.approved) then
      raise exception 'Ta osoba nie należy do firmy' using errcode = '23514';
    end if;
    if not manager then
      -- Pracownik: tylko start licznika, o czasie serwera
      new.started_at := now();
      new.ended_at := null;
      new.deleted_at := null;
    end if;
    return new;
  end if;

  -- UPDATE
  if new.user_id is distinct from old.user_id or new.workspace_id is distinct from old.workspace_id then
    raise exception 'Nie można przenieść wpisu czasu pracy' using errcode = '42501';
  end if;
  if not manager then
    -- Pracownik: tylko zatrzymanie własnego, trwającego licznika
    if old.ended_at is not null or new.ended_at is null
       or new.started_at is distinct from old.started_at
       or new.task_id is distinct from old.task_id
       or new.note is distinct from old.note
       or new.deleted_at is distinct from old.deleted_at then
      raise exception 'Godziny poprawia właściciel lub administrator' using errcode = '42501';
    end if;
    new.ended_at := least(now(), old.started_at + interval '24 hours');
  end if;
  return new;
end $$;

drop trigger if exists time_entries_protect on public.time_entries;
drop trigger if exists time_entries_guard on public.time_entries;
create trigger time_entries_guard before insert or update on public.time_entries
  for each row execute function public.guard_time_entry();
