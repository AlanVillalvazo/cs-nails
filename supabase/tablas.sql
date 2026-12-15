-- CS Nails · tablas, permisos y funciones
-- Pegar completo en Supabase → SQL Editor → Run

-- 1. Quién es administradora (Cristina)
create table if not exists public.admins (user_id uuid primary key references auth.users on delete cascade);
alter table public.admins enable row level security;
drop policy if exists "admin se ve" on public.admins;
create policy "admin se ve" on public.admins for select using (user_id = auth.uid());

create or replace function public.is_admin() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.admins where user_id = auth.uid())
$$;

-- 2. Horarios de cada semana (todos leen, solo Cristina escribe)
create table if not exists public.weeks (id text primary key, data jsonb not null, updated_at timestamptz default now());
alter table public.weeks enable row level security;
drop policy if exists "todos leen semanas" on public.weeks;
drop policy if exists "admin escribe semanas" on public.weeks;
create policy "todos leen semanas" on public.weeks for select using (true);
create policy "admin escribe semanas" on public.weeks for all using (public.is_admin()) with check (public.is_admin());

-- 3. Catálogo de fotos
create table if not exists public.catalog (id text primary key, title text not null, cat text not null, path text not null, at bigint not null);
alter table public.catalog enable row level security;
drop policy if exists "todos leen catalogo" on public.catalog;
drop policy if exists "admin escribe catalogo" on public.catalog;
create policy "todos leen catalogo" on public.catalog for select using (true);
create policy "admin escribe catalogo" on public.catalog for all using (public.is_admin()) with check (public.is_admin());

-- 4. Ajustes (fotos ocultas, servicio de cada foto inicial)
create table if not exists public.meta (id text primary key, data jsonb not null);
alter table public.meta enable row level security;
drop policy if exists "todos leen ajustes" on public.meta;
drop policy if exists "admin escribe ajustes" on public.meta;
create policy "todos leen ajustes" on public.meta for select using (true);
create policy "admin escribe ajustes" on public.meta for all using (public.is_admin()) with check (public.is_admin());

-- 5. Solicitudes de cita (solo Cristina las ve)
create table if not exists public.requests (
  id uuid primary key default gen_random_uuid(),
  wk text not null, d int not null, t text not null,
  name text not null, phone text not null, service text not null, place text not null,
  address text, notes text,
  status text not null default 'pendiente',
  created_at timestamptz default now()
);
alter table public.requests enable row level security;
drop policy if exists "admin ve citas" on public.requests;
drop policy if exists "admin cambia citas" on public.requests;
drop policy if exists "admin borra citas" on public.requests;
create policy "admin ve citas" on public.requests for select using (public.is_admin());
create policy "admin cambia citas" on public.requests for update using (public.is_admin()) with check (public.is_admin());
create policy "admin borra citas" on public.requests for delete using (public.is_admin());

-- Cambia el estado de un horario dentro de la semana (uso interno)
create or replace function public._slot(p_wk text, p_d int, p_t text, p_from text[], p_to text) returns boolean
language plpgsql security definer set search_path = public as $$
declare w jsonb; n int; s jsonb;
begin
  select data into w from public.weeks where id = p_wk for update;
  if w is null then return false; end if;
  n := jsonb_array_length(w -> 'days' -> p_d -> 'slots');
  if n is null then return false; end if;
  for i in 0 .. n - 1 loop
    s := w -> 'days' -> p_d -> 'slots' -> i;
    if s ->> 't' = p_t then
      if not (coalesce(s ->> 's', 'libre') = any (p_from)) then return false; end if;
      w := jsonb_set(w, array['days', p_d::text, 'slots', i::text, 's'], to_jsonb(p_to));
      update public.weeks set data = w, updated_at = now() where id = p_wk;
      return true;
    end if;
  end loop;
  return false;
end $$;
revoke execute on function public._slot(text, int, text, text[], text) from public, anon, authenticated;

-- La clienta pide su cita: el horario queda "pendiente" al instante
create or replace function public.pedir_cita(p_wk text, p_d int, p_t text, p_name text, p_phone text,
  p_service text, p_place text, p_address text, p_notes text) returns uuid
