-- Serializes opening/closing a table and keeps its status and session in sync.
create or replace function public.set_table_open(p_number smallint, p_open boolean)
returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare v_table_id uuid;
begin
  if not public.is_staff() then raise exception 'Acceso no autorizado'; end if;
  select id into v_table_id from public.restaurant_tables where number = p_number for update;
  if v_table_id is null then raise exception 'Mesa no encontrada'; end if;
  if p_open then
    if exists(select 1 from public.table_sessions where table_id = v_table_id and status = 'activa') then
      raise exception 'La mesa ya está abierta';
    end if;
    insert into public.table_sessions(table_id, opened_by) values (v_table_id, auth.uid());
    update public.restaurant_tables set status = 'abierta', opened_at = now(), closed_at = null where id = v_table_id;
  else
    if not exists(select 1 from public.table_sessions where table_id = v_table_id and status = 'activa') then
      raise exception 'La mesa ya está cerrada';
    end if;
    update public.table_sessions set status = 'cerrada', closed_at = now(), closed_by = auth.uid()
      where table_id = v_table_id and status = 'activa';
    update public.restaurant_tables set status = 'cerrada', closed_at = now() where id = v_table_id;
  end if;
end;
$$;
revoke all on function public.set_table_open(smallint, boolean) from public, anon;
grant execute on function public.set_table_open(smallint, boolean) to authenticated;
