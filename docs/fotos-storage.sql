-- 🔒 Seguro de repetir: no abre nada a quien no tenga sesión.
--    Requiere docs/seguridad-1.sql (como el resto de la app).
-- ─────────────────────────────────────────────────────────────────────────
-- Kikote Gym — Almacenes de fotos y tabla de fotos de progreso
-- Ejecuta en Supabase → SQL Editor (proyecto Fittrack). Se puede repetir.
--   · Crea (o corrige) los almacenes «avatars» (perfil y progreso) y «forum»
--     (comunidad): públicos para poder mostrar las fotos, solo imágenes y como
--     mucho 20 MB por archivo (la app las reduce antes a ~300 KB).
--   · Permisos (los mismos que docs/seguridad-4.sql):
--       ver/listar: la comunidad y las fotos de perfil, los miembros;
--                   las fotos de progreso, solo su atleta y el coach.
--       subir/cambiar: el coach, todo; cada atleta, solo lo suyo.
--       borrar: el coach.
--   · Crea la tabla de fotos de progreso si no existe (cerrada: coach y su atleta).
-- ─────────────────────────────────────────────────────────────────────────

insert into storage.buckets (id, name, public) values ('avatars', 'avatars', true), ('forum', 'forum', true)
on conflict (id) do update set public = true;
update storage.buckets
   set file_size_limit = 20971520,
       allowed_mime_types = array['image/jpeg','image/jpg','image/png','image/webp','image/gif','image/heic','image/heif','image/avif']
 where id in ('avatars', 'forum');

-- Quita los permisos antiguos «abiertos a todos» (versiones anteriores de este archivo)
drop policy if exists kikote_fotos_ver    on storage.objects;
drop policy if exists kikote_fotos_subir  on storage.objects;
drop policy if exists kikote_fotos_editar on storage.objects;
drop policy if exists kikote_fotos_borrar on storage.objects;

drop policy if exists kikote_ver    on storage.objects;
drop policy if exists kikote_subir  on storage.objects;
drop policy if exists kikote_editar on storage.objects;
drop policy if exists kikote_borrar on storage.objects;
create policy kikote_ver on storage.objects for select to authenticated using (
  bucket_id in ('avatars','forum') and public.is_member() and (
    bucket_id = 'forum'
    or name not like 'fotos/%'
    or public.is_admin()
    or name like 'fotos/' || public.my_client_id()::text || '/%'));
create policy kikote_subir on storage.objects for insert to authenticated with check (
  bucket_id in ('avatars','forum') and (
    public.is_admin()
    or (bucket_id = 'avatars' and name like public.my_client_id()::text || '.%')
    or (bucket_id = 'avatars' and name like 'fotos/' || public.my_client_id()::text || '/%')
    or (bucket_id = 'forum'   and name like public.my_client_id()::text || '\_%')));
create policy kikote_editar on storage.objects for update to authenticated using (
  bucket_id in ('avatars','forum') and (
    public.is_admin()
    or (bucket_id = 'avatars' and name like public.my_client_id()::text || '.%')
    or (bucket_id = 'avatars' and name like 'fotos/' || public.my_client_id()::text || '/%')
    or (bucket_id = 'forum'   and name like public.my_client_id()::text || '\_%')))
  with check (
  bucket_id in ('avatars','forum') and (
    public.is_admin()
    or (bucket_id = 'avatars' and name like public.my_client_id()::text || '.%')
    or (bucket_id = 'avatars' and name like 'fotos/' || public.my_client_id()::text || '/%')
    or (bucket_id = 'forum'   and name like public.my_client_id()::text || '\_%')));
create policy kikote_borrar on storage.objects for delete to authenticated using (bucket_id in ('avatars','forum') and public.is_admin());

create table if not exists public.client_photos (
  id         uuid primary key default gen_random_uuid(),
  client_id  uuid references public.clients(id) on delete cascade,
  url        text not null,
  note       text,
  taken_on   date,
  created_at timestamptz not null default now()
);
alter table public.client_photos add column if not exists pose text; -- frente · perfil · espalda · otra
alter table public.client_photos enable row level security;
drop policy if exists client_photos_all on public.client_photos;
drop policy if exists coach_todo    on public.client_photos;
drop policy if exists atleta_lee    on public.client_photos;
drop policy if exists atleta_insert on public.client_photos;
drop policy if exists atleta_update on public.client_photos;
drop policy if exists atleta_delete on public.client_photos;
create policy coach_todo    on public.client_photos for all    to authenticated using (public.is_admin()) with check (public.is_admin());
create policy atleta_lee    on public.client_photos for select to authenticated using (client_id = public.my_client_id());
create policy atleta_insert on public.client_photos for insert to authenticated with check (client_id = public.my_client_id());
create policy atleta_update on public.client_photos for update to authenticated using (client_id = public.my_client_id()) with check (client_id = public.my_client_id());
create policy atleta_delete on public.client_photos for delete to authenticated using (client_id = public.my_client_id());
