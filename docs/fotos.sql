-- 🔒 Seguro de repetir: la tabla queda cerrada (solo el coach y, si es suyo, el atleta).
--    Requiere docs/seguridad-1.sql (como el resto de la app).
-- ─────────────────────────────────────────────────────────────────────────
-- Kikote Gym — Fotos de progreso por cliente
-- Ejecuta una vez en Supabase → SQL Editor (proyecto Fittrack).
-- Guarda fotos de cada cliente (cambios físicos, comparativas de test) para
-- ver un antes y un después. Las imágenes se suben al bucket "avatars"
-- (ya público) bajo la ruta fotos/<client_id>/. Aquí sólo se guarda la URL.
-- ─────────────────────────────────────────────────────────────────────────

create table if not exists public.client_photos (
  id         uuid primary key default gen_random_uuid(),
  client_id  uuid references public.clients(id) on delete cascade,
  url        text not null,
  note       text,
  taken_on   date,
  created_at timestamptz not null default now()
);

-- Solo el coach y el propio atleta (sus fotos).
drop policy if exists client_photos_all on public.client_photos;
alter table public.client_photos enable row level security;
drop policy if exists coach_todo on public.client_photos;
drop policy if exists atleta_lee on public.client_photos;
drop policy if exists atleta_insert on public.client_photos;
drop policy if exists atleta_update on public.client_photos;
drop policy if exists atleta_delete on public.client_photos;
create policy coach_todo on public.client_photos for all to authenticated using (public.is_admin()) with check (public.is_admin());
create policy atleta_lee on public.client_photos for select to authenticated using (client_id = public.my_client_id());
create policy atleta_insert on public.client_photos for insert to authenticated with check (client_id = public.my_client_id());
create policy atleta_update on public.client_photos for update to authenticated using (client_id = public.my_client_id()) with check (client_id = public.my_client_id());
create policy atleta_delete on public.client_photos for delete to authenticated using (client_id = public.my_client_id());
