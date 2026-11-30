-- Escritura del menú solo para administración y caja.
--
-- El panel ya esconde «Menú» a meseros y cocina (`roleGuard` + NAV), pero
-- hasta ahora cualquier perfil activo podía escribir en menu_items y
-- menu_categories llamando la API de Supabase directamente: las políticas
-- `staff_manage_*` solo pedían `is_staff()`. Aquí se separa la lectura (todo
-- el personal, para que las comandas sigan mostrando nombres y precios de
-- platillos aunque estén agotados) de la escritura (admin y caja).
--
-- Mesas, sesiones, comandas y partidas quedan igual: mesero y cocina operan
-- sobre ellas. `profiles` ya está limitado a admin en 011_staff_admin.sql.

create or replace function public.has_role(allowed public.user_role[])
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.profiles p
    where p.id = auth.uid() and p.active = true and p.role = any(allowed)
  );
$$;

revoke all on function public.has_role(public.user_role[]) from public;
grant execute on function public.has_role(public.user_role[]) to authenticated;

-- Lectura: todo el personal ve el menú completo (disponible o no).
drop policy if exists staff_manage_categories on public.menu_categories;
drop policy if exists staff_manage_items on public.menu_items;

create policy staff_read_categories on public.menu_categories
for select to authenticated
using (public.is_staff());

create policy staff_read_items on public.menu_items
for select to authenticated
using (public.is_staff());

-- Escritura: solo admin y caja.
create policy menu_insert_categories on public.menu_categories
for insert to authenticated
with check (public.has_role(array['admin', 'cajero']::public.user_role[]));

create policy menu_update_categories on public.menu_categories
for update to authenticated
using (public.has_role(array['admin', 'cajero']::public.user_role[]))
with check (public.has_role(array['admin', 'cajero']::public.user_role[]));

create policy menu_delete_categories on public.menu_categories
for delete to authenticated
using (public.has_role(array['admin', 'cajero']::public.user_role[]));

create policy menu_insert_items on public.menu_items
for insert to authenticated
with check (public.has_role(array['admin', 'cajero']::public.user_role[]));

create policy menu_update_items on public.menu_items
for update to authenticated
using (public.has_role(array['admin', 'cajero']::public.user_role[]))
with check (public.has_role(array['admin', 'cajero']::public.user_role[]));

create policy menu_delete_items on public.menu_items
for delete to authenticated
using (public.has_role(array['admin', 'cajero']::public.user_role[]));
