create or replace function public.get_public_table_account(p_table_number smallint)
returns table (
  table_number smallint,
  total numeric(10, 2)
)
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select
    t.number,
    coalesce(sum(o.total), 0)::numeric(10, 2)
  from public.restaurant_tables t
  join public.table_sessions s
    on s.table_id = t.id and s.status = 'activa'
  left join public.orders o
    on o.session_id = s.id and o.status <> 'cancelada'
  where p_table_number between 1 and 50
    and t.number = p_table_number
  group by t.number, s.id;
$$;

revoke all on function public.get_public_table_account(smallint) from public;
grant execute on function public.get_public_table_account(smallint) to anon, authenticated;
