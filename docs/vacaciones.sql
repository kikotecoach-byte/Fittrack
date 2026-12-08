-- ─────────────────────────────────────────────────────────────────────────
-- Kikote Gym — Plan de vacaciones: hábitos diarios que marca el atleta
-- Ejecuta una vez en Supabase → SQL Editor (proyecto Fittrack). Se puede repetir.
--   · El plan (fechas, hábitos, recursos y mensaje) lo pone el coach en la ficha
--     del cliente (clients.profile.vacation_plan), sin columnas nuevas.
--   · Los entrenos de vacaciones son sesiones normales (assigned_sessions con
--     day_type «vacaciones»): no necesitan nada nuevo.
--   · habit_logs guarda, por día, qué hábitos ha marcado. Cada atleta ve y cambia
--     lo suyo; el coach lo ve todo.
-- Necesita las funciones de docs/seguridad-1.sql (is_admin, my_client_id).
-- ─────────────────────────────────────────────────────────────────────────

create table if not exists public.habit_logs (
  id         uuid primary key default gen_random_uuid(),
  client_id  uuid not null references public.clients(id) on delete cascade,
  date       date not null,
  done       text[] not null default '{}',   -- claves de los hábitos marcados ese día
  updated_at timestamptz not null default now(),
  unique (client_id, date)
);

alter table public.habit_logs enable row level security;
drop policy if exists coach_todo    on public.habit_logs;
drop policy if exists atleta_lee    on public.habit_logs;
drop policy if exists atleta_crea   on public.habit_logs;
drop policy if exists atleta_cambia on public.habit_logs;
create policy coach_todo    on public.habit_logs for all    to authenticated using (public.is_admin()) with check (public.is_admin());
create policy atleta_lee    on public.habit_logs for select to authenticated using (client_id = public.my_client_id());
create policy atleta_crea   on public.habit_logs for insert to authenticated with check (client_id = public.my_client_id());
create policy atleta_cambia on public.habit_logs for update to authenticated using (client_id = public.my_client_id()) with check (client_id = public.my_client_id());

-- Comprobación: debe salir habit_logs.
select tablename from pg_tables where schemaname = 'public' and tablename = 'habit_logs';
