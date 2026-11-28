-- Preview only: transaction is explicitly rolled back.
-- Replace the final ROLLBACK with COMMIT solely in the certified release procedure
-- after official client publication and reward-cap integration tests.
-- Never run a partial activation: the metadata and per-account version must agree.
begin;
lock table public.gamificacion in share row exclusive mode;
lock table public.goxion_push_campaigns in share row exclusive mode;
do $$
declare
  v_id constant text := 'notificaciones-nov2026';
  v_start timestamptz := statement_timestamp();
  v_targets integer;
  v_updated integer;
begin
  if exists(select 1 from public.goxion_push_campaigns where id=v_id) then
    raise exception 'La campaña ya existe; no reiniciar sus 30 días';
  end if;
  if exists(select 1 from public.gamificacion where misiones_activas=true) then
    raise exception 'Quedan rondas activas; revisar antes de reemplazar';
  end if;
  select count(*) into v_targets from public.clientes c
  where lower(coalesce(c.estado,''))<>'suspendido';
  if v_targets=0 or v_targets<>(select count(*) from public.clientes c join public.gamificacion g on g.cliente_id=c.id where lower(coalesce(c.estado,''))<>'suspendido') then
    raise exception 'La lista de clientes y gamificacion no coincide';
  end if;
  -- 35 is a proposal for dry run only; not yet a published commercial term.
  insert into public.goxion_push_campaigns(id,starts_at,ends_at,discount_pct,discount_cap_mxn)
  values(v_id,v_start,v_start+interval '30 days',20,35);
  with assigned as (
    update public.gamificacion g
    set misiones_activas=true,descuento=20,
        tareas=E'Activa tus avisos [PUSH_PILOTO_ACTIVAR]\nComparte tu experiencia [PUSH_PILOTO_FEEDBACK]',
        misiones_version=greatest(1,g.misiones_version)+1,
        cupon_ciclo=greatest(1,g.cupon_ciclo)+1,
        cupon_reclamado=false,cupon_reclamado_at=null,updated_at=v_start
    from public.clientes c
    where c.id=g.cliente_id and lower(coalesce(c.estado,''))<>'suspendido'
    returning g.cliente_id,g.misiones_version,g.cupon_ciclo
  )
  insert into public.goxion_push_campaign_rounds(campaign_id,cliente_id,mission_version,coupon_cycle)
  select v_id,cliente_id,misiones_version,cupon_ciclo from assigned;
  get diagnostics v_updated=row_count;
  if v_targets<>v_updated then raise exception 'Asignacion incompleta';end if;
end $$;
select count(*) as rounds, min(c.starts_at) as starts_at,max(c.ends_at) as ends_at
from public.goxion_push_campaign_rounds r join public.goxion_push_campaigns c on c.id=r.campaign_id
where c.id='notificaciones-nov2026';
rollback;
