begin;

-- El recibo es independiente del catálogo y se conserva al editar productos.
create table public.operaciones_venta (
  id uuid primary key,
  gym_id uuid not null references public.gyms(id) on delete cascade,
  branch_id uuid not null references public.branches(id) on delete cascade,
  usuario_id uuid not null,
  solicitud jsonb not null,
  resultado jsonb not null
);

alter table public.operaciones_venta enable row level security;
revoke all on public.operaciones_venta from public, anon, authenticated;

create function public.registrar_venta(p_operacion uuid, p_venta jsonb)
returns jsonb
language plpgsql security definer
set search_path = ''
as $$
declare
  v_usuario uuid := auth.uid();
  v_staff public.staff_profiles%rowtype;
  v_recibo public.operaciones_venta%rowtype;
  v_ingreso public.ingresos%rowtype;
  v_producto public.products%rowtype;
  v_item record;
  v_items jsonb := '[]';
  v_subtotal numeric := 0;
  v_descuento numeric;
  v_impuestos numeric;
  v_recibido numeric;
  v_total numeric;
  v_metodo text;
  v_referencia text;
  v_nombre_staff text;
  v_resultado jsonb;
begin
  select * into v_staff from public.staff_profiles
    where user_id = v_usuario and is_active for share;
  if not found or public.staff_puede('vender') is not true
      or v_staff.gym_id is null or v_staff.branch_id is null then
    raise exception 'sin_permiso' using errcode = '42501';
  end if;

  if p_operacion is null or jsonb_typeof(p_venta) is distinct from 'object' then
    raise exception 'venta_invalida' using errcode = '22023';
  end if;

  perform pg_advisory_xact_lock(hashtextextended('venta:' || p_operacion::text, 0));
  select * into v_recibo from public.operaciones_venta where id = p_operacion;
  if found then
    if (v_recibo.gym_id, v_recibo.branch_id, v_recibo.usuario_id, v_recibo.solicitud)
        is distinct from (v_staff.gym_id, v_staff.branch_id, v_usuario, p_venta) then
      raise exception 'operacion_distinta' using errcode = '22023';
    end if;
    return v_recibo.resultado;
  end if;

  v_metodo := p_venta->>'metodo_pago';
  v_descuento := round((p_venta->>'descuento')::numeric, 2);
  v_impuestos := round((p_venta->>'impuestos')::numeric, 2);
  v_recibido := round((p_venta->>'monto_recibido')::numeric, 2);

  if jsonb_typeof(p_venta->'items_detalle') is distinct from 'array'
      or v_metodo is null
      or v_metodo not in ('efectivo', 'tarjeta_debito', 'tarjeta_credito', 'transferencia', 'mixto')
      or not coalesce(v_descuento >= 0 and v_descuento < 'Infinity'::numeric
          and v_impuestos >= 0 and v_impuestos < 'Infinity'::numeric
          and v_recibido >= 0 and v_recibido < 'Infinity'::numeric, false) then
    raise exception 'venta_invalida' using errcode = '22023';
  end if;

  if jsonb_array_length(p_venta->'items_detalle') not between 1 and 1000
      or exists (
        select 1
        from jsonb_to_recordset(p_venta->'items_detalle') as i(product_id uuid)
        group by i.product_id having count(*) > 1 or i.product_id is null
      ) then
    raise exception 'venta_invalida' using errcode = '22023';
  end if;

  -- Bloquear siempre en el mismo orden. Dos cajas pueden vender los mismos
  -- productos y cada una descontará sus unidades del stock vigente.
  for v_item in
    select * from jsonb_to_recordset(p_venta->'items_detalle')
      as i(product_id uuid, quantity int, unit_price numeric)
    order by product_id
  loop
    if v_item.quantity is null or v_item.quantity not between 1 and 100000 then
      raise exception 'venta_invalida' using errcode = '22023';
    end if;

    select * into v_producto from public.products
      where id = v_item.product_id and gym_id = v_staff.gym_id
        and branch_id = v_staff.branch_id and is_active for update;
    if not found or v_producto.price is null or v_producto.price < 0
        or v_producto.price >= 'Infinity'::numeric
        or v_producto.price is distinct from v_item.unit_price then
      v_resultado := jsonb_build_object('estado', 'catalogo_cambio');
      exit;
    end if;

    v_subtotal := v_subtotal + round(v_producto.price * v_item.quantity, 2);
    v_items := v_items || jsonb_build_array(jsonb_build_object(
      'product_id', v_producto.id, 'product_name', v_producto.name,
      'quantity', v_item.quantity, 'unit_price', v_producto.price,
      'total', round(v_producto.price * v_item.quantity, 2)));
  end loop;

  if v_resultado is null then
    v_total := v_subtotal + v_impuestos - v_descuento;
    if v_total < 0 or v_total is distinct from round((p_venta->>'monto_final')::numeric, 2)
        or (v_metodo = 'efectivo' and v_recibido < v_total) then
      v_resultado := jsonb_build_object('estado', 'total_no_coincide');
    end if;
  end if;

  if v_resultado is null then
    v_nombre_staff := coalesce(nullif(btrim(v_staff.display_name), ''), v_usuario::text);
    v_referencia := case when v_metodo in ('tarjeta_debito', 'tarjeta_credito', 'transferencia')
      then nullif(btrim(p_venta->>'referencia_pago'), '') end;

    insert into public.ingresos (
      cliente_nombre, concepto, tipo_membresia, monto_base, subtotal, impuestos,
      descuento, monto_final, metodo_pago, monto_recibido, cambio, referencia_pago,
      usuario_staff, venta_tipo, fecha, gym_id, branch_id, items_detalle
    ) values (
      'Venta Directa', 'producto', 'ninguna', v_subtotal, v_subtotal, v_impuestos,
      v_descuento, v_total, v_metodo, case when v_metodo = 'efectivo' then v_recibido else 0 end,
      case when v_metodo = 'efectivo' then v_recibido - v_total else 0 end,
      -- Ingresos aún consulta fechas locales sin offset. Conserva el formato
      -- histórico de venta y el mismo criterio que registrar_abono.
      v_referencia, v_nombre_staff, 'producto',
      (now() at time zone 'America/Monterrey') at time zone 'UTC',
      v_staff.gym_id, v_staff.branch_id, v_items
    ) returning * into v_ingreso;

    for v_item in
      select * from jsonb_to_recordset(v_items)
        as i(product_id uuid, product_name text, quantity int, unit_price numeric)
    loop
      insert into public.product_transactions (
        product_id, product_name, type, quantity, unit_price, staff_user, notes, gym_id, branch_id
      ) values (
        v_item.product_id, v_item.product_name, 'salida', v_item.quantity,
        v_item.unit_price, v_nombre_staff, 'Venta de producto', v_staff.gym_id, v_staff.branch_id
      );

      -- El inventario admite faltantes negativos, igual que el ajuste manual.
      update public.products set stock = coalesce(stock, 0) - v_item.quantity, updated_at = now()
        where id = v_item.product_id and gym_id = v_staff.gym_id and branch_id = v_staff.branch_id;
    end loop;

    v_resultado := jsonb_build_object('estado', 'ok', 'venta', to_jsonb(v_ingreso));
  end if;

  -- Un rechazo por catálogo o total también es definitivo para este intento.
  insert into public.operaciones_venta (id, gym_id, branch_id, usuario_id, solicitud, resultado)
    values (p_operacion, v_staff.gym_id, v_staff.branch_id, v_usuario, p_venta, v_resultado);
  return v_resultado;
end;
$$;

revoke all on function public.registrar_venta(uuid, jsonb) from public, anon, authenticated;
grant execute on function public.registrar_venta(uuid, jsonb) to authenticated;

-- La venta requiere su movimiento de inventario. Los demás cobros siguen
-- usando sus rutas y políticas actuales.
create policy "Ventas se insertan desde la funcion de cobro"
  on public.ingresos as restrictive for insert to anon, authenticated
  with check (concepto is distinct from 'producto' and venta_tipo is distinct from 'producto');
create policy "Ventas se modifican desde el servidor"
  on public.ingresos as restrictive for update to anon, authenticated
  using (concepto is distinct from 'producto' and venta_tipo is distinct from 'producto')
  with check (concepto is distinct from 'producto' and venta_tipo is distinct from 'producto');
create policy "Ventas se eliminan desde el servidor"
  on public.ingresos as restrictive for delete to anon, authenticated
  using (concepto is distinct from 'producto' and venta_tipo is distinct from 'producto');

commit;
