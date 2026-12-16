-- ─────────────────────────────────────────────────────────────────────────
-- Kikote Gym — Sesión doble (un atleta viene con invitado)
-- Ejecuta una vez en Supabase → SQL Editor (proyecto Fittrack). Se puede repetir.
-- Requiere docs/bono-historial.sql, docs/open-plazas.sql, docs/mover-reservas.sql
-- y docs/privacidad-agenda.sql.
--
--   · Cada reserva y cada asistencia guarda cuántos invitados trae (guests, 0–5).
--   · Al marcar «Vino», el bono descuenta 1 + invitados (sesión doble = 2).
--   · El invitado ocupa plaza: al reservar desde la app del atleta, el servidor
--     también lo cuenta en el aforo de la hora, y los demás lo ven en la clase
--     como «Invitado» (sin decir de quién es).
--   · Solo el coach marca una sesión como doble (un atleta no puede ponerse invitados).
--   · El atleta puede anular su clase doble, pero no cambiarla de hora él solo.
-- ─────────────────────────────────────────────────────────────────────────

alter table public.sessions add column if not exists guests int not null default 0 check (guests between 0 and 5);
alter table public.history  add column if not exists guests int not null default 0 check (guests between 0 and 5);

-- 1) Bono: cada asistencia (día + hora) cuenta 1 + sus invitados.
create or replace function public.bono_calc() returns trigger
language plpgsql security definer set search_path = public as $$
declare b jsonb; desde text; n int;
begin
  b := new.profile -> 'bono';
  if b is null or jsonb_typeof(b) <> 'object' or coalesce(b ->> 'start', '') = ''
     or coalesce((new.profile ->> 'free')::boolean, false) then
    return new;
  end if;
  desde := coalesce(nullif(b ->> 'from', ''), b ->> 'start');
  select coalesce(sum(u), 0) into n from (
    select max(1 + greatest(h.guests, 0)) as u from public.history h
     where h.client_id = new.id and (h.date::text || ' ' || coalesce(h.time, '')) >= desde
     group by h.date, h.time) x;
  new.sessions_left := coalesce(new.total_sessions, 0) - coalesce((b ->> 'carried')::int, 0) - n;
  return new;
end $$;

-- 2) Reservas desde la app del atleta: sin invitados, y el aforo cuenta a los invitados.
--    (Lo demás, igual que en open-plazas.sql.)
create or replace function public.guard_athlete_booking() returns trigger
language plpgsql security definer set search_path = public as $$
declare cfg jsonb; cap int; n int; o int := 0; hoy date := (now() at time zone 'Europe/Madrid')::date;
begin
  if coalesce(public.is_admin(), false) then return new; end if;     -- el coach, sin límites
  new.guests := 0;                                                   -- la sesión doble la marca el coach
  select config into cfg from public.app_settings where id = 1;
  cfg := coalesce(cfg, '{}'::jsonb);
  if coalesce((cfg ->> 'approveBookings')::boolean, true) then
    new.requested := true; new.status := 'pending';
  else
    new.requested := false; if coalesce(new.status,'') not in ('confirmed','pending') then new.status := 'confirmed'; end if;
  end if;
  if new.date::date < hoy then raise exception 'No se puede reservar un día pasado'; end if;
  cap := coalesce((cfg -> 'capacity' ->> left(new.time::text, 5))::int, (cfg ->> 'defaultCapacity')::int, 3);
  select coalesce(sum(1 + greatest(guests, 0)), 0) into n from public.sessions
   where date = new.date and left(time::text, 5) = left(new.time::text, 5);
  if to_regclass('public.open_sessions') is not null then
    execute 'select count(*) from public.open_sessions
              where date = $1 and left(coalesce(time::text, ''''), 5) = $2 and client_id is distinct from $3'
       into o using new.date::date, left(new.time::text, 5), new.client_id;
  end if;
  if n + o >= cap then raise exception 'La clase de las % está completa', left(new.time::text, 5); end if;
  return new;
end $$;

-- 3) Cambiar de hora desde la app del atleta: una clase doble no se mueve sola
--    (al moverla se perdería el invitado). Lo demás, igual que en mover-reservas.sql.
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
  if coalesce(s.guests, 0) > 0 then                                  -- sesión doble: solo el coach
    raise exception 'Para cambiar de hora una clase doble, escribe a tu trainer.';
  end if;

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

-- 4) Quién va a cada clase (lo que ven los atletas en «Reservar»): cada invitado sale
--    como «Invitado» y ocupa su plaza, así la clase se ve completa. A quien lo trae no se
--    le repite (ya lo ve como «+1»). Lo demás, igual que en privacidad-agenda.sql.
alter table public.clients add column if not exists agenda_private boolean not null default false;
create or replace function public.slot_roster(p_from text, p_to text)
returns table(date text, "time" text, client_id uuid, first_name text, color text, avatar_url text)
language sql stable security definer set search_path = public as $$
  select s.date::text, s.time::text,
         case when x.oculto then md5('kk-agenda-' || s.id::text)::uuid else s.client_id end,
         case when x.oculto then 'Atleta' else split_part(c.name, ' ', 1) end,
         case when x.oculto then null else c.color end,
         case when x.oculto then null else c.avatar_url end
    from public.sessions s
    join public.clients c on c.id = s.client_id
    cross join lateral (select (c.agenda_private and c.id is distinct from public.my_client_id())
                               and not coalesce(public.is_admin(), false) as oculto) x
   where public.is_member() and s.date::text between p_from and p_to
  union all
  select s.date::text, s.time::text, md5('kk-invitado-' || s.id::text || '-' || g::text)::uuid, 'Invitado', null, null
    from public.sessions s
    cross join generate_series(1, least(greatest(s.guests, 0), 5)) g
   where public.is_member() and s.date::text between p_from and p_to
     and s.guests > 0 and s.client_id is distinct from public.my_client_id()
$$;

-- Comprobación: debe salir una fila con «sí».
select 'sí' as sesion_doble_lista
 where (select count(*) from information_schema.columns
         where table_schema = 'public' and column_name = 'guests' and table_name in ('sessions','history')) = 2
   and exists (select 1 from pg_proc where proname = 'slot_roster' and prosrc like '%kk-invitado%');
