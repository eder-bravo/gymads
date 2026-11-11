begin;

create table public.operaciones_visita (
  id uuid primary key,
  gym_id uuid not null references public.gyms(id) on delete cascade,
  branch_id uuid not null references public.branches(id) on delete cascade,
  usuario_id uuid not null,
  solicitud jsonb not null,
  ingreso_id uuid not null
);

alter table public.operaciones_visita enable row level security;
revoke all on public.operaciones_visita from public, anon, authenticated;

create function public.registrar_visita_con_recibo(
  p_operacion uuid,
  p_nombre text,
  p_monto numeric,
  p_metodo_pago text,
  p_referencia text
)
returns uuid
language plpgsql security definer
set search_path = ''
as $$
declare
  v_usuario uuid := auth.uid();
  v_staff public.staff_profiles%rowtype;
  v_recibo public.operaciones_visita%rowtype;
  v_solicitud jsonb := jsonb_build_array(p_nombre, p_monto, p_metodo_pago, p_referencia);
  v_ingreso uuid;
begin
  select * into v_staff from public.staff_profiles
    where user_id = v_usuario and is_active for share;
  if not found or public.staff_puede('cobrar_abonos') is not true
      or v_staff.gym_id is null or v_staff.branch_id is null then
    raise exception 'sin_permiso' using errcode = '42501';
  end if;
  if p_operacion is null or p_monto is null or p_monto <= 0
      or p_monto >= 'Infinity'::numeric or round(p_monto, 2) <> p_monto then
    raise exception 'monto_invalido' using errcode = '22023';
  end if;

  perform pg_advisory_xact_lock(hashtextextended('visita:' || p_operacion::text, 0));
  select * into v_recibo from public.operaciones_visita where id = p_operacion;
  if found then
    if (v_recibo.gym_id, v_recibo.branch_id, v_recibo.usuario_id, v_recibo.solicitud)
        is distinct from (v_staff.gym_id, v_staff.branch_id, v_usuario, v_solicitud) then
      raise exception 'operacion_distinta' using errcode = '22023';
    end if;
    return v_recibo.ingreso_id;
  end if;

  -- La función anterior ya inserta el ingreso y la entrada juntos. Se
  -- conserva como implementación privada y se le pasa el empleado real.
  v_ingreso := public.registrar_visita(
    p_nombre, p_monto, p_metodo_pago, p_referencia,
    coalesce(nullif(btrim(v_staff.display_name), ''), v_usuario::text)
  );
  insert into public.operaciones_visita (id, gym_id, branch_id, usuario_id, solicitud, ingreso_id)
    values (p_operacion, v_staff.gym_id, v_staff.branch_id, v_usuario, v_solicitud, v_ingreso);
  return v_ingreso;
end;
$$;

revoke all on function public.registrar_visita(text, numeric, text, text, text)
  from public, anon, authenticated;
revoke all on function public.registrar_visita_con_recibo(uuid, text, numeric, text, text)
  from public, anon, authenticated;
grant execute on function public.registrar_visita_con_recibo(uuid, text, numeric, text, text)
  to authenticated;

-- La app registra las dos filas mediante la función anterior.
create policy "Visitas se insertan desde la funcion de cobro"
  on public.ingresos as restrictive for insert to anon, authenticated
  with check (concepto is distinct from 'visita' and venta_tipo is distinct from 'visita');
create policy "Visitas se modifican desde el servidor"
  on public.ingresos as restrictive for update to anon, authenticated
  using (concepto is distinct from 'visita' and venta_tipo is distinct from 'visita')
  with check (concepto is distinct from 'visita' and venta_tipo is distinct from 'visita');
create policy "Visitas se eliminan desde el servidor"
  on public.ingresos as restrictive for delete to anon, authenticated
  using (concepto is distinct from 'visita' and venta_tipo is distinct from 'visita');
create policy "Entradas de visita se registran con su cobro"
  on public.access_logs as restrictive for insert to anon, authenticated
  with check (method is distinct from 'visita');

commit;
