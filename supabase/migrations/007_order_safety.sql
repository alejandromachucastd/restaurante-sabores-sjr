create or replace function public.prevent_orders_for_closed_table()
returns trigger
language plpgsql
set search_path = public, pg_temp
as $$
declare
  v_session_status text;
  v_phone_digits integer;
  v_phone_changed boolean;
begin
  if new.session_id is not null then
    if tg_op = 'UPDATE' and new.status in ('entregada', 'cancelada') then
      return new;
    end if;

    select status
    into v_session_status
    from public.table_sessions
    where id = new.session_id
    for update;

    if v_session_status is distinct from 'activa' then
      raise exception 'No se puede registrar o reactivar un pedido de una mesa cerrada';
    end if;
  end if;

  if tg_op = 'INSERT' then
    v_phone_changed := true;
  else
    v_phone_changed :=
      new.customer_phone is distinct from old.customer_phone
      or new.order_type is distinct from old.order_type;
  end if;

  if v_phone_changed and new.order_type in ('llevar', 'domicilio') then
    v_phone_digits := length(regexp_replace(coalesce(new.customer_phone, ''), '[^0-9]', '', 'g'));
    if v_phone_digits not between 7 and 15 then
      raise exception 'El teléfono debe contener entre 7 y 15 dígitos';
    end if;
  end if;

  return new;
end;
$$;

drop trigger if exists orders_session_and_phone_safety on public.orders;
create trigger orders_session_and_phone_safety
before insert or update of session_id, status, order_type, customer_phone on public.orders
for each row
execute function public.prevent_orders_for_closed_table();

create or replace function public.set_table_open(p_number smallint, p_open boolean)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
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
$$;

revoke all on function public.set_table_open(smallint, boolean) from public, anon;
grant execute on function public.set_table_open(smallint, boolean) to authenticated;
