\set ON_ERROR_STOP on

-- Ejecutar con psql -f test/aislamiento_fotos_test.sql en un servidor de prueba vacío.
create schema prueba;
create schema auth;
create schema storage;
create role anon;
create role authenticated;
create role service_role bypassrls;
grant usage on schema auth, storage, prueba to anon, authenticated, service_role;

create function auth.uid() returns uuid language sql stable as $$
  select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid;
$$;

create table public.gyms (id uuid primary key);
create table public.branches (
  id uuid primary key, gym_id uuid references public.gyms on delete cascade
);
create table public.staff_profiles (user_id uuid, gym_id uuid, branch_id uuid, role text, is_active bool);
create table public.users (
  id uuid primary key default gen_random_uuid(),
  gym_id uuid references public.gyms on delete cascade,
  branch_id uuid references public.branches on delete cascade,
  photo_url text
);

create function public.current_gym_id() returns uuid language sql stable security definer as $$
  select gym_id from public.staff_profiles where user_id = auth.uid() and is_active;
$$;
create function public.current_branch_id() returns uuid language sql stable security definer as $$
  select branch_id from public.staff_profiles where user_id = auth.uid() and is_active;
$$;
create function public.staff_puede(p_permiso text) returns bool language sql stable security definer as $$
  select p_permiso = 'gestionar_clientes' and exists (
    select 1 from public.staff_profiles where user_id = auth.uid() and is_active and role = 'mostrador'
  );
$$;
create function public.ruta_de_foto(p_foto text) returns text language sql immutable as $$
  select case when p_foto like 'http%'
    then substring(p_foto from '/object/(?:public|sign|authenticated)/users/([^?]+)')
    else p_foto end;
$$;
create table prueba.borrados (rutas text[]);
create function public.pedir_borrado_de_fotos(p_rutas text[]) returns void language sql as $$
  insert into prueba.borrados values (p_rutas);
$$;

create table storage.buckets (id text primary key, public bool);
create table storage.objects (
  bucket_id text, name text, owner_id text default auth.uid()::text,
  created_at timestamptz default now(), primary key (bucket_id, name)
);
alter table storage.objects enable row level security;
grant select, insert, update, delete on storage.objects to anon, authenticated;
create policy "Auth can read app storage" on storage.objects for select using (true);
create policy "Auth can insert app storage" on storage.objects for insert with check (true);
create policy permisiva_adicional on storage.objects for all using (true);

alter table public.users enable row level security;
grant select, insert, update, delete on public.users to authenticated;
create policy usuarios_de_sucursal on public.users for all to authenticated
  using (branch_id = public.current_branch_id() and public.staff_puede('gestionar_clientes'));

insert into public.gyms values ('00000000-0000-0000-0000-000000000001'), ('00000000-0000-0000-0000-000000000002');
insert into public.branches values
  ('00000000-0000-0000-0000-000000000011', '00000000-0000-0000-0000-000000000001'),
  ('00000000-0000-0000-0000-000000000012', '00000000-0000-0000-0000-000000000002'),
  ('00000000-0000-0000-0000-000000000013', '00000000-0000-0000-0000-000000000001');
insert into public.staff_profiles values
  ('00000000-0000-0000-0000-000000000101', '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000011', 'mostrador', true),
  ('00000000-0000-0000-0000-000000000102', '00000000-0000-0000-0000-000000000002', '00000000-0000-0000-0000-000000000012', 'mostrador', true),
  ('00000000-0000-0000-0000-000000000103', '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000011', 'almacen', true),
  ('00000000-0000-0000-0000-000000000104', '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000013', 'mostrador', true);
insert into storage.buckets values ('users', true);
insert into storage.objects (bucket_id, name, owner_id) values
  ('users', 'users/antigua_a.jpg', '00000000-0000-0000-0000-000000000101'),
  ('users', 'users/antigua_b.jpg', '00000000-0000-0000-0000-000000000102'),
  ('users', 'users/compartida.jpg', null),
  ('users', 'users/autor_externo.jpg', '00000000-0000-0000-0000-000000000102'),
  ('otro_bucket', 'sin_cambio.jpg', null);
insert into public.users (gym_id, branch_id, photo_url) values
  ('00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000011',
   'https://example.test/storage/v1/object/sign/users/users/antigua_a.jpg?token=ficticio'),
  ('00000000-0000-0000-0000-000000000002', '00000000-0000-0000-0000-000000000012', 'users/antigua_b.jpg'),
  ('00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000011', 'users/compartida.jpg'),
  ('00000000-0000-0000-0000-000000000002', '00000000-0000-0000-0000-000000000012', 'users/compartida.jpg'),
  ('00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000011', 'users/autor_externo.jpg');

\ir ../supabase/migrations/20261110000000_aislar_fotos_de_clientes.sql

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

select prueba.comprobar(not (select public from storage.buckets where id = 'users'), 'bucket privado');
set role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-000000000101', false);
select prueba.comprobar((select array_agg(name) from storage.objects where bucket_id = 'users')
  = array['users/antigua_a.jpg'], 'lectura histórica acotada a la sucursal');
