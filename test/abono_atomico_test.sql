\set ON_ERROR_STOP on

-- Ejecutar con psql -f test/abono_atomico_test.sql en un servidor de prueba vacío.
create schema prueba;
create schema auth;
create schema extensions;
create extension pgcrypto with schema extensions;
create role anon;
create role authenticated;
grant usage on schema auth, prueba to anon, authenticated;

create function auth.uid() returns uuid language sql stable as $$
  select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid;
$$;
create table public.gyms (
  id uuid primary key, price_day numeric, price_week numeric,
  price_month numeric, price_year numeric, price_inscripcion numeric
);
create table public.branches (
  id uuid primary key, gym_id uuid references public.gyms on delete cascade
);
create table public.staff_profiles (
  user_id uuid primary key, gym_id uuid, branch_id uuid,
  role text, display_name text, is_active boolean
);
create table public.users (
  id uuid primary key, gym_id uuid, branch_id uuid, name text,
  expiration_date timestamptz, last_payment_date timestamptz, is_active boolean default false
);
create table public.ingresos (
  id uuid primary key default gen_random_uuid(), gym_id uuid, branch_id uuid,
  cliente_id uuid, cliente_nombre text, concepto text not null, tipo_membresia text,
  monto_base numeric, cuota_registro numeric, descuento numeric, monto_final numeric,
  metodo_pago text, fecha timestamptz, periodo_inicio timestamptz, periodo_fin timestamptz,
  notas text, usuario_staff text, referencia_pago text,
  check (referencia_pago <> 'falla_simulada')
);
alter table public.users enable row level security;
alter table public.ingresos enable row level security;
grant select, insert, update, delete on public.users, public.ingresos to authenticated;
create policy clientes on public.users for all to authenticated using (true);
create policy ingresos on public.ingresos for all to authenticated using (true);

create function public.current_gym_id() returns uuid language sql stable security definer as $$
  select gym_id from public.staff_profiles where user_id = auth.uid() and is_active;
$$;
create function public.current_branch_id() returns uuid language sql stable security definer as $$
  select branch_id from public.staff_profiles where user_id = auth.uid() and is_active;
$$;
create function public.staff_puede(p_permiso text) returns bool language sql stable security definer as $$
  select exists (select 1 from public.staff_profiles where user_id = auth.uid() and is_active
    and ((p_permiso = 'cobrar_abonos' and role in ('mostrador', 'owner_admin'))
         or (p_permiso = 'editar_gimnasio' and role = 'owner_admin')));
$$;

insert into public.gyms (id, price_month, price_inscripcion) values
  ('00000000-0000-0000-0000-000000000001', 500, 200),
  ('00000000-0000-0000-0000-000000000002', 600, null);
insert into public.branches values
  ('00000000-0000-0000-0000-000000000011', '00000000-0000-0000-0000-000000000001'),
  ('00000000-0000-0000-0000-000000000012', '00000000-0000-0000-0000-000000000002');
insert into public.staff_profiles values
  ('00000000-0000-0000-0000-000000000021', '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000011', 'mostrador', 'Cajera de prueba', true),
  ('00000000-0000-0000-0000-000000000022', '00000000-0000-0000-0000-000000000002', '00000000-0000-0000-0000-000000000012', 'mostrador', 'Otra cajera', true),
  ('00000000-0000-0000-0000-000000000023', '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000011', 'owner_admin', 'Dueña', true),
  ('00000000-0000-0000-0000-000000000024', '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000011', 'almacen', 'Almacén', true);
insert into public.users (id, gym_id, branch_id, name, expiration_date) values
  ('00000000-0000-0000-0000-000000000031', '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000011', 'Cliente de prueba', null),
  ('00000000-0000-0000-0000-000000000032', '00000000-0000-0000-0000-000000000002', '00000000-0000-0000-0000-000000000012', 'Cliente de otro gimnasio', null),
  ('00000000-0000-0000-0000-000000000033', '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000011', 'Renovación', '2096-01-31 09:00:00+00');

\ir ../supabase/migrations/20261006150607_codigo_abono_libre.sql
\ir ../supabase/migrations/20261110010000_registrar_abono_atomico.sql

create function prueba.comprobar(ok bool, caso text) returns void language plpgsql as $$
begin
  if ok is distinct from true then raise exception 'Falló: %', caso; end if;
