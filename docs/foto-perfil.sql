-- ─────────────────────────────────────────────────────────────────────────
-- Kikote Gym — Foto de perfil puesta por el propio atleta
-- Ejecuta una vez en Supabase → SQL Editor (proyecto Fittrack). Se puede repetir.
-- Requiere docs/seguridad-1.sql y docs/fotos-storage.sql (almacén «avatars»).
--
--   · Cada atleta pone, cambia o quita SOLO su propia foto de perfil, y solo
--     con una foto subida al almacén «avatars» con su propio nombre de archivo.
--   · La foto la ven todos los miembros: en la comunidad, en quién va a cada
--     clase (salvo quien tenga la agenda privada) y tú en tu panel.
--   · Tú (coach) sigues pudiendo poner o cambiar la foto de cualquiera.
-- ─────────────────────────────────────────────────────────────────────────

create or replace function public.set_my_avatar(p_url text) returns void
language plpgsql security definer set search_path = public as $$
declare me uuid := public.my_client_id();
begin
  if me is null then raise exception 'solo para atletas'; end if;
  if p_url is not null and p_url not like
     'https://enknfffiyexuvodqlfmh.supabase.co/storage/v1/object/public/avatars/' || me::text || '.%' then
    raise exception 'foto no válida';
  end if;
  update public.clients set avatar_url = p_url where id = me;
end $$;
revoke all on function public.set_my_avatar(text) from public, anon;
grant execute on function public.set_my_avatar(text) to authenticated;
