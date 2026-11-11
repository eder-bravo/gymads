begin;

-- El recibo sobrevive a cambios posteriores en el cliente o el ingreso.
-- No contiene el PIN. Solo la función de cobro puede leerlo o escribirlo.
create table public.operaciones_abono (
  id uuid primary key,
  gym_id uuid not null references public.gyms(id) on delete cascade,
  branch_id uuid not null references public.branches(id) on delete cascade,
  usuario_id uuid not null,
  solicitud jsonb not null,
  resultado jsonb not null
);
create index operaciones_abono_gym_idx on public.operaciones_abono (gym_id);
alter table public.operaciones_abono enable row level security;
revoke all on public.operaciones_abono from public, anon, authenticated;

-- La comprobación al abrir el formulario y la del cobro comparten el límite.
create or replace function public.autorizar_abono_libre(p_pin text)
returns boolean
language plpgsql security definer
set search_path = public, extensions, pg_temp
as $$
declare
  v_gym uuid := public.current_gym_id();
  v_usuario uuid := auth.uid();
  v_hash text;
begin
  if v_gym is null or v_usuario is null
     or not public.staff_puede('cobrar_abonos') then
    raise exception 'sin_permiso' using errcode = '42501';
  end if;

  perform pg_advisory_xact_lock(416271, hashtext(v_usuario::text));
  if (select count(*) from public.intentos_codigo_abono_libre
      where user_id = v_usuario and fecha > now() - interval '10 minutes') >= 5 then
    raise exception 'demasiados_intentos';
  end if;

  select pin_hash into v_hash from public.gym_codigo_abono_libre
    where gym_id = v_gym for share;
  if v_hash is null then raise exception 'sin_codigo'; end if;

  if p_pin ~ '^[0-9]{4,6}$' and crypt(p_pin, v_hash) = v_hash then
    delete from public.intentos_codigo_abono_libre where user_id = v_usuario;
    return true;
  end if;

  insert into public.intentos_codigo_abono_libre (user_id, gym_id)
  values (v_usuario, v_gym);
  return false;
end;
$$;

create function public.registrar_abono(
  p_operacion uuid,
  p_cliente uuid,
  p_periodo text,
  p_cantidad integer,
  p_fijo boolean,
  p_precio numeric,
  p_cobrar_inscripcion boolean,
  p_inscripcion numeric,
  p_metodo text,
  p_referencia text,
  p_pin text default null
)
returns jsonb
language plpgsql security definer
set search_path = ''
set timezone = 'UTC'
as $$
declare
  v_usuario uuid := auth.uid();
  v_gym uuid := public.current_gym_id();
  v_branch uuid := public.current_branch_id();
  v_solicitud jsonb := jsonb_build_array(p_cliente, p_periodo, p_cantidad,
    p_fijo, p_precio, p_cobrar_inscripcion, p_inscripcion, p_metodo, p_referencia);
  v_recibo public.operaciones_abono%rowtype;
  v_cliente public.users%rowtype;
  v_precios public.gyms%rowtype;
  v_staff public.staff_profiles%rowtype;
  v_precio numeric;
  v_cuota numeric;
  v_abono numeric;
  v_periodo interval;
  v_zona text;
  v_ahora timestamptz;
  v_inicio timestamptz;
  v_fin timestamptz;
  v_ingreso uuid;
  v_resultado jsonb;
