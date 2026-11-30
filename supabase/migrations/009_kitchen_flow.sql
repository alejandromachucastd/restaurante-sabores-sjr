-- Flujo de servicio del salón: 21 mesas, cocina con mesero y marcas de tiempo.
-- La comanda la levanta el mesero desde el panel; cocina la ve con mesa y mesero,
-- y al marcarla 'lista' el mesero recibe el aviso en su pantalla (Realtime).

-- 1. Mesas 1–21 (el salón completo).
insert into public.restaurant_tables (number)
select n from generate_series(1, 21) as n
on conflict (number) do nothing;

-- 2. Marcas de tiempo de cocina para medir y auditar el servicio.
alter table public.orders
  add column if not exists ready_at timestamptz,
  add column if not exists delivered_at timestamptz,
  add column if not exists ready_by uuid references public.profiles(id);

create or replace function public.stamp_order_progress()
returns trigger
language plpgsql
set search_path = public, pg_temp
as $$
begin
  if new.status = 'lista' and old.status is distinct from 'lista' then
    new.ready_at := now();
    new.delivered_at := null;
    new.ready_by := auth.uid();
  elsif new.status = 'entregada' and old.status is distinct from 'entregada' then
    new.delivered_at := now();
  elsif new.status in ('pendiente', 'en_preparacion') then
    -- Reactivar una comanda reinicia el reloj de cocina.
    new.ready_at := null;
    new.delivered_at := null;
    new.ready_by := null;
  end if;
  return new;
end;
$$;

drop trigger if exists orders_stamp_progress on public.orders;
create trigger orders_stamp_progress
before update of status on public.orders
for each row
execute function public.stamp_order_progress();

-- 3. Cola de cocina: comandas vivas ordenadas por antigüedad.
create index if not exists orders_kitchen_queue_idx
  on public.orders(status, created_at)
  where status in ('pendiente', 'en_preparacion', 'lista');

-- 4. Comandas activas por sesión (pantalla de mesas y cierre).
create index if not exists orders_session_status_idx
  on public.orders(session_id, status);
