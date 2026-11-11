begin;

-- El registro se escribe solo en la BD. Las rutas retiradas quedan reservadas
-- para que una petición de borrado demorada no pueda borrar una foto reasignada.
create table public.fotos_de_clientes_registro (
  ruta text primary key,
  cliente_id uuid,
  gym_id uuid,
  branch_id uuid,
  retirada_en timestamptz
);
alter table public.fotos_de_clientes_registro enable row level security;
revoke all on public.fotos_de_clientes_registro from public, anon, authenticated;

create function public.ruta_foto_de_sucursal(p_ruta text, p_gym uuid, p_branch uuid)
returns boolean
language sql immutable
set search_path = ''
as $$
  select coalesce(p_ruta ~ (
    '^users/' || p_gym::text || '/' || p_branch::text ||
    '/[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}[.]jpg$'
  ), false);
$$;

-- Conservar la ruta de las fotos existentes. Una ruta compartida, faltante o
-- con un autor conocido de otro gimnasio queda fuera del registro.
lock table public.users in share row exclusive mode;
with fotos as (
  select id, gym_id, branch_id, public.ruta_de_foto(photo_url) as ruta
  from public.users
  where photo_url is not null
), unicas as (
  select *, count(*) over (partition by ruta) as referencias
  from fotos
  where ruta is not null
)
insert into public.fotos_de_clientes_registro (ruta, cliente_id, gym_id, branch_id)
select f.ruta, f.id, f.gym_id, f.branch_id
from unicas f
join public.branches b on b.id = f.branch_id and b.gym_id = f.gym_id
join storage.objects o on o.bucket_id = 'users' and o.name = f.ruta
where f.referencias = 1
  and (f.ruta ~ '^users/[A-Za-z0-9_-][A-Za-z0-9_.-]*$'
       or public.ruta_foto_de_sucursal(f.ruta, f.gym_id, f.branch_id))
  and not exists (
    select 1 from public.staff_profiles s
    where s.user_id::text = o.owner_id::text and s.gym_id <> f.gym_id
  );

create function public.puede_leer_foto_de_cliente(p_ruta text)
returns boolean
language sql stable security definer
set search_path = ''
as $$
  select public.staff_puede('gestionar_clientes') and exists (
    select 1 from public.fotos_de_clientes_registro f
    where f.ruta = p_ruta and f.retirada_en is null
      and f.gym_id = public.current_gym_id()
      and f.branch_id = public.current_branch_id()
  );
$$;

create function public.puede_subir_foto_de_cliente(p_ruta text)
returns boolean
language sql stable security definer
set search_path = ''
as $$
  select public.staff_puede('gestionar_clientes')
    and public.ruta_foto_de_sucursal(p_ruta, public.current_gym_id(), public.current_branch_id())
    and not exists (select 1 from public.fotos_de_clientes_registro f where f.ruta = p_ruta);
$$;

revoke all on function public.puede_leer_foto_de_cliente(text) from public, anon, authenticated;
revoke all on function public.puede_subir_foto_de_cliente(text) from public, anon, authenticated;
grant execute on function public.puede_leer_foto_de_cliente(text) to authenticated, anon;
grant execute on function public.puede_subir_foto_de_cliente(text) to authenticated, anon;

update storage.buckets set public = false where id = 'users';
drop policy if exists "Auth can read app storage" on storage.objects;
drop policy if exists "Auth can insert app storage" on storage.objects;
drop policy if exists "Auth can update app storage" on storage.objects;
drop policy if exists "Auth can delete app storage" on storage.objects;

create policy "Personal puede leer fotos de su sucursal"
  on storage.objects for select to authenticated using (bucket_id = 'users');
create policy "Personal puede subir fotos de su sucursal"
  on storage.objects for insert to authenticated with check (bucket_id = 'users');

-- Las restricciones también se aplican si existe otra política permisiva.
create policy "Fotos solo se leen en su sucursal"
  on storage.objects as restrictive for select to anon, authenticated
  using (bucket_id <> 'users' or public.puede_leer_foto_de_cliente(name));
create policy "Fotos solo se suben a su sucursal"
  on storage.objects as restrictive for insert to anon, authenticated
  with check (bucket_id <> 'users' or public.puede_subir_foto_de_cliente(name));
create policy "Fotos no se sobrescriben"
  on storage.objects as restrictive for update to anon, authenticated
  using (bucket_id <> 'users') with check (bucket_id <> 'users');
create policy "Fotos se retiran desde la BD"
  on storage.objects as restrictive for delete to anon, authenticated
  using (bucket_id <> 'users');