begin
  if v_usuario is null or v_gym is null or v_branch is null
     or not public.staff_puede('cobrar_abonos') then
    raise exception 'sin_permiso' using errcode = '42501';
  end if;

  if p_operacion is null or p_cliente is null or p_cantidad is null
     or p_cantidad not between 1 and 100000 or p_fijo is null
     or p_cobrar_inscripcion is null
     or p_precio is null or p_precio <= 0 or p_precio >= 'Infinity'::numeric
     or p_inscripcion is null or p_inscripcion < 0 or p_inscripcion >= 'Infinity'::numeric
     or p_periodo is null or p_periodo not in ('Días', 'Semanas', 'Meses', 'Años')
     or p_metodo is null or p_metodo not in ('efectivo', 'tarjeta_debito', 'tarjeta_credito', 'transferencia') then
    raise exception 'abono_invalido' using errcode = '22023';
  end if;

  perform pg_advisory_xact_lock(hashtextextended('abono:' || p_operacion::text, 0));
  select * into v_recibo from public.operaciones_abono where id = p_operacion;
  if found then
    if (v_recibo.gym_id, v_recibo.branch_id, v_recibo.usuario_id, v_recibo.solicitud)
       is distinct from (v_gym, v_branch, v_usuario, v_solicitud) then
      raise exception 'operacion_distinta' using errcode = '22023';
    end if;
    return v_recibo.resultado;
  end if;

  -- Cobros concurrentes distintos se encadenan sobre la última vigencia.
  select * into v_cliente from public.users
    where id = p_cliente and gym_id = v_gym and branch_id = v_branch for update;
  if not found then
    v_resultado := jsonb_build_object('estado', 'cliente_no_disponible');
  else
    select * into strict v_precios from public.gyms where id = v_gym for share;
    v_precio := case when not p_fijo then p_precio else case p_periodo
      when 'Días' then v_precios.price_day when 'Semanas' then v_precios.price_week
      when 'Meses' then v_precios.price_month when 'Años' then v_precios.price_year
    end end;
    v_cuota := case when p_cobrar_inscripcion and v_cliente.expiration_date is null
      then coalesce(v_precios.price_inscripcion, 0) else 0 end;
    if v_precio is distinct from p_precio or v_cuota is distinct from p_inscripcion then
      v_resultado := jsonb_build_object('estado', 'precios_cambiaron');
    end if;
  end if;

  if v_resultado is null then
    select * into strict v_staff from public.staff_profiles where user_id = v_usuario;
    if not p_fijo and v_staff.role not in ('owner_admin', 'encargado')
       and coalesce(v_precios.price_day, v_precios.price_week,
                    v_precios.price_month, v_precios.price_year) is not null then
      if p_pin is null then return jsonb_build_object('estado', 'pin_requerido'); end if;
      begin
        if not public.autorizar_abono_libre(p_pin) then
          -- No lanzar una excepción: se perdería el intento fallido del PIN.
          return jsonb_build_object('estado', 'pin_incorrecto');
        end if;
      exception when raise_exception then
        if sqlerrm in ('demasiados_intentos', 'sin_codigo') then
          return jsonb_build_object('estado', sqlerrm);
        end if;
        raise;
      end;
    end if;

    v_ahora := clock_timestamp();
    v_inicio := greatest(v_cliente.expiration_date, v_ahora);
    -- La app ya suma sobre UTC en una renovación vigente y sobre la hora
    -- local del gimnasio al iniciar un periodo desde hoy.
    v_zona := case when v_cliente.expiration_date > v_ahora
      then 'UTC' else 'America/Monterrey' end;
    v_periodo := case p_periodo
      when 'Días' then make_interval(days => p_cantidad)
      when 'Semanas' then make_interval(weeks => p_cantidad)
      when 'Meses' then make_interval(months => p_cantidad)
      when 'Años' then make_interval(years => p_cantidad) end;
    v_fin := ((v_inicio at time zone v_zona) + v_periodo) at time zone v_zona;
    v_abono := round(v_precio * p_cantidad, 2);
    v_cuota := round(v_cuota, 2);

    update public.users set expiration_date = v_fin, last_payment_date = v_ahora,
      is_active = true where id = v_cliente.id;

    insert into public.ingresos (
      cliente_id, cliente_nombre, concepto, tipo_membresia, monto_base,
      cuota_registro, descuento, monto_final, metodo_pago, fecha, periodo_inicio,
      periodo_fin, notas, usuario_staff, referencia_pago, gym_id, branch_id
    ) values (
      v_cliente.id, v_cliente.name, 'abono',
      format('%s: %s %s × $%s%s', case when p_fijo then 'Abono' else 'Abono libre' end,
        p_cantidad, lower(p_periodo), round(v_precio, 2),
        case when p_fijo then '' else ' = $' || v_abono end),
      v_abono, v_cuota, 0, v_abono + v_cuota, p_metodo,
      (v_ahora at time zone 'America/Monterrey') at time zone 'UTC',
      (v_inicio at time zone v_zona) at time zone 'UTC',
      (v_fin at time zone v_zona) at time zone 'UTC',
      (case when p_fijo then 'Costo fijo' else 'Abono libre' end) ||
        (case when v_cuota > 0 then ' · con inscripción' else '' end),
      coalesce(nullif(btrim(v_staff.display_name), ''), v_usuario::text),
      case when p_metodo <> 'efectivo' then nullif(btrim(p_referencia), '') end,
      v_gym, v_branch
    ) returning id into v_ingreso;

    v_resultado := jsonb_build_object('estado', 'ok', 'ingreso_id', v_ingreso,
      'vence', v_fin, 'pagado', v_ahora);
  end if;

  -- También fija el rechazo por cambio de precio o cliente no disponible:
  -- una petición anterior demorada no puede cobrar tras ese resultado.
  insert into public.operaciones_abono (id, gym_id, branch_id, usuario_id, solicitud, resultado)
  values (p_operacion, v_gym, v_branch, v_usuario, v_solicitud, v_resultado);
  return v_resultado;
end;
$$;

revoke all on function public.registrar_abono(uuid, uuid, text, integer, boolean,
  numeric, boolean, numeric, text, text, text) from public, anon, authenticated;
grant execute on function public.registrar_abono(uuid, uuid, text, integer, boolean,
  numeric, boolean, numeric, text, text, text) to authenticated;

-- Las ediciones normales de clientes siguen permitidas. Los campos de
-- cobro solo pueden cambiar desde la función de arriba o por administración.
create function public.proteger_vigencia_de_abono()
returns trigger language plpgsql set search_path = '' as $$
begin
  if current_user in ('anon', 'authenticated') and (
    (tg_op = 'INSERT' and (new.expiration_date is not null or new.last_payment_date is not null))
    or (tg_op = 'UPDATE' and (new.expiration_date, new.last_payment_date)
        is distinct from (old.expiration_date, old.last_payment_date))
  ) then
    raise exception 'usar_registrar_abono' using errcode = '42501';
  end if;
  return new;
end;
$$;

create trigger proteger_vigencia_de_abono before insert or update on public.users
  for each row execute function public.proteger_vigencia_de_abono();

-- Las ventas y visitas conservan sus rutas. Un abono tampoco se puede
-- fabricar cambiando el concepto de un ingreso existente.
create policy "Abonos se insertan desde la funcion de cobro"
  on public.ingresos as restrictive for insert to anon, authenticated
  with check (concepto <> 'abono');
create policy "Abonos se modifican desde el servidor"
  on public.ingresos as restrictive for update to anon, authenticated
  using (concepto <> 'abono') with check (concepto <> 'abono');
create policy "Abonos se eliminan desde el servidor"
  on public.ingresos as restrictive for delete to anon, authenticated
  using (concepto <> 'abono');

commit;
