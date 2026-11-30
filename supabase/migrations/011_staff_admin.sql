-- Administración de usuarios desde el panel.
--
-- - Guarda el correo visible del personal en `profiles` (lo escribe la Edge
--   Function `admin-users`).
-- - Permite escribir en `profiles` solo a administradores activos.
-- - Impide que se quede el sistema sin ningún administrador activo.
--
-- Crear cuentas en `auth.users` requiere la service_role key, por eso no se hace
-- en SQL: la Edge Function `admin-users` (supabase/functions/admin-users) valida
-- al administrador y usa la Admin API de Auth.

alter table public.profiles add column if not exists email text;

create unique index if not exists profiles_email_key
  on public.profiles (lower(email))
  where email is not null;

create or replace function public.is_admin()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.profiles
    where id = auth.uid() and active = true and role = 'admin'
  );
$$;

revoke all on function public.is_admin() from public;
grant execute on function public.is_admin() to authenticated;

drop policy if exists admin_insert_profiles on public.profiles;
create policy admin_insert_profiles on public.profiles
for insert to authenticated
with check (public.is_admin());

drop policy if exists admin_update_profiles on public.profiles;
create policy admin_update_profiles on public.profiles
for update to authenticated
using (public.is_admin())
with check (public.is_admin());

drop policy if exists admin_delete_profiles on public.profiles;
create policy admin_delete_profiles on public.profiles
for delete to authenticated
using (public.is_admin());

-- Debe quedar al menos un administrador activo para no perder el acceso al panel.
create or replace function public.guard_last_admin()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  remaining integer;
begin
  if tg_op = 'DELETE' then
    if old.role <> 'admin' or old.active = false then
      return old;
    end if;

    select count(*) into remaining
    from public.profiles
    where role = 'admin' and active = true and id <> old.id;

    if remaining = 0 then
      raise exception 'Debe quedar al menos un administrador activo';
    end if;
    return old;
  end if;

  if old.role = 'admin' and old.active = true
     and (new.role <> 'admin' or new.active = false) then
    select count(*) into remaining
    from public.profiles
    where role = 'admin' and active = true and id <> old.id;

    if remaining = 0 then
      raise exception 'Debe quedar al menos un administrador activo';
    end if;
  end if;

  return new;
end;
$$;

drop trigger if exists profiles_guard_last_admin on public.profiles;
create trigger profiles_guard_last_admin
before update or delete on public.profiles
for each row execute function public.guard_last_admin();

-- Rellena el correo de los perfiles que ya existen.
update public.profiles p
set email = u.email
from auth.users u
where p.id = u.id and p.email is null;
