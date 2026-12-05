-- =====================================================================
-- SYNX — migracja 2: bezpieczne przechowywanie plików
-- Prywatny kubełek "documents". Ścieżka pliku: {workspace_id}/{uuid}/{nazwa}
-- Dostęp mają tylko członkowie danej przestrzeni; pobieranie przez
-- krótkotrwałe podpisane linki (signed URLs), nigdy publiczne adresy.
-- =====================================================================

insert into storage.buckets (id, name, public, file_size_limit)
values ('documents', 'documents', false, 104857600)  -- 100 MB
on conflict (id) do nothing;

create policy documents_read on storage.objects for select to authenticated
  using (bucket_id = 'documents'
         and public.is_workspace_member(((storage.foldername(name))[1])::uuid));

create policy documents_upload on storage.objects for insert to authenticated
  with check (bucket_id = 'documents'
              and public.can_write(((storage.foldername(name))[1])::uuid));

create policy documents_remove on storage.objects for delete to authenticated
  using (bucket_id = 'documents'
         and (owner = auth.uid()
              or public.has_workspace_role(((storage.foldername(name))[1])::uuid,
                                           array['owner','admin']::public.workspace_role[])));