language plpgsql security definer set search_path = public as $$
declare rid uuid; ph text := regexp_replace(coalesce(p_phone, ''), '[^0-9]', '', 'g');
begin
  if length(trim(coalesce(p_name, ''))) < 2 then raise exception 'nombre'; end if;
  if length(ph) < 10 or length(ph) > 13 then raise exception 'telefono'; end if;
  if p_service not in ('Acrílicas', 'Polygel', 'Rubber', 'Gel', 'Retiro') then raise exception 'servicio'; end if;
  if p_place not in ('Estudio', 'A domicilio') then raise exception 'lugar'; end if;
  if p_place = 'A domicilio' and length(trim(coalesce(p_address, ''))) < 3 then raise exception 'direccion'; end if;
  if (select count(*) from public.requests where phone = ph and status = 'pendiente') >= 2 then raise exception 'limite'; end if;
  if (to_date(p_wk, 'YYYY-MM-DD') + p_d + p_t::time) < (now() at time zone 'America/Monterrey') then raise exception 'pasado'; end if;
  if not public._slot(p_wk, p_d, p_t, array['libre'], 'pendiente') then raise exception 'ocupado'; end if;
  insert into public.requests (wk, d, t, name, phone, service, place, address, notes)
  values (p_wk, p_d, p_t, left(trim(p_name), 80), ph, p_service, p_place, left(p_address, 600), left(p_notes, 300))
  returning id into rid;
  return rid;
end $$;
revoke execute on function public.pedir_cita(text, int, text, text, text, text, text, text, text) from public;
grant execute on function public.pedir_cita(text, int, text, text, text, text, text, text, text) to anon, authenticated;

-- Cristina confirma o rechaza
create or replace function public.resolver_cita(p_id uuid, p_ok boolean) returns void
language plpgsql security definer set search_path = public as $$
declare r public.requests;
begin
  if not public.is_admin() then raise exception 'no autorizado'; end if;
  select * into r from public.requests where id = p_id for update;
  if r.id is null then return; end if;
  if p_ok then
    perform public._slot(r.wk, r.d, r.t, array['pendiente', 'libre'], 'agendada');
    update public.requests set status = 'confirmada' where id = p_id;
  else
    perform public._slot(r.wk, r.d, r.t, array['pendiente'], 'libre');
    update public.requests set status = 'rechazada' where id = p_id;
  end if;
end $$;
revoke execute on function public.resolver_cita(uuid, boolean) from public, anon;
grant execute on function public.resolver_cita(uuid, boolean) to authenticated;

-- 6. Fotos del catálogo (todos las ven, solo Cristina sube y borra)
insert into storage.buckets (id, name, public) values ('catalogo', 'catalogo', true) on conflict (id) do nothing;
drop policy if exists "admin sube fotos" on storage.objects;
drop policy if exists "admin borra fotos" on storage.objects;
create policy "admin sube fotos" on storage.objects for insert to authenticated with check (bucket_id = 'catalogo' and public.is_admin());
create policy "admin borra fotos" on storage.objects for delete to authenticated using (bucket_id = 'catalogo' and public.is_admin());

-- 7. Cambios en vivo (las clientas ven la agenda actualizada sin recargar)
do $$ begin
  begin alter publication supabase_realtime add table public.weeks; exception when others then null; end;
  begin alter publication supabase_realtime add table public.catalog; exception when others then null; end;
  begin alter publication supabase_realtime add table public.meta; exception when others then null; end;
  begin alter publication supabase_realtime add table public.requests; exception when others then null; end;
end $$;

-- 8. Horarios de esta semana (14 al 18 de diciembre)
insert into public.weeks (id, data) values ('2026-12-14', '{"note":"Domicilio con costo extra","days":[{"on":true,"slots":[{"t":"08:00","s":"libre","tag":""},{"t":"11:00","s":"libre","tag":""},{"t":"15:00","s":"libre","tag":""},{"t":"18:00","s":"libre","tag":""}]},{"on":true,"slots":[{"t":"08:00","s":"libre","tag":""},{"t":"13:00","s":"libre","tag":"Gel"},{"t":"15:00","s":"agendada","tag":""},{"t":"18:00","s":"agendada","tag":""}]},{"on":true,"slots":[{"t":"08:00","s":"libre","tag":""},{"t":"11:00","s":"libre","tag":""},{"t":"15:00","s":"libre","tag":""},{"t":"18:00","s":"libre","tag":""}]},{"on":true,"slots":[{"t":"08:00","s":"libre","tag":""},{"t":"11:00","s":"libre","tag":""},{"t":"15:00","s":"libre","tag":""},{"t":"18:00","s":"libre","tag":""}]},{"on":true,"slots":[{"t":"08:00","s":"libre","tag":""},{"t":"11:00","s":"libre","tag":""},{"t":"14:00","s":"libre","tag":""},{"t":"18:00","s":"agendada","tag":""}]},{"on":false,"slots":[{"t":"09:00","s":"libre","tag":""},{"t":"12:00","s":"libre","tag":""}]}]}')
on conflict (id) do nothing;
