insert into public.menu_categories (id, name, description, sort_order, active)
values (
  'sabores-internos',
  'Productos internos',
  'Productos usados por flujos especiales de pedidos.',
  999,
  false
)
on conflict (id) do update
set active = false;

insert into public.menu_items (
  id,
  category_id,
  name,
  description,
  price,
  image,
  featured,
  available,
  tags,
  note
)
values (
  'comida-corrida',
  'sabores-internos',
  'Comida corrida',
  'Paquete diario con sopa, guiso a elegir, guarnición, agua del día y postre.',
  130,
  'assets/images/menu/comida-corrida.jpg',
  false,
  true,
  array['casa'],
  'El guiso se especifica en las notas del platillo.'
)
on conflict (id) do nothing;
