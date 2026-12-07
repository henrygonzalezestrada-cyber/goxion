-- CANDIDATE / DO NOT DEPLOY ALONE: diagnosis for independent renewal periods.
-- No mutation, no inferred collectible balance, no change to the canonical writer.
-- The result is an input to the future transactional materializer, not a quote.
create or replace function public.goxion_b2_renovaciones_independientes_preflight_v1(
 p_cliente_id uuid, p_hoy date default (now() at time zone 'America/Mexico_City')::date
) returns jsonb
language plpgsql stable security definer set search_path = '' as $fn$
declare
 v_cliente record;
 v_cargos jsonb;
 v_cotizacion jsonb;
 v_periodo date;
 v_siguiente date;
 v_ciclo uuid;
 v_cotizacion_total bigint;
 v_cotizacion_vencida bigint;
begin
 if p_cliente_id is null or p_hoy is null then
  raise exception 'RENOVACION_B2_DATOS_INVALIDOS';
 end if;
 select id,periodo_pendiente,estado into v_cliente from public.clientes where id=p_cliente_id;
 if not found or v_cliente.estado='suspendido' or v_cliente.periodo_pendiente is null then
  return jsonb_build_object('ok',false,'codigo','CUENTA_NO_ELEGIBLE','solo_lectura',true,'cobrable',false);
 end if;
 v_periodo:=v_cliente.periodo_pendiente;
 v_siguiente:=(v_periodo+interval '1 month')::date;
 select c.id into v_ciclo from public.goxion_b2_ciclos c
 join public.goxion_b2_regimen_cliente r on r.cliente_id=c.cliente_id and r.activo
 where c.cliente_id=p_cliente_id and c.periodo=v_periodo and c.estado='pendiente';
 if not found then
  return jsonb_build_object('ok',false,'codigo','SIN_CICLO_B2_PENDIENTE','solo_lectura',true,'cobrable',false);
 end if;
 -- No convertir cargos históricos pendientes huérfanos en renovaciones válidas.
 if exists(select 1 from public.goxion_b2_cargos b where b.cliente_id=p_cliente_id
     and b.periodo<v_periodo and not b.liquidado) then
  return jsonb_build_object('ok',false,'codigo','B2_HISTORICO_PENDIENTE','solo_lectura',true,'cobrable',false);
 end if;
 -- Read existing authoritative ledger-derived quote; never reproduce mora math.
 v_cotizacion:=goxion_motor.cotizar_obligaciones_v1(p_cliente_id,p_hoy);
 if v_cotizacion->>'ok' is distinct from 'true' then
  return jsonb_build_object('ok',false,'codigo','B2_COTIZACION_NO_CONCILIADA','solo_lectura',true,'cobrable',false);
 end if;
 v_cotizacion_total:=(v_cotizacion->>'total_pendiente_centavos')::bigint;
 select coalesce(sum((x->>'saldo_pendiente_centavos')::bigint),0) into v_cotizacion_vencida
 from jsonb_array_elements(v_cotizacion->'obligaciones') x
 where not (x->>'liquidado')::boolean and coalesce(
  case when x->>'prorroga_estado'='aprobada' then (x->>'fecha_pactada')::date end,
  (x->>'vencimiento')::date)<=p_hoy;
 -- An eligible renewal depends on the paid obligation of THAT access,
 -- not the global account. The recurring date respects the contractual anchor.
 -- Future obligations already created, inactive/cancelled contracts, ambiguous
 -- calendars or outstanding balances on the predecessor never qualify.
 with candidatos as (
  select b.id cargo_anterior_id,b.cliente_acceso_id,b.cliente_servicio_id,
   b.fecha_vencimiento vencimiento_anterior,cal.revision calendario_revision,
   cal.precio_centavos precio_base_centavos,
   public.goxion_b2_proxima_renovacion(b.fecha_vencimiento,cal.dia_corte) vence
  from public.goxion_b2_cargos b
  join public.cliente_accesos a on a.id=b.cliente_acceso_id and a.activo
   and a.cliente_id=p_cliente_id and a.cliente_servicio_id=b.cliente_servicio_id
  join public.cliente_servicios s on s.id=b.cliente_servicio_id and s.activo and s.cliente_id=p_cliente_id
  join public.goxion_calendario_accesos cal on cal.cliente_acceso_id=a.id
   and cal.cliente_servicio_id=s.id and cal.cliente_id=p_cliente_id
   and cal.estado='verificado' and cal.revision>0 and cal.precio_centavos>0
   and cal.dia_corte between 1 and 31
  where b.cliente_id=p_cliente_id and b.ciclo_id=v_ciclo and b.periodo=v_periodo
   and b.liquidado and b.principal_pendiente_centavos=0 and b.mora_pendiente_centavos=0
   and cal.cobertura_hasta=b.fecha_vencimiento
   -- Metadata-only reconfirmations increment revision; the active-cycle
   -- freeze trigger protects the financial fields. Reconcile all of them.
   and cal.revision>=b.calendario_revision and cal.precio_centavos=b.base_centavos
   and extract(day from b.fecha_vencimiento)::int=least(cal.dia_corte,
     extract(day from (date_trunc('month',b.fecha_vencimiento)+interval '1 month - 1 day'))::int)
   and not exists(select 1 from public.goxion_b2_cargos n
    where n.cliente_id=p_cliente_id and n.cliente_acceso_id=b.cliente_acceso_id and n.periodo=v_siguiente)
 )
 select coalesce(jsonb_agg(to_jsonb(c) order by c.vence,c.cliente_acceso_id),'[]'::jsonb)
 into v_cargos from candidatos c where c.vence>=v_siguiente
 and c.vence<(v_siguiente+interval '1 month')::date and c.vence<=p_hoy
 and v_cotizacion_total>0;
 return jsonb_build_object('ok',true,'codigo','RENOVACIONES_B2_PREFLIGHT',
  'solo_lectura',true,'cobrable',false,'periodo_pendiente',v_periodo,
  'periodo_siguiente',v_siguiente,'fecha_calculo',p_hoy,
  'saldo_periodo_centavos',v_cotizacion_total,'saldo_exigible_periodo_centavos',v_cotizacion_vencida,
  'renovaciones_pendientes_preparacion',v_cargos);
end $fn$;
revoke all on function public.goxion_b2_renovaciones_independientes_preflight_v1(uuid,date) from public,anon,authenticated;
grant execute on function public.goxion_b2_renovaciones_independientes_preflight_v1(uuid,date) to service_role;
