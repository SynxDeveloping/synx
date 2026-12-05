-- SYNX: automatyczne powiadomienia o terminach (co 5 minut).
-- Uruchom w Supabase → SQL Editor, jeśli przy instalacji pojawił się komunikat o pg_cron.
create extension if not exists pg_cron with schema pg_catalog;
select cron.schedule('synx-due-notifications', '*/5 * * * *', 'select public.generate_due_notifications()');
-- Sprawdzenie: select * from cron.job;
