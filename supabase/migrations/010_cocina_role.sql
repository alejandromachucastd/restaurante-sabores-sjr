-- Rol de cocina: el cocinero entra al panel solo para la pantalla de cocina.
-- Se ejecuta aparte porque ALTER TYPE ... ADD VALUE no puede ir en la misma
-- transacción que su uso.
alter type public.user_role add value if not exists 'cocina';
