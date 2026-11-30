-- Run after 002_public_order_rpc.sql. Prices are always read from the database.
create or replace function public.create_table_order(
  p_table_number smallint, p_notes text default '', p_tip numeric default 0,
  p_items jsonb default '[]'::jsonb
) returns uuid language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_session_id uuid;
  v_order_id uuid;
  v_subtotal numeric(10,2);
  v_count integer;
begin
  if p_table_number is null or p_table_number not between 1 and 50 then
    raise exception 'Mesa inválida';
  end if;
  if p_items is null or jsonb_typeof(p_items) <> 'array' then
    raise exception 'Pedido inválido';
  end if;
  if jsonb_array_length(p_items) not between 1 and 50 or length(coalesce(p_notes, '')) > 500 then
    raise exception 'El pedido excede los límites permitidos';
  end if;
  select s.id into v_session_id from public.restaurant_tables t
    join public.table_sessions s on s.table_id = t.id and s.status = 'activa'
    where t.number = p_table_number for update of s;
  if v_session_id is null then raise exception 'La mesa no está abierta'; end if;
  with requested as (
    select * from jsonb_to_recordset(p_items) as r(menu_item_id text, quantity integer, notes text)
  )
  select coalesce(sum(m.price * r.quantity), 0), count(*) into v_subtotal, v_count
  from requested r join public.menu_items m on m.id = r.menu_item_id and m.available
  where r.quantity between 1 and 50 and length(coalesce(r.notes, '')) <= 300;
  if v_count <> jsonb_array_length(p_items) then raise exception 'Revisa los platillos y cantidades'; end if;
  if p_tip is null or p_tip < 0 or p_tip > v_subtotal then raise exception 'Propina inválida'; end if;
  insert into public.orders(session_id, notes, subtotal, tip, total)
    values(v_session_id, coalesce(p_notes, ''), v_subtotal, p_tip, v_subtotal + p_tip)
    returning id into v_order_id;
  insert into public.order_items(order_id, menu_item_id, name_snapshot, price_snapshot, quantity, notes)
    select v_order_id, m.id, m.name, m.price, r.quantity, coalesce(r.notes, '')
    from jsonb_to_recordset(p_items) as r(menu_item_id text, quantity integer, notes text)
    join public.menu_items m on m.id = r.menu_item_id;
  return v_order_id;
end;
$$;
revoke all on function public.create_table_order(smallint, text, numeric, jsonb) from public;
grant execute on function public.create_table_order(smallint, text, numeric, jsonb) to anon, authenticated;
