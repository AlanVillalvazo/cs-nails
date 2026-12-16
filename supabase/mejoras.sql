-- CS Nails · mejoras: mis citas, cancelar, lista de espera, reseñas, avisos, ajustes

-- Cada cita tiene un código secreto que se guarda en el teléfono de la clienta
alter table public.requests add column if not exists token uuid not null default gen_random_uuid();
create unique index if not exists requests_token_idx on public.requests (token);

create or replace function public.pedir_cita(p_wk text, p_d int, p_t text, p_name text, p_phone text,
  p_service text, p_place text, p_address text, p_notes text) returns uuid
language plpgsql security definer set search_path = public as $$
declare tk uuid; ph text := regexp_replace(coalesce(p_phone, ''), '[^0-9]', '', 'g');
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
  returning token into tk;
  return tk;
end $$;
revoke execute on function public.pedir_cita(text, int, text, text, text, text, text, text, text) from public;
grant execute on function public.pedir_cita(text, int, text, text, text, text, text, text, text) to anon, authenticated;

-- La clienta ve sus citas (solo las de los códigos guardados en su teléfono)
create or replace function public.mis_citas(p_tokens uuid[]) returns table (token uuid, wk text, d int, t text, service text, place text, status text)
language sql stable security definer set search_path = public as $$
  select r.token, r.wk, r.d, r.t, r.service, r.place, r.status from public.requests r
  where r.token = any (p_tokens[1:20]) order by r.wk, r.d, r.t
$$;
grant execute on function public.mis_citas(uuid[]) to anon, authenticated;

-- La clienta cancela su cita y el horario se libera
create or replace function public.cancelar_cita(p_token uuid) returns boolean
language plpgsql security definer set search_path = public as $$
declare r public.requests;
begin
  select * into r from public.requests where token = p_token for update;
  if r.id is null or r.status not in ('pendiente', 'confirmada') then return false; end if;
  if (to_date(r.wk, 'YYYY-MM-DD') + r.d + r.t::time) < (now() at time zone 'America/Monterrey') then return false; end if;
  perform public._slot(r.wk, r.d, r.t, array['pendiente', 'agendada'], 'libre');
  update public.requests set status = 'cancelada' where id = r.id;
  return true;
end $$;
grant execute on function public.cancelar_cita(uuid) to anon, authenticated;

-- Lista de espera
create table if not exists public.waitlist (
  id uuid primary key default gen_random_uuid(), wk text not null, name text not null, phone text not null, pref text,
  created_at timestamptz default now()
);
alter table public.waitlist enable row level security;
drop policy if exists "admin ve espera" on public.waitlist;
drop policy if exists "admin borra espera" on public.waitlist;
create policy "admin ve espera" on public.waitlist for select using (public.is_admin());
create policy "admin borra espera" on public.waitlist for delete using (public.is_admin());

create or replace function public.unirse_espera(p_wk text, p_name text, p_phone text, p_pref text) returns boolean
language plpgsql security definer set search_path = public as $$
declare ph text := regexp_replace(coalesce(p_phone, ''), '[^0-9]', '', 'g');
begin
  if length(trim(coalesce(p_name, ''))) < 2 then raise exception 'nombre'; end if;
  if length(ph) < 10 or length(ph) > 13 then raise exception 'telefono'; end if;
  if p_wk !~ '^\d{4}-\d{2}-\d{2}$' then raise exception 'semana'; end if;
  if exists (select 1 from public.waitlist where wk = p_wk and phone = ph) then return true; end if;
  if (select count(*) from public.waitlist where wk = p_wk) >= 60 then raise exception 'llena'; end if;
  insert into public.waitlist (wk, name, phone, pref) values (p_wk, left(trim(p_name), 80), ph, left(p_pref, 200));
  return true;
end $$;
grant execute on function public.unirse_espera(text, text, text, text) to anon, authenticated;

-- Reseñas de clientas (fotos de sus mensajes o de sus uñas)
create table if not exists public.reviews (id text primary key, path text not null, name text, txt text, at bigint not null);
alter table public.reviews enable row level security;
drop policy if exists "todos leen resenas" on public.reviews;
drop policy if exists "admin escribe resenas" on public.reviews;
create policy "todos leen resenas" on public.reviews for select using (true);
create policy "admin escribe resenas" on public.reviews for all using (public.is_admin()) with check (public.is_admin());

-- Ajustes de la página: promoción y reglas
insert into public.meta (id, data) values ('site', jsonb_build_object(
  'promo', jsonb_build_object('on', false, 'text', ''),
  'rules', jsonb_build_array(
    'Llega 5 minutos antes. Hay 15 minutos de tolerancia; después se reagenda la cita.',
    'Si no puedes asistir, avisa con al menos 24 horas para darle el lugar a alguien más.',
    'Ven con las uñas limpias, sin esmalte, si es posible.',
    'El servicio a domicilio tiene costo extra según la zona.')))
