-- ─────────────────────────────────────────────────────────────────────────
-- Kikote Gym — FOTOS DE PROGRESO PRIVADAS
-- Ejecuta en Supabase → SQL Editor (proyecto Fittrack). Se puede repetir.
-- Requiere seguridad-1.sql … seguridad-4.sql ya ejecutados.
--
--   Hasta ahora las fotos de progreso estaban en el almacén «avatars», que es
--   público: quien tuviera el enlace de una foto podía abrirla sin entrar en la app.
--
--   1. Almacén nuevo «progreso», PRIVADO: solo imágenes y 20 MB como mucho.
--   2. Cada atleta solo puede ver y subir las suyas (carpeta «<su id>/…»);
--      tú (coach), todas. La app pide para cada foto un enlace que caduca.
--   3. client_photos acepta la referencia nueva «progreso:<id del cliente>/…»
--      (solo de la carpeta de ese mismo cliente) y, mientras se mueven, las antiguas.
--   4. Las fotos antiguas las mueve la app del coach ella sola: abre la app como
--      coach y espera unos segundos (sale «🔒 N fotos de progreso pasadas…»).
--
-- Al final sale una tabla de comprobación: debería salir todo «✅».
-- ─────────────────────────────────────────────────────────────────────────

-- 1) Almacén privado «progreso»
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('progreso', 'progreso', false, 20971520,
        array['image/jpeg','image/jpg','image/png','image/webp','image/gif','image/heic','image/heif','image/avif'])
on conflict (id) do update
   set public             = false,
       file_size_limit    = excluded.file_size_limit,
       allowed_mime_types = excluded.allowed_mime_types;

-- 2) Quién puede ver, subir, mover y borrar
--    ver / subir / cambiar: el coach, todo; cada atleta, su carpeta («<su id>/…»).
--    borrar: solo el coach (es quien tiene el botón de eliminar foto).
drop policy if exists progreso_ver    on storage.objects;
drop policy if exists progreso_subir  on storage.objects;
drop policy if exists progreso_editar on storage.objects;
drop policy if exists progreso_borrar on storage.objects;
create policy progreso_ver on storage.objects for select to authenticated using (
  bucket_id = 'progreso' and (
    public.is_admin()
    or (storage.foldername(name))[1] = public.my_client_id()::text));
create policy progreso_subir on storage.objects for insert to authenticated with check (
  bucket_id = 'progreso' and (
    public.is_admin()
    or (storage.foldername(name))[1] = public.my_client_id()::text));
create policy progreso_editar on storage.objects for update to authenticated
  using (
    bucket_id = 'progreso' and (
      public.is_admin()
      or (storage.foldername(name))[1] = public.my_client_id()::text))
  with check (
    bucket_id = 'progreso' and (
      public.is_admin()
      or (storage.foldername(name))[1] = public.my_client_id()::text));
create policy progreso_borrar on storage.objects for delete to authenticated using (
  bucket_id = 'progreso' and public.is_admin());

-- 3) client_photos: la referencia nueva («progreso:<id del cliente>/…») o, para las
--    antiguas mientras la app las mueve, el almacén público de siempre.
--    («not valid»: lo ya guardado no se revisa; se aplica a lo nuevo y a lo que se cambie)
do $$ begin
  if to_regclass('public.client_photos') is not null then
    alter table public.client_photos drop constraint if exists client_photos_foto_propia;
    alter table public.client_photos add constraint client_photos_foto_propia
      check (url like 'progreso:' || client_id::text || '/%'
          or url like 'https://enknfffiyexuvodqlfmh.supabase.co/storage/v1/object/public/avatars/%') not valid;
  end if;
end $$;

-- ─────────────────────────────────────────────────────────────────────────
-- COMPROBACIÓN (solo lee). La fila 4 baja a 0 cuando abres la app como coach:
-- espera unos segundos y vuelve a ejecutar solo esta parte.
-- ─────────────────────────────────────────────────────────────────────────
with
almacen as (select count(*) n from storage.buckets where id = 'progreso' and not public),
permisos as (select count(*) n from pg_policies
              where schemaname = 'storage' and tablename = 'objects' and policyname like 'progreso\_%'),
regla as (select count(*) n from pg_constraint
           where conname = 'client_photos_foto_propia' and pg_get_constraintdef(oid) like '%progreso:%'),
publicas as (select count(*) n from public.client_photos where url like '%/object/public/avatars/fotos/%'),
privadas as (select count(*) n from public.client_photos where url like 'progreso:%')
select '1 · Almacén «progreso» privado' as "comprobación",
       case when (select n from almacen) = 1 then '✅ sí' else '⚠️ no' end as "resultado"
union all
select '2 · Permisos del almacén (4)',
       (select n from permisos)::text || case when (select n from permisos) = 4 then ' ✅' else ' ⚠️' end
union all
select '3 · Las fotos aceptan «progreso:»',
       case when (select n from regla) = 1 then '✅ sí' else '⚠️ no' end
union all
select '4 · Fotos que siguen en el almacén público',
       (select n from publicas)::text || case when (select n from publicas) = 0 then ' ✅'
         else ' ⏳ abre la app como coach, espera unos segundos y repite esta comprobación' end
union all
select '5 · Fotos ya privadas',
       (select n from privadas)::text;
