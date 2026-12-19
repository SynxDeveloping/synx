-- =====================================================================
-- SYNX — powiadomienia push (telefon / przeglądarka, także przy zamkniętej aplikacji)
-- Każde nowe powiadomienie w tabeli notifications wywołuje funkcję
-- Edge „synx-push”, która wysyła je na urządzenia odbiorcy.
-- Wymaga rozszerzenia pg_net (w Supabase: Database → Extensions → pg_net).
-- =====================================================================

alter table public.notifications add column if not exists pushed_at timestamptz;

insert into public.app_config (key, value)
values ('push_url', 'https://yaqzurziuppvhneixqcj.supabase.co/functions/v1/synx-push')
on conflict (key) do nothing;

do $$ begin
  create extension if not exists pg_net with schema extensions;
exception when others then
  raise notice 'pg_net niedostępny — włącz go w Database → Extensions, potem uruchom ten plik ponownie';
end $$;

create or replace function public.push_notification()
returns trigger language plpgsql security definer set search_path = public as $$
declare url text := (select value from public.app_config where key = 'push_url');
begin
  if url is null or url = '' then return null; end if;
  begin
    perform net.http_post(
      url := url,
      body := jsonb_build_object('id', new.id),
      headers := '{"Content-Type": "application/json"}'::jsonb,
      timeout_milliseconds := 5000
    );
  exception when others then
    null;  -- brak pg_net / błąd sieci nie może blokować zapisu powiadomienia
  end;
  return null;
end $$;
revoke execute on function public.push_notification() from public, anon, authenticated;

drop trigger if exists notifications_push on public.notifications;
create trigger notifications_push after insert on public.notifications
  for each row execute function public.push_notification();