on conflict (id) do nothing;

-- Avisos al teléfono de Cristina
create table if not exists public.push_subs (endpoint text primary key, sub jsonb not null, user_id uuid default auth.uid(), created_at timestamptz default now());
alter table public.push_subs enable row level security;
drop policy if exists "admin maneja avisos" on public.push_subs;
create policy "admin maneja avisos" on public.push_subs for all using (public.is_admin()) with check (public.is_admin());

create table if not exists public.push_config (id int primary key default 1, vapid_public text, vapid_private text, hook_secret text);
alter table public.push_config enable row level security; -- sin políticas: solo el servidor la lee

create extension if not exists pg_net with schema extensions;

create or replace function public._avisar() returns trigger
language plpgsql security definer set search_path = public as $$
declare sec text; tipo text;
begin
  select hook_secret into sec from public.push_config where id = 1;
  if sec is null then return new; end if;
  if tg_table_name = 'waitlist' then tipo := 'espera';
  elsif tg_op = 'INSERT' then tipo := 'nueva';
  elsif new.status = 'cancelada' and old.status <> 'cancelada' then tipo := 'cancelada';
  else return new; end if;
  perform net.http_post(
    url := 'https://mjxdpxvnmjjpnvaryxsk.supabase.co/functions/v1/aviso',
    headers := jsonb_build_object('Content-Type', 'application/json', 'x-secret', sec),
    body := jsonb_build_object('tipo', tipo, 'r', to_jsonb(new) - 'token'));
  return new;
end $$;
revoke execute on function public._avisar() from public, anon, authenticated;
drop trigger if exists avisar_cita on public.requests;
create trigger avisar_cita after insert or update of status on public.requests for each row execute function public._avisar();
drop trigger if exists avisar_espera on public.waitlist;
create trigger avisar_espera after insert on public.waitlist for each row execute function public._avisar();

do $$ begin
  begin alter publication supabase_realtime add table public.reviews; exception when others then null; end;
  begin alter publication supabase_realtime add table public.waitlist; exception when others then null; end;
end $$;

-- Permisos de la API (el proyecto no los da solo; las reglas RLS siguen decidiendo qué ve cada quien)
grant select on public.weeks, public.catalog, public.meta, public.reviews to anon, authenticated;
grant insert, update, delete on public.weeks, public.catalog, public.meta, public.reviews to authenticated;
grant select, update, delete on public.requests to authenticated;
grant select, delete on public.waitlist to authenticated;
grant select on public.admins to authenticated;
grant select, insert, update, delete on public.push_subs to authenticated;

-- Foto de referencia de la clienta (bucket privado "referencias"; pedir_cita recibe p_ref)
-- Ver migración "foto_referencia" en Supabase.

-- Avisos a Cristina: 2 horas antes de cada cita confirmada (cada 10 min, cron "csn-2h")
-- y resumen de las citas de mañana a las 8:00 P.M. (02:00 UTC, cron "csn-manana").
-- Funciones: _push, _recordatorios, _resumen_manana; columna requests.aviso2h. Ver migración "avisos_recordatorio_cristina".

-- Cobros y reporte: columnas requests.amount, pay_method, closed_at; estados "realizada" y "no_asistio";
-- función cerrar_cita(id, ok, monto, forma); cron "csn-reporte" (20:05 hora local) avisa el último día del mes.
-- Ver migración "cobros_y_reporte_mensual".

-- Pagos parciales y deudas: requests.price (costo), requests.amount (pagado), tabla payments (cada pago/abono con fecha),
-- cerrar_cita(id, ok, costo, pagado, forma), abonar(id, monto, forma). Ver migración "pagos_parciales_y_deudas".

-- 15 dic 2026: clientas, fotos, tarjetas de regalo, reseñas de clientas, lealtad
-- (migraciones clientas_regalos_resenas y resenas_sin_foto aplicadas en Supabase)
-- tablas: clients(phone, notes, retoque_at), client_photos(phone, path), gift_cards(code, amount, to_name, from_name, msg, status)
-- requests.gift_code; reviews.stars/status/req; reviews.path ahora puede ser null
-- RPC públicas: ver_regalo, mi_lealtad, datos_resena, dejar_resena; pedir_cita ahora acepta p_gift
-- cerrar_cita acepta 'Tarjeta de regalo' y marca la tarjeta como usada
-- gift_cards.price y gift_cards.pay_method (venta_regalos): la venta de tarjetas cuenta en Cobrado; pagos con 'Tarjeta de regalo' no se suman otra vez
-- cerrar_cita_multi(p_id, p_price, p_pays jsonb): cobro con varias formas de pago (pago_dividido)
