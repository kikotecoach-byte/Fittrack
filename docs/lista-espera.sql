-- 🔒 Seguro de repetir: la tabla queda cerrada (solo el coach y, si es suyo, el atleta).
--    Requiere docs/seguridad-1.sql (como el resto de la app).
-- ─────────────────────────────────────────────────────────────────────────
-- Kikote Gym — Lista de espera
--
-- Ejecuta esto UNA vez en Supabase → SQL Editor.
-- Guarda las personas apuntadas a una clase que estaba llena, para avisarlas
-- cuando se libere un hueco a esa misma hora.
-- ─────────────────────────────────────────────────────────────────────────

create table if not exists public.waitlist (
  id         bigint generated always as identity primary key,
  client_id  uuid references public.clients(id) on delete cascade,
  date       date not null,
  time       text not null,
  notified   boolean not null default false,   -- si ya se avisó del hueco
  created_at timestamptz not null default now()
);

create index if not exists waitlist_slot_idx on public.waitlist (date, time);

-- El coach, todo; cada atleta ve, se apunta y se borra de la lista solo él.
drop policy if exists waitlist_all on public.waitlist;
alter table public.waitlist enable row level security;
drop policy if exists coach_todo on public.waitlist;
drop policy if exists atleta_lee on public.waitlist;
drop policy if exists atleta_insert on public.waitlist;
drop policy if exists atleta_delete on public.waitlist;
create policy coach_todo on public.waitlist for all to authenticated using (public.is_admin()) with check (public.is_admin());
create policy atleta_lee on public.waitlist for select to authenticated using (client_id = public.my_client_id());
create policy atleta_insert on public.waitlist for insert to authenticated with check (client_id = public.my_client_id());
create policy atleta_delete on public.waitlist for delete to authenticated using (client_id = public.my_client_id());
