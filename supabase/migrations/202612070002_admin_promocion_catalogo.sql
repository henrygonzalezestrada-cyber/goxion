-- The new Admin selector delegates to the existing commercial owner.
-- Refuse a retroactive or frozen-cycle acquisition rather than mutate old charges.
create or replace function public.goxion_admin_adquirir_promocion_v1(
 p_cliente_id uuid,p_promocion_id uuid,p_periodo_inicio date,p_operation_id uuid,p_revision integer
) returns jsonb language plpgsql set search_path='' as $f$
declare c public.clientes%rowtype; p public.promociones_catalogo%rowtype;
 a public.promocion_adquisiciones%rowtype;
 hoy date:=(now() at time zone 'America/Mexico_City')::date;
begin
 if p_cliente_id is null or p_promocion_id is null or p_operation_id is null
 or p_periodo_inicio is null or p_revision is null or p_revision<1
 or p_periodo_inicio<>date_trunc('month',p_periodo_inicio)::date then
  raise exception 'PROMO_ADMIN_DATOS_INVALIDOS';
 end if;
 select * into c from public.clientes where id=p_cliente_id for update;
 if c.id is null then raise exception 'PROMO_ADMIN_CLIENTE_NO_DISPONIBLE';end if;
 select * into a from public.promocion_adquisiciones where operation_id=p_operation_id;
 if a.id is not null then
  if a.cliente_id<>p_cliente_id or a.promocion_id<>p_promocion_id
  or a.periodo_inicio<>p_periodo_inicio or a.promocion_revision_snapshot<>p_revision
  or a.origen<>'admin-servicios-v2' then raise exception 'PROMO_ADMIN_CLAVE_REUTILIZADA';end if;
  return public.goxion_adquirir_promocion(p_cliente_id,p_promocion_id,p_periodo_inicio,p_operation_id,'admin-servicios-v2');
 end if;
 if c.estado='suspendido' or coalesce(c.pago_en_revision,false)
 or exists(select 1 from public.goxion_b2_comprobantes where cliente_id=p_cliente_id and estado='reportado')
 or coalesce((public.goxion_legal_estado_acceso(p_cliente_id)->>'bloquea_operaciones')::boolean,false)
 then raise exception 'PROMO_ADMIN_CLIENTE_NO_DISPONIBLE';end if;
 if exists(select 1 from public.goxion_b2_regimen_cliente where cliente_id=p_cliente_id and activo)
 or exists(select 1 from public.goxion_b2_ciclos where cliente_id=p_cliente_id and estado='pendiente')
 then raise exception 'PROMO_ADMIN_CALENDARIO_REQUIERE_CONCILIACION';end if;
 if c.periodo_pendiente is distinct from p_periodo_inicio or p_periodo_inicio<date_trunc('month',hoy)::date
 then raise exception 'PROMO_ADMIN_PERIODO_CAMBIO';end if;
 select * into p from public.promociones_catalogo where id=p_promocion_id for share;
 if p.id is null or p.revision is distinct from p_revision then raise exception 'PROMO_ADMIN_OFERTA_CAMBIO';end if;
 if exists(select 1 from public.promocion_items pi
   where pi.promocion_id=p_promocion_id and (
    (select count(*) from public.cliente_servicios cs where cs.cliente_id=p_cliente_id and cs.activo and cs.servicio_id=pi.servicio_id)>1
    or (select count(*) from public.cliente_accesos ac join public.cliente_servicios cs on cs.id=ac.cliente_servicio_id and cs.activo
         where ac.cliente_id=p_cliente_id and ac.activo and cs.servicio_id=pi.servicio_id)>1
   )) then raise exception 'PROMO_ADMIN_ACCESOS_AMBIGUOS';end if;
 -- The canonical acquisition owns eligibility, stock, offers, period allocation and audit.
 return public.goxion_adquirir_promocion(p_cliente_id,p_promocion_id,p_periodo_inicio,p_operation_id,'admin-servicios-v2');
end $f$;
revoke all on function public.goxion_admin_adquirir_promocion_v1(uuid,uuid,date,uuid,integer) from public,anon,authenticated;
grant execute on function public.goxion_admin_adquirir_promocion_v1(uuid,uuid,date,uuid,integer) to service_role;