end;
$$;
create function prueba.rechaza(sentencia text, codigo text) returns void language plpgsql as $$
begin
  execute sentencia;
  raise exception 'La operación debía fallar';
exception when others then
  if sqlstate <> codigo then raise; end if;
end;
$$;
create function prueba.cobrar(operacion int, cliente int default 31, fijo bool default true,
    precio numeric default 500, cuota numeric default 0, pin text default null,
    referencia text default null) returns jsonb language sql as $$
  select public.registrar_abono(
    ('00000000-0000-0000-0000-' || lpad(operacion::text, 12, '0'))::uuid,
    ('00000000-0000-0000-0000-' || lpad(cliente::text, 12, '0'))::uuid,
    'Meses', 1, fijo, precio, true, cuota, 'transferencia', referencia, pin);
$$;

set role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-000000000023', false);
select public.guardar_codigo_abono_libre('1234');
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-000000000021', false);
select prueba.rechaza($sql$select prueba.cobrar(101, cuota => 200, referencia => 'falla_simulada')$sql$, '23514');
select prueba.comprobar((select expiration_date is null and last_payment_date is null and not is_active
  from public.users where name = 'Cliente de prueba') and not exists(select 1 from public.ingresos),
  'si falla el ingreso se revierte toda la renovación');
select prueba.rechaza($sql$update public.users set expiration_date = now()$sql$, '42501');
select prueba.rechaza($sql$insert into public.ingresos (concepto) values ('abono')$sql$, '42501');
update public.users set name = 'Cliente de prueba actualizado' where name = 'Cliente de prueba';
insert into public.ingresos (concepto) values ('producto');
select prueba.comprobar(prueba.cobrar(102, cuota => 200, referencia => ' folio ficticio ')->>'estado' = 'ok', 'primer abono');
select prueba.comprobar((select monto_base = 500 and cuota_registro = 200 and monto_final = 700
  and referencia_pago = 'folio ficticio' and usuario_staff = 'Cajera de prueba'
  from public.ingresos where concepto = 'abono'), 'importe, inscripción, referencia y cajera');
select prueba.comprobar(prueba.cobrar(102, cuota => 200, referencia => ' folio ficticio ')->>'ingreso_id'
  = (select id::text from public.ingresos where concepto = 'abono'), 'reintento recupera el mismo ingreso');
select prueba.comprobar((select count(*) from public.ingresos where concepto = 'abono') = 1,
  'reintento no crea otro ingreso');
select prueba.rechaza($sql$select prueba.cobrar(102, precio => 501)$sql$, '22023');
select prueba.comprobar(prueba.cobrar(103, cuota => 200)->>'estado' = 'precios_cambiaron',
  'segundo cobro no repite inscripción');
select prueba.comprobar(prueba.cobrar(104, cliente => 33)->>'vence' like '2096-02-29T09:00:00%',
  'renovación de fin de mes en año bisiesto');
select prueba.comprobar(prueba.cobrar(105, cliente => 33)->>'vence' like '2096-03-29T09:00:00%',
  'otro abono empieza desde la nueva vigencia');

select prueba.comprobar(prueba.cobrar(106, fijo => false, precio => 350)->>'estado' = 'pin_requerido',
  'el servidor pide PIN al mostrador');
select prueba.comprobar(prueba.cobrar(106, fijo => false, precio => 350, pin => '9999')->>'estado' = 'pin_incorrecto',
  'PIN incorrecto no cobra');
reset role;
select prueba.comprobar((select count(*) from public.intentos_codigo_abono_libre) = 1, 'persiste el intento fallido');
set role authenticated;
select prueba.comprobar(prueba.cobrar(106, fijo => false, precio => 350, pin => '1234')->>'estado' = 'ok',
  'el mismo intento se puede autorizar con el PIN correcto');
select prueba.comprobar(prueba.cobrar(106, fijo => false, precio => 350)->>'estado' = 'ok',
  'se recupera un abono confirmado sin guardar el PIN');
select prueba.comprobar(prueba.cobrar(107, cliente => 32)->>'estado' = 'cliente_no_disponible', 'aislamiento por gimnasio');
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-000000000022', false);
select prueba.rechaza($sql$select prueba.cobrar(102, cuota => 200, referencia => ' folio ficticio ') $sql$, '22023');
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-000000000024', false);
select prueba.rechaza($sql$select prueba.cobrar(108)$sql$, '42501');
reset role;
