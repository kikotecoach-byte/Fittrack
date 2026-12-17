-- 🔒 Seguro de repetir: la tabla queda cerrada (solo el coach y, si es suyo, el atleta).
--    Requiere docs/seguridad-1.sql (como el resto de la app).
-- ─────────────────────────────────────────────────────────────────────────
-- Kikote Gym — Configuración de horario y capacidad (atletas por hora)
--
-- Ejecuta esto UNA vez en Supabase → SQL Editor.
-- Crea la tabla donde se guarda tu horario de trabajo y los atletas por hora.
-- Mientras no la crees, la app usa los valores por defecto (mañana 10-13,
-- tarde 17-20, 1 atleta/hora) pero no podrás guardar cambios.
-- ─────────────────────────────────────────────────────────────────────────

create table if not exists public.app_settings (
  id         int primary key default 1,
  config     jsonb not null default '{}'::jsonb,
  updated_at timestamptz not null default now()
);

-- Fila inicial con tu horario (mañana 10-13, tarde 17-20, 1 atleta/hora).
insert into public.app_settings (id, config)
values (1, jsonb_build_object(
  'morningFrom','10:00','morningTo','13:00',
  'afternoonFrom','17:00','afternoonTo','20:00',
  'defaultCapacity',1,'capacity','{}'::jsonb
))
on conflict (id) do nothing;

-- La cambia solo el coach; la leen los miembros (atletas con cuenta).
drop policy if exists app_settings_all on public.app_settings;
alter table public.app_settings enable row level security;
drop policy if exists coach_todo on public.app_settings;
drop policy if exists miembro_lee on public.app_settings;
create policy coach_todo on public.app_settings for all to authenticated using (public.is_admin()) with check (public.is_admin());
create policy miembro_lee on public.app_settings for select to authenticated using (public.is_member());
