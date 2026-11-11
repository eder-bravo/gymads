\set ON_ERROR_STOP on

-- Ejecutar con psql -f test/venta_atomica_test.sql en un servidor aislado.
create schema auth;
create schema prueba;
create role anon;
create role authenticated;
grant usage on schema auth, prueba to authenticated;

create function auth.uid() returns uuid language sql stable as $$
  select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid;
$$;
create function prueba.id(n int) returns uuid language sql immutable as $$
  select ('00000000-0000-0000-0000-' || lpad(n::text, 12, '0'))::uuid;
$$;
create table public.gyms (id uuid primary key);
create table public.branches (id uuid primary key, gym_id uuid references public.gyms);
create table public.staff_profiles (
  user_id uuid primary key, gym_id uuid, branch_id uuid,
  display_name text, is_active bool, role text
);
create function public.staff_puede(p_permiso text) returns bool language sql stable security definer as $$
  select exists (select 1 from public.staff_profiles
    where user_id = auth.uid() and is_active and role = 'mostrador'
      and p_permiso in ('vender', 'cobrar_abonos'));
$$;
create function public.current_gym_id() returns uuid language sql stable security definer as $$
  select gym_id from public.staff_profiles where user_id = auth.uid() and is_active;
$$;
create function public.current_branch_id() returns uuid language sql stable security definer as $$
  select branch_id from public.staff_profiles where user_id = auth.uid() and is_active;
$$;
create table public.products (
  id uuid primary key, gym_id uuid, branch_id uuid, name text,
  price numeric, stock int, is_active bool default true, updated_at timestamptz
);
create table public.ingresos (
  id uuid primary key default gen_random_uuid(), gym_id uuid, branch_id uuid,
  cliente_id uuid, cliente_nombre text, concepto text, tipo_membresia text, monto_base numeric,
  subtotal numeric, impuestos numeric, descuento numeric, monto_final numeric,
  metodo_pago text, monto_recibido numeric, cambio numeric, referencia_pago text,
  usuario_staff text, venta_tipo text, fecha timestamptz, items_detalle jsonb
);
create table public.access_logs (
  user_id uuid, user_name text, user_number text, access_type text, method text,
  staff_user text, access_time timestamptz, gym_id uuid, branch_id uuid,
  check (user_name <> 'Visita · Fallo simulado')
);
create table public.product_transactions (
  product_id uuid references public.products, product_name text, type text,
  quantity int, unit_price numeric, staff_user text, notes text, gym_id uuid, branch_id uuid,
  check (product_name <> 'Fallo simulado')
);
alter table public.ingresos enable row level security;
alter table public.access_logs enable row level security;
grant select, insert, update, delete on public.ingresos to authenticated;
grant select on public.products, public.product_transactions to authenticated;
grant select, insert on public.access_logs to authenticated;
create policy ingresos on public.ingresos for all to authenticated using (true);
create policy accesos on public.access_logs for all to authenticated using (true);

insert into public.gyms values (prueba.id(1)), (prueba.id(2));
insert into public.branches values
  (prueba.id(11), prueba.id(1)), (prueba.id(12), prueba.id(1)), (prueba.id(13), prueba.id(2));
insert into public.staff_profiles values
  (prueba.id(21), prueba.id(1), prueba.id(11), 'Cajera de prueba', true, 'mostrador'),
  (prueba.id(22), prueba.id(1), prueba.id(12), 'Otra sucursal', true, 'mostrador'),
  (prueba.id(23), prueba.id(1), prueba.id(11), 'Almacén', true, 'almacen');
insert into public.products (id, gym_id, branch_id, name, price, stock) values
  (prueba.id(31), prueba.id(1), prueba.id(11), 'Agua', 20, 1),
  (prueba.id(32), prueba.id(1), prueba.id(11), 'Fallo simulado', 10, 4),
  (prueba.id(33), prueba.id(1), prueba.id(12), 'Otra sede', 20, 5);

\ir ../supabase/migrations/add_product_sales_support.sql
\ir ../supabase/migrations/20261110020000_registrar_venta_atomica.sql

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
create function prueba.items(producto int, cantidad int, precio numeric)
returns jsonb language sql as $$
  select jsonb_build_array(jsonb_build_object(
    'product_id', prueba.id(producto), 'quantity', cantidad, 'unit_price', precio,
    'product_name', 'Nombre que debe ignorar el servidor'));
$$;
create function prueba.vender(operacion int, items jsonb, total numeric)
returns jsonb language sql as $$
  select public.registrar_venta(prueba.id(operacion), jsonb_build_object(
    'items_detalle', items, 'monto_final', total, 'metodo_pago', 'efectivo',
    'impuestos', 0, 'descuento', 0, 'monto_recibido', 100,
    'usuario_staff', 'Nombre que debe ignorar el servidor'));
$$;

