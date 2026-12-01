-- El cobro es de caja: el mesero no registra pagos.
--
-- La migración 013 dejó al mesero escribir las comandas de sus mesas, y
-- `payment_status`, `payment_method` y los importes son columnas normales: por
-- la API un mesero podía marcar una comanda como pagada, poner el total en cero
-- y cerrar la mesa sin pasar por caja. `create_order` también aceptaba
-- `p_payment_status = 'pagado'` de cualquier perfil activo.
--
-- La regla queda así, en el panel y en la base:
--   * admin y caja registran el cobro y cierran la mesa;
--   * el mesero levanta comandas, las marca entregadas y cierra una mesa que
--     ya está cobrada o que no tiene consumo;
--   * cocina sigue moviendo estados, pero no toca dinero.
--
-- Se aplica sin tocar datos: solo una función de apoyo y un trigger. El trigger
-- cubre el UPDATE directo del panel y cualquier RPC que escriba esas columnas.

-- ¿El usuario en sesión puede registrar el cobro de una comanda?
create or replace function public.can_register_payment()
returns boolean
language sql
stable
security definer
set search_path = public
as $fn$
  select public.has_role(array['admin', 'cajero']::public.user_role[]);
$fn$;

revoke all on function public.can_register_payment() from public;
grant execute on function public.can_register_payment() to authenticated;

-- Candado del dinero. `auth.uid()` nulo deja pasar a las tareas de servicio
-- (SQL Editor, `service_role` y migraciones), donde RLS tampoco aplica.
create or replace function public.guard_order_payment()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $fn$
begin
  if auth.uid() is null or public.can_register_payment() then
    return new;
  end if;

  if tg_op = 'INSERT' then
    if new.payment_status = 'pagado' then
      raise exception 'Solo caja o administración registra el cobro';
    end if;
    return new;
  end if;

  if new.payment_status is distinct from old.payment_status
    or new.payment_method is distinct from old.payment_method
    or new.subtotal is distinct from old.subtotal
    or new.tip is distinct from old.tip
    or new.total is distinct from old.total then
    raise exception 'Solo caja o administración registra el cobro';
  end if;

  return new;
end;
$fn$;

drop trigger if exists orders_guard_payment on public.orders;
create trigger orders_guard_payment
before insert or update of payment_status, payment_method, subtotal, tip, total
on public.orders
for each row execute function public.guard_order_payment();