create or replace function public.borrar_foto_de_cliente()
returns trigger
language plpgsql security definer
set search_path = ''
as $$
declare
  v_nueva text;
  v_retirada text;
begin
  if tg_op = 'UPDATE' and new.photo_url is not distinct from old.photo_url
      and new.gym_id is not distinct from old.gym_id
      and new.branch_id is not distinct from old.branch_id then
    return null;
  end if;

  if tg_op <> 'DELETE' and nullif(new.photo_url, '') is not null then
    v_nueva := public.ruta_de_foto(new.photo_url);
    if new.photo_url is distinct from v_nueva
      or not public.ruta_foto_de_sucursal(v_nueva, new.gym_id, new.branch_id)
      or (auth.uid() is not null and (
        not public.staff_puede('gestionar_clientes')
        or new.gym_id is distinct from public.current_gym_id()
        or new.branch_id is distinct from public.current_branch_id()
      ))
      or not exists (select 1 from public.branches b
                     where b.id = new.branch_id and b.gym_id = new.gym_id)
      or not exists (
        select 1 from storage.objects o
        where o.bucket_id = 'users' and o.name = v_nueva
          and (auth.uid() is null or o.owner_id::text = auth.uid()::text)
      ) then
      raise exception 'La foto no pertenece a esta sucursal' using errcode = '23514';
    end if;

    insert into public.fotos_de_clientes_registro (ruta, cliente_id, gym_id, branch_id)
    values (v_nueva, new.id, new.gym_id, new.branch_id)
    on conflict (ruta) do nothing;
    if not found then
      raise exception 'La foto ya está asignada o retirada' using errcode = '23514';
    end if;
  end if;

  if tg_op <> 'INSERT' then
    update public.fotos_de_clientes_registro
    set retirada_en = now(), cliente_id = null, gym_id = null, branch_id = null
    where ruta = public.ruta_de_foto(old.photo_url) and cliente_id = old.id
      and gym_id = old.gym_id and branch_id = old.branch_id and retirada_en is null
    returning ruta into v_retirada;
    if found then
      perform public.pedir_borrado_de_fotos(array[v_retirada]);
    end if;
  end if;
  return null;
end;
$$;

revoke all on function public.borrar_foto_de_cliente() from public, anon, authenticated;
drop trigger if exists borrar_foto_de_cliente on public.users;
create trigger borrar_foto_de_cliente
  after insert or delete or update of photo_url, gym_id, branch_id on public.users
  for each row execute function public.borrar_foto_de_cliente();

-- La función Edge vuelve a comprobar el retiro antes de usar la llave de servicio.
create function public.fotos_retiradas_para_borrar(p_rutas text[])
returns text[]
language sql stable security definer
set search_path = ''
as $$
  select coalesce(array_agg(f.ruta), '{}')
  from public.fotos_de_clientes_registro f
  where f.ruta = any(p_rutas) and f.retirada_en is not null;
$$;

revoke all on function public.fotos_retiradas_para_borrar(text[]) from public, anon, authenticated;
grant execute on function public.fotos_retiradas_para_borrar(text[]) to service_role;

create or replace function public.limpiar_fotos_sin_dueno()
returns integer
language plpgsql security definer
set search_path = ''
as $$
declare
  v_rutas text[];
begin
  -- La misma clave que usa la asignación evita que el recolector y el alta
  -- ganen a la vez. Las fotos antiguas sin dueño claro quedan para revisión.
  insert into public.fotos_de_clientes_registro (ruta, retirada_en)
  select o.name, now()
  from storage.objects o
  where o.bucket_id = 'users' and o.created_at < now() - interval '1 hour'
    and o.name ~ '^users/([0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}/){2}[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}[.]jpg$'
    and not exists (select 1 from public.fotos_de_clientes_registro f where f.ruta = o.name)
    and not exists (select 1 from public.users u where public.ruta_de_foto(u.photo_url) = o.name)
  order by o.created_at, o.name
  limit 500
  on conflict (ruta) do nothing;

  select array(select f.ruta
    from public.fotos_de_clientes_registro f
    join storage.objects o on o.bucket_id = 'users' and o.name = f.ruta
    where f.retirada_en is not null
    order by f.retirada_en, f.ruta
    limit 500
  ) into v_rutas;

  perform public.pedir_borrado_de_fotos(v_rutas);
  return cardinality(v_rutas);
end;
$$;

revoke all on function public.limpiar_fotos_sin_dueno() from public, anon, authenticated;

commit;
