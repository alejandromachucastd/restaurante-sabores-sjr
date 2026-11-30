alter table public.orders
  alter column session_id drop not null,
  add column order_type text not null default 'mesa'
    check (order_type in ('mesa', 'llevar', 'domicilio')),
  add column customer_name text not null default '',
  add column customer_phone text not null default '',
  add column delivery_address text not null default '',
  add column order_source text not null default 'public'
    check (order_source in ('public', 'caja')),
  add column payment_status text not null default 'pendiente'
    check (payment_status in ('pendiente', 'pagado')),
  add constraint order_paid_payment_method_check check (
    payment_status <> 'pagado' or payment_method is not null
  ),
  add constraint order_delivery_details_check check (
    (order_type = 'mesa' and session_id is not null)
    or (
      order_type in ('llevar', 'domicilio')
      and session_id is null
      and length(trim(customer_name)) between 1 and 120
      and length(trim(customer_phone)) between 7 and 30
      and (order_type = 'llevar' or length(trim(delivery_address)) between 5 and 500)
    )
  );

create or replace function public.create_order(
  p_order_type text,
  p_table_number smallint default null,
  p_customer_name text default '',
  p_customer_phone text default '',
  p_delivery_address text default '',
  p_notes text default '',
  p_tip numeric default 0,
  p_payment_method public.payment_method default null,
  p_payment_status text default 'pendiente',
  p_order_source text default 'public',
  p_items jsonb default '[]'::jsonb
)
returns uuid
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_session_id uuid;
  v_order_id uuid;
  v_subtotal numeric(10, 2);
  v_count integer;
  v_staff boolean := public.is_staff();
begin
  if p_order_type is null or p_order_type not in ('mesa', 'llevar', 'domicilio') then
    raise exception 'Tipo de pedido inválido';
  end if;
  if p_order_source is null or p_order_source not in ('public', 'caja') then
    raise exception 'Origen de pedido inválido';
  end if;
  if p_order_source = 'caja' and not v_staff then
    raise exception 'Acceso no autorizado para Caja';
  end if;
  if p_order_source = 'public' and p_payment_status <> 'pendiente' then
    raise exception 'El estado de cobro solo puede cambiarse desde Caja';
  end if;
  if p_payment_status is null or p_payment_status not in ('pendiente', 'pagado') then
    raise exception 'Estado de cobro inválido';
  end if;
  if p_payment_status = 'pagado' and (not v_staff or p_payment_method is null) then
    raise exception 'El cobro debe registrarse desde Caja con una forma de pago';
  end if;
  if p_items is null or jsonb_typeof(p_items) <> 'array' then
    raise exception 'Pedido inválido';
  end if;
  if jsonb_array_length(p_items) not between 1 and 50
    or length(coalesce(p_notes, '')) > 500 then
    raise exception 'El pedido excede los límites permitidos';
  end if;

  if p_order_type = 'mesa' then
    if p_table_number is null or p_table_number not between 1 and 50 then
      raise exception 'Mesa inválida';
    end if;
    select s.id into v_session_id
    from public.restaurant_tables t
    join public.table_sessions s on s.table_id = t.id and s.status = 'activa'
    where t.number = p_table_number
    for update of s;
    if v_session_id is null then raise exception 'La mesa no está abierta'; end if;
  else
    if p_table_number is not null then raise exception 'Este pedido no debe llevar mesa'; end if;
    if length(trim(coalesce(p_customer_name, ''))) not between 1 and 120
      or length(trim(coalesce(p_customer_phone, ''))) not between 7 and 30
      or length(coalesce(p_delivery_address, '')) > 500 then
      raise exception 'Revisa el nombre y teléfono del cliente';
    end if;
    if p_order_type = 'domicilio' and length(trim(coalesce(p_delivery_address, ''))) not between 5 and 500 then
      raise exception 'La dirección de entrega es obligatoria';
    end if;
    if p_order_type = 'llevar' and length(trim(coalesce(p_delivery_address, ''))) > 0 then
      raise exception 'Un pedido para llevar no debe tener dirección de entrega';
    end if;
  end if;

  with requested as (
    select * from jsonb_to_recordset(p_items) as r(menu_item_id text, quantity integer, notes text)
  )
  select coalesce(sum(m.price * r.quantity), 0), count(*)
  into v_subtotal, v_count
  from requested r
  join public.menu_items m on m.id = r.menu_item_id and m.available
  where r.quantity between 1 and 50 and length(coalesce(r.notes, '')) <= 300;

  if v_count <> jsonb_array_length(p_items) then
    raise exception 'Revisa los platillos y cantidades';
  end if;
  if p_tip is null or p_tip < 0 or p_tip > v_subtotal then
    raise exception 'Propina inválida';
  end if;

  insert into public.orders(
    session_id, order_type, customer_name, customer_phone, delivery_address,
    order_source, payment_status, payment_method, created_by,
    notes, subtotal, tip, total
  )
  values (
    v_session_id, p_order_type, trim(coalesce(p_customer_name, '')),
    trim(coalesce(p_customer_phone, '')), trim(coalesce(p_delivery_address, '')),
    p_order_source, p_payment_status, p_payment_method,
    case when v_staff then auth.uid() else null end,
    coalesce(p_notes, ''), v_subtotal, p_tip, v_subtotal + p_tip
  )
  returning id into v_order_id;

  insert into public.order_items(order_id, menu_item_id, name_snapshot, price_snapshot, quantity, notes)
  select v_order_id, m.id, m.name, m.price, r.quantity, coalesce(r.notes, '')
  from jsonb_to_recordset(p_items) as r(menu_item_id text, quantity integer, notes text)
  join public.menu_items m on m.id = r.menu_item_id and m.available;

  return v_order_id;
end;
$$;

revoke all on function public.create_order(
  text, smallint, text, text, text, text, numeric, public.payment_method, text, text, jsonb
) from public;
grant execute on function public.create_order(
  text, smallint, text, text, text, text, numeric, public.payment_method, text, text, jsonb
) to anon, authenticated;
