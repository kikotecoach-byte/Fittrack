-- ─────────────────────────────────────────────────────────────────────────
-- Kikote Gym — Los atletas pueden CAMBIAR o ANULAR su clase desde la app
-- Ejecuta una vez en Supabase → SQL Editor (proyecto Fittrack). Se puede repetir.
-- Requiere docs/seguridad-1.sql (my_client_id).
--
--   · Solo su propia reserva, que no esté hecha, y con al menos 6 horas de
--     antelación (o las que pongas en la configuración: moveHours).
--   · La nueva clase: no puede haber pasado, ni estar cerrada o bloqueada, ni
--     completa (aforo), ni ser una que ya tenga.
--   · Si tienes activada la aprobación de reservas, la nueva queda pendiente
--     de que la confirmes, y te llega el aviso de reserva al móvil.
--   · El entreno que tenía preparado ese día se mueve con la clase (si el
--     día nuevo no tiene ya otro).
--   · Si algo falla, no se cambia nada (la reserva antigua sigue igual).
-- ─────────────────────────────────────────────────────────────────────────

create or replace function public.move_my_booking(p_id uuid, p_date text, p_time text)
returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  me     uuid := public.my_client_id();
  s      record;
  cfg    jsonb;
  horas  int;
  nuevo  uuid;
  t      text := left(coalesce(p_time, ''), 5);
  aprob  boolean;
begin
  if me is null then raise exception 'Solo para atletas'; end if;
  if p_date !~ '^\d{4}-\d{2}-\d{2}$' or t !~ '^\d{2}:\d{2}$' then raise exception 'Día u hora no válidos'; end if;

  select * into s from public.sessions where id = p_id and client_id = me for update;
  if not found then raise exception 'Esa reserva no es tuya'; end if;
  if coalesce(s.status, '') = 'completed' then raise exception 'Esa clase ya está hecha'; end if;

  select config into cfg from public.app_settings where id = 1;
  cfg   := coalesce(cfg, '{}'::jsonb);
  horas := coalesce((cfg ->> 'moveHours')::int, 6);
  aprob := coalesce((cfg ->> 'approveBookings')::boolean, true);

  -- Antelación mínima (hora de Madrid)
  if ((s.date::text || ' ' || left(s.time::text, 5))::timestamp at time zone 'Europe/Madrid') - now()
     < make_interval(hours => horas) then
    raise exception 'Solo se puede cambiar con % h de antelación. Escribe a tu trainer.', horas;
  end if;

  -- La nueva clase
  if ((p_date || ' ' || t)::timestamp at time zone 'Europe/Madrid') <= now() then
    raise exception 'Esa hora ya ha pasado';
  end if;
  if p_date = s.date::text and t = left(s.time::text, 5) then
    return jsonb_build_object('id', s.id);                       -- la misma: nada que hacer
  end if;
  if exists (select 1 from public.sessions
              where client_id = me and date::text = p_date and left(time::text, 5) = t) then
    raise exception 'Ya tienes esa clase';
  end if;
  if exists (select 1 from public.blocked_slots
              where date::text = p_date and (left(time::text, 5) = t or time::text = 'ALL')) then
    raise exception 'Esa hora está cerrada';
  end if;

  -- Cambio: se quita la antigua y se reserva la nueva (el aforo y la aprobación
  -- los vuelve a comprobar el servidor al reservar, docs/seguridad-3.sql).
  delete from public.sessions where id = s.id;
  insert into public.sessions (client_id, date, time, type, status, requested)
  values (me, p_date::date, t, coalesce(s.type, 'Sesión'),
          case when aprob then 'pending' else 'confirmed' end, aprob)
  returning id into nuevo;

  -- Si estaba en lista de espera para esa clase, ya no hace falta.
  if to_regclass('public.waitlist') is not null then
    execute 'delete from public.waitlist where client_id = $1 and date::text = $2 and left(time::text, 5) = $3'
      using me, p_date, t;
  end if;

  -- El entreno preparado se va con la clase (si el día nuevo no tiene otro).
  if p_date <> s.date::text then
    update public.assigned_sessions a set date = p_date::date
     where a.client_id = me and a.date::text = s.date::text
       and coalesce(a.status, '') not in ('done', 'completed')
       and not exists (select 1 from public.assigned_sessions b
                        where b.client_id = me and b.date::text = p_date);
  end if;

  return jsonb_build_object('id', nuevo);
end $$;

revoke all on function public.move_my_booking(uuid, text, text) from public, anon;
grant execute on function public.move_my_booking(uuid, text, text) to authenticated;

-- Anulaciones (para avisarte al móvil). Privada: solo la usa el servidor.
create table if not exists public.booking_cancels (
  id uuid primary key default gen_random_uuid(),
  client_id uuid,
  date text,
  time text,
  at timestamptz default now()
);
alter table public.booking_cancels enable row level security;

-- Anular su clase: misma antelación mínima. La plaza y la sesión del bono quedan libres,
-- y te llega un aviso al móvil («❌ Ana ha anulado su clase»).
create or replace function public.cancel_my_booking(p_id uuid)
returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare
  me    uuid := public.my_client_id();
  s     record;
  cfg   jsonb;
  horas int;
  aviso uuid;
begin
  if me is null then raise exception 'Solo para atletas'; end if;
  select * into s from public.sessions where id = p_id and client_id = me for update;
  if not found then raise exception 'Esa reserva no es tuya'; end if;
  if coalesce(s.status, '') = 'completed' then raise exception 'Esa clase ya está hecha'; end if;
  select config into cfg from public.app_settings where id = 1;
  horas := coalesce((coalesce(cfg, '{}'::jsonb) ->> 'moveHours')::int, 6);
  if ((s.date::text || ' ' || left(s.time::text, 5))::timestamp at time zone 'Europe/Madrid') - now()
     < make_interval(hours => horas) then
    raise exception 'Solo se puede anular con % h de antelación. Escribe a tu trainer.', horas;
  end if;
  delete from public.sessions where id = s.id;
  -- Aviso al móvil del coach (si falla, la anulación sigue adelante).
  begin
    insert into public.booking_cancels (client_id, date, time)
    values (me, s.date::text, left(s.time::text, 5)) returning id into aviso;
    perform net.http_post(
      url     := 'https://enknfffiyexuvodqlfmh.supabase.co/functions/v1/avisar-coach',
      body    := jsonb_build_object('action','cancel','id',aviso),
      headers := jsonb_build_object(
        'Content-Type','application/json',
        -- clave pública (anon) de la app: la misma que ya va en index.html
        'Authorization','Bearer eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImVua25mZmZpeWV4dXZvZHFsZm1oIiwicm9sZSI6ImFub24iLCJpYXQiOjE3NzY3MTE4NTUsImV4cCI6MjA5MjI4Nzg1NX0.9VvbzXpPiKBJAnbwHIbIivixfnhENoL4LR_s2KtX7yY'));
  exception when others then null;
  end;
  return jsonb_build_object('ok', true);
end $$;

revoke all on function public.cancel_my_booking(uuid) from public, anon;
grant execute on function public.cancel_my_booking(uuid) to authenticated;

-- Comprobación: deben salir dos filas (move_my_booking y cancel_my_booking).
select proname from pg_proc where proname in ('move_my_booking', 'cancel_my_booking');

-- Vuelta atrás (si quisieras quitarlo):
-- drop function if exists public.move_my_booking(uuid, text, text);
-- drop function if exists public.cancel_my_booking(uuid);