select prueba.comprobar(exists (select 1 from storage.objects where bucket_id = 'otro_bucket'), 'otro bucket intacto');
with afectadas as (delete from storage.objects where bucket_id = 'users' returning 1)
select prueba.comprobar(not exists (select 1 from afectadas), 'borrado directo bloqueado');
with afectadas as (update storage.objects set name = 'users/renombrada.jpg' where bucket_id = 'users' returning 1)
select prueba.comprobar(not exists (select 1 from afectadas), 'sobrescritura directa bloqueada');
select prueba.rechaza($sql$
  insert into storage.objects (bucket_id, name) values ('users', 'users/antigua_nueva.jpg')
$sql$, '42501');
select prueba.rechaza($sql$
  insert into storage.objects (bucket_id, name) values
  ('users', 'users/00000000-0000-0000-0000-000000000002/00000000-0000-0000-0000-000000000012/00000000-0000-0000-0000-000000000201.jpg')
$sql$, '42501');
select prueba.rechaza($sql$
  update public.users set photo_url = 'users/antigua_b.jpg' where photo_url like '%antigua_a.jpg%'
$sql$, '23514');
select prueba.rechaza($sql$
  select public.fotos_retiradas_para_borrar(array['users/antigua_b.jpg'])
$sql$, '42501');

-- Sustituir una foto histórica con una subida válida. Retirar la anterior
-- solo después del cambio confirmado de la ficha.
insert into storage.objects (bucket_id, name) values
  ('users', 'users/00000000-0000-0000-0000-000000000001/00000000-0000-0000-0000-000000000011/00000000-0000-0000-0000-000000000201.jpg');
update public.users
set photo_url = 'users/00000000-0000-0000-0000-000000000001/00000000-0000-0000-0000-000000000011/00000000-0000-0000-0000-000000000201.jpg'
where photo_url like '%antigua_a.jpg%';
select prueba.comprobar((select count(*) from storage.objects where bucket_id = 'users' and name like '%201.jpg') = 1,
  'subida asignada legible en su sucursal');
select prueba.rechaza($sql$
  insert into public.users (gym_id, branch_id, photo_url)
  select gym_id, branch_id, photo_url from public.users where photo_url like '%201.jpg'
$sql$, '23514');
insert into storage.objects (bucket_id, name) values
  ('users', 'users/00000000-0000-0000-0000-000000000001/00000000-0000-0000-0000-000000000011/00000000-0000-0000-0000-000000000204.jpg');
insert into public.users (gym_id, branch_id, photo_url) values
  ('00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000011',
   'users/00000000-0000-0000-0000-000000000001/00000000-0000-0000-0000-000000000011/00000000-0000-0000-0000-000000000204.jpg');
select prueba.comprobar(exists (select 1 from storage.objects where name like '%204.jpg'), 'alta con foto');
delete from public.users where photo_url like '%204.jpg';
select prueba.rechaza($sql$
  insert into public.users (gym_id, branch_id, photo_url) values
    ('00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000011',
     'users/00000000-0000-0000-0000-000000000001/00000000-0000-0000-0000-000000000011/00000000-0000-0000-0000-000000000204.jpg')
$sql$, '23514');
delete from public.users where photo_url = 'users/compartida.jpg';
reset role;
set role service_role;
select prueba.comprobar(public.fotos_retiradas_para_borrar(array['users/antigua_a.jpg', 'users/antigua_b.jpg', 'users/compartida.jpg'])
  = array['users/antigua_a.jpg'], 'borrado privilegiado solo para rutas retiradas');
reset role;

set role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-000000000102', false);
select prueba.comprobar((select array_agg(name) from storage.objects where bucket_id = 'users')
  = array['users/antigua_b.jpg'], 'segundo gimnasio aislado');
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-000000000103', false);
select prueba.comprobar(not exists (select 1 from storage.objects where bucket_id = 'users'), 'Almacén sin lectura');
select prueba.rechaza($sql$
  insert into storage.objects (bucket_id, name) values
  ('users', 'users/00000000-0000-0000-0000-000000000001/00000000-0000-0000-0000-000000000011/00000000-0000-0000-0000-000000000203.jpg')
$sql$, '42501');
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-000000000104', false);
select prueba.comprobar(not exists (select 1 from storage.objects where bucket_id = 'users'), 'otra sucursal del mismo gimnasio aislada');
reset role;
set role anon;
select set_config('request.jwt.claim.sub', '', false);
select prueba.comprobar(not exists (select 1 from storage.objects where bucket_id = 'users'), 'sin sesión no se lee');
reset role;

insert into storage.objects (bucket_id, name, created_at) values
  ('users', 'users/00000000-0000-0000-0000-000000000001/00000000-0000-0000-0000-000000000011/00000000-0000-0000-0000-000000000202.jpg', now() - interval '2 hours');
select prueba.comprobar(public.limpiar_fotos_sin_dueno() = 3, 'reintenta fotos retiradas y recoge subidas sin ficha');
delete from public.gyms where id = '00000000-0000-0000-0000-000000000001';
select prueba.comprobar(
  exists (select 1 from prueba.borrados where rutas[1] like '%201.jpg')
  and exists (select 1 from prueba.borrados where rutas[1] like '%204.jpg')
  and not exists (select 1 from prueba.borrados where rutas && array['users/compartida.jpg', 'users/antigua_b.jpg']),
  'la cascada retira las fotos de su gimnasio y conserva las ambiguas y ajenas');
