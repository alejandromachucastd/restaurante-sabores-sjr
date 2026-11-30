-- Cada mesero responde solo por sus mesas.
--
-- El panel ya esconde las acciones sobre mesas ajenas (filtro «Mías», candado
-- en Mesas y Comandas y guardas en OpsStore), pero las políticas
-- `staff_manage_*` de 001 solo piden `is_staff()`: cualquier perfil activo
-- podía cerrar la mesa de otro mesero llamando la API directamente.
--
-- La regla queda así, en el panel y en la base:
--   * admin y caja operan todo el salón (cobran y supervisan);
--   * mesero opera las sesiones que abrió y las que no tienen mesero todavía
--     (pedido levantado desde el menú público);
--   * cocina mueve comandas, pero no cierra mesas.
--
-- Se aplica sin tocar datos: solo funciones y políticas.

-- ¿El usuario en sesión puede operar la sesión de mesa indicada?
create or replace function public.can_operate_session(p_session_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $fn$
  select public.has_role(array['admin', 'cajero']::public.user_role[])
    or exists (
      select 1
      from public.table_sessions s
      where s.id = p_session_id
        and s.status = 'activa'
        and (s.opened_by is null or s.opened_by = auth.uid())
    );
$fn$;

revoke all on function public.can_operate_session(uuid) from public;
grant execute on function public.can_operate_session(uuid) to authenticated;

-- set_table_open: abrir una mesa libre sigue abierto a todo el personal porque
-- abrirla es lo que se la asigna; cerrarla solo lo puede hacer quien la atiende
-- o caja/administración.
create or replace function public.set_table_open(p_number smallint, p_open boolean)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $fn$
declare
  v_table_id uuid;
  v_session_id uuid;
begin
  if not public.is_staff() then
    raise exception 'Acceso no autorizado';
  end if;
  if p_open is null then
    raise exception 'Indica si se debe abrir o cerrar la mesa';
  end if;

  select id
  into v_table_id
  from public.restaurant_tables
  where number = p_number
  for update;

  if v_table_id is null then
    raise exception 'Mesa no encontrada';
  end if;

  if p_open then
    if exists (
      select 1
      from public.table_sessions
      where table_id = v_table_id and status = 'activa'
    ) then
      raise exception 'La mesa ya está abierta';
    end if;

    insert into public.table_sessions(table_id, opened_by)
    values (v_table_id, auth.uid());
    update public.restaurant_tables
    set status = 'abierta', opened_at = now(), closed_at = null
    where id = v_table_id;
    return;
  end if;

  select id
  into v_session_id
  from public.table_sessions
  where table_id = v_table_id and status = 'activa'
  for update;

  if v_session_id is null then
    raise exception 'La mesa ya está cerrada';
  end if;

  -- Mesero: solo cierra la mesa que él abrió.
  if not public.can_operate_session(v_session_id) then
    raise exception 'Esa mesa la atiende otro mesero';
  end if;

  if exists (
    select 1
    from public.orders
    where session_id = v_session_id
      and status not in ('entregada', 'cancelada')
  ) then
    raise exception 'No se puede cerrar la mesa: tiene pedidos sin entregar';
  end if;

  if exists (
    select 1
    from public.orders
    where session_id = v_session_id
      and status <> 'cancelada'
      and total > 0
      and payment_status <> 'pagado'
  ) then
    raise exception 'No se puede cerrar la mesa: tiene saldo pendiente por cobrar';
  end if;

  update public.table_sessions
  set status = 'cerrada', closed_at = now(), closed_by = auth.uid()
  where id = v_session_id;
  update public.restaurant_tables
  set status = 'cerrada', closed_at = now()
  where id = v_table_id;
end;
$fn$;

revoke all on function public.set_table_open(smallint, boolean) from public, anon;
grant execute on function public.set_table_open(smallint, boolean) to authenticated;

-- create_order: el panel de caja/mesero no debe levantar comandas en la mesa de
-- otro mesero. El menú público (anon) y cocina quedan fuera de esta regla.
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
as $fn$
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
    -- La mesa de otro mesero solo la opera su dueño o caja/administración.
    if p_order_source = 'caja' and not public.can_operate_session(v_session_id) then
      raise exception 'Esa mesa la atiende otro mesero';
    end if;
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
$fn$;

revoke all on function public.create_order(
  text, smallint, text, text, text, text, numeric, public.payment_method, text, text, jsonb
) from public;
grant execute on function public.create_order(
  text, smallint, text, text, text, text, numeric, public.payment_method, text, text, jsonb
) to anon, authenticated;

-- Políticas: leer el salón completo, escribir solo lo propio.
-- Los RPC anteriores son `security definer`, así que siguen funcionando aunque
-- el rol autenticado no tenga escritura directa sobre estas tablas.

-- Mesas: el panel nunca escribe `restaurant_tables` a mano; lo hace el RPC.
drop policy if exists staff_manage_tables on public.restaurant_tables;
drop policy if exists staff_read_tables on public.restaurant_tables;
create policy staff_read_tables on public.restaurant_tables
for select using (public.is_staff());
create policy staff_write_tables on public.restaurant_tables
for all using (public.has_role(array['admin', 'cajero']::public.user_role[]))
with check (public.has_role(array['admin', 'cajero']::public.user_role[]));

-- Sesiones: cada mesero administra las que abrió.
drop policy if exists staff_manage_sessions on public.table_sessions;
drop policy if exists staff_read_sessions on public.table_sessions;
create policy staff_read_sessions on public.table_sessions
for select using (public.is_staff());
create policy staff_insert_sessions on public.table_sessions
for insert with check (public.has_role(array['admin', 'cajero']::public.user_role[]));
create policy staff_update_sessions on public.table_sessions
for update
using (
  public.has_role(array['admin', 'cajero']::public.user_role[])
  or opened_by = auth.uid()
)
with check (
  public.has_role(array['admin', 'cajero']::public.user_role[])
  or opened_by = auth.uid()
);
create policy admin_delete_sessions on public.table_sessions
for delete using (public.has_role(array['admin']::public.user_role[]));

-- Comandas: cocina mueve la operación; el mesero solo las de sus mesas o las
-- que él levantó. Caja cobra cualquiera.
drop policy if exists staff_manage_orders on public.orders;
drop policy if exists staff_read_orders on public.orders;
create policy staff_read_orders on public.orders
for select using (public.is_staff());
create policy staff_insert_orders on public.orders
for insert with check (public.is_staff());
create policy staff_update_orders on public.orders
for update
using (
  public.has_role(array['admin', 'cajero', 'cocina']::public.user_role[])
  or (session_id is not null and public.can_operate_session(session_id))
  or created_by = auth.uid()
)
with check (
  public.has_role(array['admin', 'cajero', 'cocina']::public.user_role[])
  or (session_id is not null and public.can_operate_session(session_id))
  or created_by = auth.uid()
);
create policy admin_delete_orders on public.orders
for delete using (public.has_role(array['admin']::public.user_role[]));

-- Partidas: se escriben desde el RPC create_order o desde caja/cocina.
drop policy if exists staff_manage_order_items on public.order_items;
drop policy if exists staff_read_order_items on public.order_items;
create policy staff_read_order_items on public.order_items
for select using (public.is_staff());
create policy staff_write_order_items on public.order_items
for insert with check (public.has_role(array['admin', 'cajero', 'cocina']::public.user_role[]));
create policy staff_update_order_items on public.order_items
for update
using (public.has_role(array['admin', 'cajero', 'cocina']::public.user_role[]))
with check (public.has_role(array['admin', 'cajero', 'cocina']::public.user_role[]));
create policy admin_delete_order_items on public.order_items
for delete using (public.has_role(array['admin']::public.user_role[]));
