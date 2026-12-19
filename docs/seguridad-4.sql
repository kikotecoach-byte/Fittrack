-- ─────────────────────────────────────────────────────────────────────────
-- Kikote Gym — SEGURIDAD · PASO 4 (barrido de diciembre de 2026)
-- Ejecuta en Supabase → SQL Editor (proyecto Fittrack). Se puede repetir.
-- Requiere seguridad-1.sql, seguridad-2.sql y seguridad-3.sql ya ejecutados.
--
--   1. Fotos de progreso: cada atleta solo puede ver (y listar) LAS SUYAS.
--      Antes, cualquier atleta con cuenta podía sacar la lista de las fotos de
--      progreso de todos. Tú (coach) sigues viéndolas todas.
--   2. Foto de perfil: el atleta puede subir y cambiar SU foto
--      («avatars/<su id>.jpg»). Con el paso 3 el almacén no le dejaba.
--   3. Almacenes de fotos: solo imágenes (jpg, png, webp, gif, heic, avif;
--      nada de svg ni html) y como mucho 20 MB por archivo.
--   4. Comunidad: el nombre de quien publica o comenta lo pone el servidor
--      (nadie puede firmar con el nombre de otro) y se guarda solo nombre +
--      inicial («Ana L.»), como en el resto de la comunidad: el nombre completo
--      forma parte del acceso del atleta y no debe estar a la vista de todos.
--      Textos con tope y fotos solo de vuestro almacén.
--   5. Fotos de progreso: la dirección guardada tiene que ser de vuestro almacén.
--
-- Al final sale una tabla de comprobación: lo importante debería salir «✅».
-- ─────────────────────────────────────────────────────────────────────────

-- 1 y 2) Almacén de fotos (avatars y forum)
--   ver/listar: la comunidad y las fotos de perfil, todos los miembros;
--               «fotos/<id>/…» (progreso), solo su atleta y el coach.
--   subir/cambiar: el coach, todo; cada atleta, su foto de perfil
--               («<su id>.jpg»), sus fotos de progreso («fotos/<su id>/…»)
--               y sus fotos de la comunidad («<su id>_…»).
drop policy if exists kikote_ver    on storage.objects;
drop policy if exists kikote_subir  on storage.objects;
drop policy if exists kikote_editar on storage.objects;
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

-- 3) Solo imágenes y como mucho 20 MB (la app ya las reduce a ~300 KB antes de subirlas)
update storage.buckets
   set file_size_limit = 20971520,
       allowed_mime_types = array['image/jpeg','image/jpg','image/png','image/webp','image/gif','image/heic','image/heif','image/avif']
 where id in ('avatars','forum');

-- 4) Comunidad: el nombre lo pone el servidor a partir de la ficha del atleta (nombre + inicial)
create or replace function public.nombre_corto(t text) returns text language sql immutable set search_path = public as $$
  select split_part(trim(t), ' ', 1) || coalesce(nullif(' ' || left(split_part(trim(t), ' ', 2), 1) || '.', ' .'), '')
$$;
create or replace function public.forum_post_author() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if not coalesce(public.is_admin(), false) then
    select public.nombre_corto(c.name) into new.client_name from public.clients c where c.id = new.client_id;
  end if;
  return new;
end $$;
drop trigger if exists forum_post_author on public.forum_posts;
create trigger forum_post_author before insert on public.forum_posts
  for each row execute function public.forum_post_author();

do $$ begin
  if to_regclass('public.forum_comments') is not null then
    create or replace function public.forum_comment_author() returns trigger
    language plpgsql security definer set search_path = public as $f$
    begin
      if not coalesce(public.is_admin(), false) then
        select public.nombre_corto(c.name) into new.author_name from public.clients c where c.id = new.client_id;
      end if;
      return new;
    end $f$;
    drop trigger if exists forum_comment_author on public.forum_comments;
    create trigger forum_comment_author before insert on public.forum_comments
      for each row execute function public.forum_comment_author();
    update public.forum_comments k set author_name = public.nombre_corto(c.name)
      from public.clients c where c.id = k.client_id and k.author_name is distinct from public.nombre_corto(c.name);
  end if;
end $$;
-- Lo ya publicado por atletas pasa también a nombre + inicial (la app muestra el nombre de la ficha).
update public.forum_posts p set client_name = public.nombre_corto(c.name)
  from public.clients c where c.id = p.client_id and p.client_name is distinct from public.nombre_corto(c.name);

-- 4b y 5) Topes: publicación de 5000 letras como mucho; fotos solo de vuestro almacén.
--   («not valid»: lo ya publicado no se toca; se aplica a lo nuevo)
do $$ begin
  if not exists (select 1 from pg_constraint where conname = 'forum_posts_texto_max') then
    alter table public.forum_posts add constraint forum_posts_texto_max
      check (char_length(content) <= 5000) not valid;
  end if;
  if not exists (select 1 from pg_constraint where conname = 'forum_posts_foto_propia') then
    alter table public.forum_posts add constraint forum_posts_foto_propia
      check (image_url is null or image_url = ''
             or image_url like 'https://enknfffiyexuvodqlfmh.supabase.co/storage/v1/object/public/forum/%') not valid;
  end if;
  if to_regclass('public.client_photos') is not null
     and not exists (select 1 from pg_constraint where conname = 'client_photos_foto_propia') then
    alter table public.client_photos add constraint client_photos_foto_propia
      check (url like 'https://enknfffiyexuvodqlfmh.supabase.co/storage/v1/object/public/avatars/%') not valid;
  end if;
