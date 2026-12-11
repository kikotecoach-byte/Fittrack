-- ═══════════════════════════════════════════════════════════════════════════
-- BONO CONTADO DESDE EL HISTORIAL
-- ═══════════════════════════════════════════════════════════════════════════
-- Las sesiones que quedan (clients.sessions_left) dejan de ser un contador que se
-- suma y resta con cada clic: la base de datos las recalcula sola así:
--
--   sessions_left = total_sessions − carried − sesiones distintas (día + hora)
--                   del historial desde el inicio del bono
--
-- con el bono guardado en la ficha (clients.profile):
--   profile.bono = {"start":"AAAA-MM-DD",          -- día en que empezó (aunque pagara otro día)
--                   "from":"AAAA-MM-DD HH:MM",     -- primera sesión que cuenta (opcional; si falta, todo el día start)
--                   "carried":n}                   -- sesiones ya gastadas fuera del historial (p. ej. antes de la app)
--   profile.free = true                            -- entrena gratis: no se toca su saldo
--
-- Quien no tenga profile.bono.start sigue como antes (contador manual).
-- Además, el historial no admite dos registros del mismo cliente el mismo día a la
-- misma hora: un doble clic ya no puede duplicar una asistencia.
--
-- Se puede ejecutar varias veces sin problema.

-- 1) Recalcula el saldo de un cliente cada vez que se guarda su ficha.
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
  select count(*) into n from (
    select distinct h.date, h.time from public.history h
     where h.client_id = new.id and (h.date::text || ' ' || coalesce(h.time, '')) >= desde) x;
  new.sessions_left := coalesce(new.total_sessions, 0) - coalesce((b ->> 'carried')::int, 0) - n;
  return new;
end $$;

drop trigger if exists bono_calc on public.clients;
create trigger bono_calc before insert or update on public.clients
  for each row execute function public.bono_calc();

-- 2) Al añadir, cambiar o borrar una asistencia, se recalcula el saldo de ese cliente.
create or replace function public.bono_touch() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if tg_op in ('INSERT', 'UPDATE') then
    update public.clients set sessions_left = sessions_left where id = new.client_id;
  end if;
  if tg_op = 'DELETE' or (tg_op = 'UPDATE' and old.client_id is distinct from new.client_id) then
    update public.clients set sessions_left = sessions_left where id = old.client_id;
  end if;
  return null;
end $$;

drop trigger if exists bono_touch on public.history;
create trigger bono_touch after insert or update or delete on public.history
  for each row execute function public.bono_touch();

-- 3) Sin asistencias repetidas (mismo cliente, día y hora).
--    Si falla, es que aún hay repetidos: bórralos antes (ver el aviso en la ficha del cliente).
create unique index if not exists history_cliente_dia_hora on public.history (client_id, date, time);