set role authenticated;
select set_config('request.jwt.claim.sub', prueba.id(21)::text, false);
select prueba.rechaza($sql$select prueba.vender(100,
  prueba.items(31, 2, 20) || prueba.items(32, 1, 10), 50)$sql$, '23514');
select prueba.comprobar(not exists(select 1 from public.ingresos)
  and not exists(select 1 from public.product_transactions)
  and (select stock = 1 from public.products where id = prueba.id(31)),
  'si falla el segundo movimiento se revierten el ingreso y el primer descuento');

select prueba.comprobar(prueba.vender(101, prueba.items(31, 2, 20), 40)->>'estado' = 'ok',
  'el rol de mostrador vende');
select prueba.comprobar(prueba.vender(101, prueba.items(31, 2, 20), 40)->'venta'->>'id'
  = (select id::text from public.ingresos), 'se devuelve el mismo recibo');
select prueba.comprobar((select count(*) = 1 from public.ingresos)
  and (select count(*) = 1 from public.product_transactions)
  and (select stock = -1 from public.products where id = prueba.id(31)),
  'el reintento no duplica cobro ni movimiento y conserva el faltante');
select prueba.comprobar((select monto_final = 40 and cambio = 60
  and usuario_staff = 'Cajera de prueba' and items_detalle->0->>'product_name' = 'Agua'
  from public.ingresos)
  and (select staff_user = 'Cajera de prueba' from public.product_transactions),
  'el servidor registra precio, cambio, producto y cajera reales');

select prueba.rechaza($sql$select prueba.vender(101, prueba.items(31, 1, 20), 20)$sql$, '22023');
select prueba.comprobar(prueba.vender(102, prueba.items(33, 1, 20), 20)->>'estado' = 'catalogo_cambio',
  'no puede cobrar productos de otra sucursal');
select prueba.comprobar(prueba.vender(103, prueba.items(31, 1, 19), 19)->>'estado' = 'catalogo_cambio',
  'se rechaza un precio distinto al catálogo');
select prueba.comprobar(prueba.vender(104, prueba.items(31, 1, 20), 21)->>'estado' = 'total_no_coincide',
  'se rechaza un total distinto del calculado');
select prueba.rechaza($sql$insert into public.ingresos (concepto) values ('producto')$sql$, '42501');
insert into public.ingresos (concepto, venta_tipo) values ('visita', 'visita');

select set_config('request.jwt.claim.sub', prueba.id(22)::text, false);
select prueba.rechaza($sql$select prueba.vender(101, prueba.items(31, 2, 20), 40)$sql$, '22023');
select set_config('request.jwt.claim.sub', prueba.id(23)::text, false);
select prueba.rechaza($sql$select prueba.vender(105, prueba.items(31, 2, 20), 40)$sql$, '42501');
reset role;

\ir ../supabase/migrations/20260929222632_registrar_visita.sql
\ir ../supabase/migrations/20261110030000_recuperar_cobro_visita.sql

create function prueba.visita(operacion int, nombre text, monto numeric default 50)
returns uuid language sql as $$
  select public.registrar_visita_con_recibo(prueba.id(operacion), nombre,
    monto, 'transferencia', 'folio de prueba');
$$;

set role authenticated;
select set_config('request.jwt.claim.sub', prueba.id(21)::text, false);
select prueba.rechaza($sql$select prueba.visita(200, 'Fallo simulado')$sql$, '23514');
select prueba.comprobar(not exists(select 1 from public.access_logs)
  and (select count(*) = 1 from public.ingresos where concepto = 'visita'),
  'si falla la entrada se revierte el cobro de la visita');
select prueba.comprobar(prueba.visita(201, 'Invitada') is not null, 'cobra visita');
select prueba.comprobar(prueba.visita(201, 'Invitada')
  = (select id from public.ingresos where cliente_nombre = 'Visita · Invitada'),
  'la visita devuelve el recibo original');
select prueba.comprobar((select count(*) = 1 from public.ingresos
    where cliente_nombre = 'Visita · Invitada' and monto_final = 50
    and usuario_staff = 'Cajera de prueba' and referencia_pago = 'folio de prueba')
  and (select count(*) = 1 from public.access_logs where staff_user = 'Cajera de prueba'),
  'el reintento conserva un solo cobro y una sola entrada a nombre de la cajera');
select prueba.rechaza($sql$select prueba.visita(201, 'Invitada', 51)$sql$, '22023');
select prueba.rechaza($sql$select public.registrar_visita('Invitada', 50,
  'efectivo', null, 'Otro staff')$sql$, '42501');
select prueba.rechaza($sql$insert into public.access_logs (method) values ('visita')$sql$, '42501');
select set_config('request.jwt.claim.sub', prueba.id(22)::text, false);
select prueba.rechaza($sql$select prueba.visita(201, 'Invitada')$sql$, '22023');
reset role;
