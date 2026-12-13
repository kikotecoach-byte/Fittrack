-- ─────────────────────────────────────────────────────────────────────────
-- Kikote Gym — Los open ocupan plaza en la hora
-- Ejecuta una vez en Supabase → SQL Editor (proyecto Fittrack). Se puede repetir.
-- Requiere docs/seguridad-3.sql y docs/hibrido.sql.
--
--   · Al reservar (o cambiar) una clase desde la app del atleta, el servidor
--     cuenta también a quien tiene open a esa hora: si clase + open llegan al
--     aforo de la hora, la clase está completa.
--   · Lo demás sigue igual que en seguridad-3.sql: aprobación del coach,
--     nada en el pasado, y tú (coach) sin límites.
-- ─────────────────────────────────────────────────────────────────────────

create or replace function public.guard_athlete_booking() returns trigger
language plpgsql security definer set search_path = public as $$
declare cfg jsonb; cap int; n int; o int := 0; hoy date := (now() at time zone 'Europe/Madrid')::date;
begin
  if coalesce(public.is_admin(), false) then return new; end if;     -- el coach, sin límites
  select config into cfg from public.app_settings where id = 1;
  cfg := coalesce(cfg, '{}'::jsonb);
  -- Aprobación del coach (por defecto activada, como en la app)
  if coalesce((cfg ->> 'approveBookings')::boolean, true) then
    new.requested := true; new.status := 'pending';
  else
    new.requested := false; if coalesce(new.status,'') not in ('confirmed','pending') then new.status := 'confirmed'; end if;
  end if;
  -- Nada en el pasado
  if new.date::date < hoy then raise exception 'No se puede reservar un día pasado'; end if;
  -- Aforo de esa hora: los de la clase…
  cap := coalesce((cfg -> 'capacity' ->> left(new.time::text, 5))::int, (cfg ->> 'defaultCapacity')::int, 3);
  select count(*) into n from public.sessions where date = new.date and left(time::text, 5) = left(new.time::text, 5);
  -- …y los que tienen open a esa hora (de otras personas)
  if to_regclass('public.open_sessions') is not null then
    execute 'select count(*) from public.open_sessions
              where date = $1 and left(coalesce(time::text, ''''), 5) = $2 and client_id is distinct from $3'
       into o using new.date::date, left(new.time::text, 5), new.client_id;
  end if;
  if n + o >= cap then raise exception 'La clase de las % está completa', left(new.time::text, 5); end if;
  return new;
end $$;

drop trigger if exists guard_athlete_booking on public.sessions;
create trigger guard_athlete_booking before insert on public.sessions
  for each row execute function public.guard_athlete_booking();

-- Comprobación: debe salir una fila con «sí».
select case when prosrc like '%open_sessions%' then 'sí' else 'no' end as cuenta_los_open
  from pg_proc where proname = 'guard_athlete_booking';