end $$;

-- ─────────────────────────────────────────────────────────────────────────
-- COMPROBACIÓN (solo lee). Si algo sale «⚠️», mándame una captura de esta tabla.
-- ─────────────────────────────────────────────────────────────────────────
with
sin_rls as (
  select count(*) n, string_agg(c.relname, ', ' order by c.relname) v
    from pg_class c join pg_namespace s on s.oid = c.relnamespace
   where s.nspname = 'public' and c.relkind in ('r','p') and not c.relrowsecurity),
abiertas as (
  select count(*) n, string_agg(schemaname || '.' || tablename || ' · ' || policyname, ', ') v
    from pg_policies
   where schemaname in ('public','storage')
     and (qual = 'true' or with_check = 'true' or roles && array['anon','public']::name[])),
sin_path as (
  select count(*) n, string_agg(p.proname, ', ' order by p.proname) v
    from pg_proc p join pg_namespace s on s.oid = p.pronamespace
   where s.nspname = 'public' and p.prosecdef
     and not exists (select 1 from unnest(coalesce(p.proconfig, '{}'::text[])) x where x like 'search_path=%')),
sin_sesion as (
  select count(*) n, string_agg(distinct p.proname, ', ') v
    from pg_proc p join pg_namespace s on s.oid = p.pronamespace
   where s.nspname = 'public' and p.prosecdef and p.prorettype <> 'trigger'::regtype
     and has_function_privilege('anon', p.oid, 'execute')),
fotos as (
  select count(*) filter (where policyname = 'kikote_ver'   and qual like '%fotos/%') ver,
         count(*) filter (where policyname = 'kikote_subir' and with_check like '%''.\%''%') perfil
    from pg_policies where schemaname = 'storage' and tablename = 'objects'),
almacenes as (
  select count(*) filter (where id in ('avatars','forum') and allowed_mime_types is not null and file_size_limit is not null) n,
         string_agg(id || case when public then ' (pública)' else '' end, ', ' order by id) v
    from storage.buckets),
nombres as (
  select count(*) n from pg_trigger where not tgisinternal and tgname in ('forum_post_author','forum_comment_author')),
codigos as (
  select count(*) filter (where length(regexp_replace(coalesce(code,''), '[^a-zA-Z0-9]', '', 'g')) < 6) cortos, count(*) total
    from public.clients where coalesce(code,'') <> ''),
coach as (select count(*) n from public.admins)
select 1 as "#", 'Tablas sin protección (RLS)' as "comprobación",
       case when n = 0 then 'ninguna' else n || ': ' || v end as resultado,
       case when n = 0 then '✅' else '⚠️' end as estado from sin_rls
union all select 2, 'Permisos abiertos a cualquiera (sin sesión)',
       case when n = 0 then 'ninguno' else n || ': ' || v end, case when n = 0 then '✅' else '⚠️' end from abiertas
union all select 3, 'Funciones especiales sin «search_path»',
       case when n = 0 then 'ninguna' else n || ': ' || v end, case when n = 0 then '✅' else '⚠️' end from sin_path
union all select 4, 'Fotos de progreso: cada atleta ve solo las suyas',
       case when ver = 1 then 'sí' else 'no' end, case when ver = 1 then '✅' else '⚠️' end from fotos
union all select 5, 'Foto de perfil: el atleta puede subir la suya',
       case when perfil = 1 then 'sí' else 'no' end, case when perfil = 1 then '✅' else '⚠️' end from fotos
union all select 6, 'Almacenes de fotos: solo imágenes y 20 MB',
       case when n = 2 then 'sí' else 'no' end, case when n = 2 then '✅' else '⚠️' end from almacenes
union all select 7, 'Comunidad: el nombre lo pone el servidor',
       n || ' de 2', case when n = 2 then '✅' else '⚠️' end from nombres
union all select 8, 'Códigos de acceso con menos de 6 letras',
       cortos || ' de ' || total, case when cortos = 0 then '✅' else '⚠️ cámbialos (botón 🎲 en la ficha)' end from codigos
union all select 9, 'Cuentas de coach (admins)',
       n::text, case when n = 1 then '✅' else '⚠️ revisa que todas sean tuyas' end from coach
union all select 10, 'Almacenes de archivos', v, 'ℹ️' from almacenes
union all select 11, 'Funciones que se pueden llamar sin sesión (todas comprueban quién llama)',
       coalesce(v, 'ninguna'), 'ℹ️' from sin_sesion
order by 1;
