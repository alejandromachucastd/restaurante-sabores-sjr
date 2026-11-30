create or replace function public.create_table_order(
  p_table_number smallint,
  p_notes text default '',
  p_tip numeric default 0,
  p_items jsonb default '[]'::jsonb
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_session_id uuid;
  v_order_id uuid;
  v_subtotal numeric(10, 2);
  v_item_count integer;
begin
  if jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) = 0 then
    raise exception 'El pedido debe incluir al menos un platillo';
  end if;

  select s.id into v_session_id
  from public.restaurant_tables t
  join public.table_sessions s on s.table_id = t.id and s.status = 'activa'
  where t.number = p_table_number;

  if v_session_id is null then
    raise exception 'La mesa no está abierta';
  end if;

  with requested as (
    select menu_item_id, quantity
    from jsonb_to_recordset(p_items) as item(menu_item_id text, quantity integer)
  )
  select coalesce(sum(mi.price * requested.quantity), 0), count(*)
  into v_subtotal, v_item_count
  from requested
  join public.menu_items mi on mi.id = requested.menu_item_id and mi.available = true
  where requested.quantity > 0;

  if v_item_count <> jsonb_array_length(p_items) then
    raise exception 'Uno o más platillos no están disponibles';
  end if;

  insert into public.orders (session_id, notes, subtotal, tip, total)
  values (
    v_session_id,
    coalesce(p_notes, ''),
    v_subtotal,
    greatest(coalesce(p_tip, 0), 0),
    v_subtotal + greatest(coalesce(p_tip, 0), 0)
  )
  returning id into v_order_id;

  insert into public.order_items (order_id, menu_item_id, name_snapshot, price_snapshot, quantity, notes)
  select
    v_order_id,
    mi.id,
    mi.name,
    mi.price,
    requested.quantity,
    coalesce(requested.notes, '')
  from jsonb_to_recordset(p_items) as requested(menu_item_id text, quantity integer, notes text)
  join public.menu_items mi on mi.id = requested.menu_item_id;

  return v_order_id;
end;
$$;

grant execute on function public.create_table_order(smallint, text, numeric, jsonb) to anon, authenticated;
