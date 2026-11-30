create extension if not exists pgcrypto;

create type public.user_role as enum ('admin', 'mesero', 'cajero');
create type public.table_status as enum ('cerrada', 'abierta');
create type public.session_status as enum ('activa', 'cerrada');
create type public.order_status as enum ('pendiente', 'en_preparacion', 'lista', 'entregada', 'cancelada');
create type public.payment_method as enum ('efectivo', 'terminal', 'otro');

create table public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  name text not null,
  role public.user_role not null default 'mesero',
  active boolean not null default true,
  created_at timestamptz not null default now()
);

create table public.restaurant_tables (
  id uuid primary key default gen_random_uuid(),
  number smallint not null unique check (number between 1 and 50),
  status public.table_status not null default 'cerrada',
  opened_at timestamptz,
  closed_at timestamptz,
  created_at timestamptz not null default now()
);

create table public.menu_categories (
  id text primary key,
  name text not null,
  description text not null default '',
  image text,
  sort_order integer not null default 0,
  active boolean not null default true,
  updated_at timestamptz not null default now()
);

create table public.menu_items (
  id text primary key,
  category_id text not null references public.menu_categories(id),
  name text not null,
  description text not null default '',
  price numeric(10, 2) not null check (price >= 0),
  image text,
  featured boolean not null default false,
  available boolean not null default true,
  tags text[] not null default '{}',
  note text,
  updated_at timestamptz not null default now()
);

create table public.table_sessions (
  id uuid primary key default gen_random_uuid(),
  table_id uuid not null references public.restaurant_tables(id),
  status public.session_status not null default 'activa',
  opened_by uuid references public.profiles(id),
  opened_at timestamptz not null default now(),
  closed_at timestamptz,
  closed_by uuid references public.profiles(id)
);

create unique index one_active_session_per_table
  on public.table_sessions(table_id) where status = 'activa';

create table public.orders (
  id uuid primary key default gen_random_uuid(),
  session_id uuid not null references public.table_sessions(id),
  status public.order_status not null default 'pendiente',
  notes text not null default '',
  subtotal numeric(10, 2) not null default 0 check (subtotal >= 0),
  tip numeric(10, 2) not null default 0 check (tip >= 0),
  total numeric(10, 2) not null default 0 check (total >= 0),
  payment_method public.payment_method,
  created_by uuid references public.profiles(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.order_items (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references public.orders(id) on delete cascade,
  menu_item_id text references public.menu_items(id) on delete set null,
  name_snapshot text not null,
  price_snapshot numeric(10, 2) not null check (price_snapshot >= 0),
  quantity integer not null check (quantity > 0),
  notes text not null default ''
);

create or replace function public.set_updated_at()
returns trigger language plpgsql as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

create trigger menu_categories_updated_at before update on public.menu_categories
for each row execute function public.set_updated_at();
create trigger menu_items_updated_at before update on public.menu_items
for each row execute function public.set_updated_at();
create trigger orders_updated_at before update on public.orders
for each row execute function public.set_updated_at();

create or replace function public.is_staff()
returns boolean language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from public.profiles
    where id = auth.uid() and active = true
  );
$$;

alter table public.menu_categories enable row level security;
alter table public.menu_items enable row level security;
alter table public.restaurant_tables enable row level security;
alter table public.table_sessions enable row level security;
alter table public.orders enable row level security;
alter table public.order_items enable row level security;
alter table public.profiles enable row level security;

create policy public_read_active_categories on public.menu_categories
for select using (active = true);
create policy public_read_available_items on public.menu_items
for select using (available = true);

create policy staff_manage_categories on public.menu_categories
for all using (public.is_staff()) with check (public.is_staff());
create policy staff_manage_items on public.menu_items
for all using (public.is_staff()) with check (public.is_staff());
create policy staff_manage_tables on public.restaurant_tables
for all using (public.is_staff()) with check (public.is_staff());
create policy staff_manage_sessions on public.table_sessions
for all using (public.is_staff()) with check (public.is_staff());
create policy staff_manage_orders on public.orders
for all using (public.is_staff()) with check (public.is_staff());
create policy staff_manage_order_items on public.order_items
for all using (public.is_staff()) with check (public.is_staff());
create policy staff_read_profiles on public.profiles
for select using (public.is_staff() or id = auth.uid());

create or replace function public.get_table_status(table_number smallint)
returns table (number smallint, status text, session_id uuid)
language sql stable security definer set search_path = public as $$
  select t.number,
    case when s.id is null then 'cerrada' else 'abierta' end as status,
    s.id as session_id
  from public.restaurant_tables t
  left join public.table_sessions s on s.table_id = t.id and s.status = 'activa'
  where t.number = table_number;
$$;

grant execute on function public.get_table_status(smallint) to anon, authenticated;

insert into public.restaurant_tables (number)
select number from generate_series(1, 6) as number
on conflict (number) do nothing;
