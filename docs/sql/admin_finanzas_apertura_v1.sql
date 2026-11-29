-- K6.6 · apertura contable: 15/12/2026 inclusive en America/Mexico_City.
-- No modifica recibos, acreditaciones, saldos, obligaciones, estados ni misiones.
-- Instalar después de K6.5 y conservar las fuentes canónicas del flujo.
create or replace function public.goxion_finanzas_fecha_apertura_v1()
returns date language sql immutable set search_path='' as $fn$ select date '2026-12-15' $fn$;
revoke all on function public.goxion_finanzas_fecha_apertura_v1() from public,anon,authenticated;
grant execute on function public.goxion_finanzas_fecha_apertura_v1() to service_role;

CREATE OR REPLACE FUNCTION public.goxion_finanzas_resumen_v1(p_mes date)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare hi date; lo date; apertura date:=public.goxion_finanzas_fecha_apertura_v1(); hoy date:=(now() at time zone 'America/Mexico_City')::date; ing bigint;
 mora bigint; eg bigint; inc bigint; costo numeric; previsto numeric; pend bigint:=0; venc bigint:=0; omit int:=0;
 c record; q jsonb; j jsonb; plataformas jsonb; movimientos jsonb;
begin
 if p_mes is null or p_mes<>date_trunc('month',p_mes)::date then raise exception 'FIN_MES_INVALIDO';end if;
 hi:=(p_mes+interval '1 month')::date;
 lo:=greatest(p_mes,apertura);
 with ext as (
  select e.fecha_pago,e.cliente_id,(x->>'operation_id')::uuid operation_id,
  e.resultado,e.operation_id as externo_id
  from public.goxion_admin_pagos_externos_v1 e cross join lateral jsonb_array_elements(e.resultado->'operaciones') x
 ), flujo as (
  select o.cliente_id,coalesce(e.fecha_pago,o.fecha_snapshot) fecha,o.monto_centavos monto
  from goxion_motor.operaciones_contables_v1 o left join ext e on e.operation_id=o.operation_id
  union all
  select b.cliente_id,b.fecha_aprobacion,b.monto_centavos from public.goxion_b2_abonos_aprobados b
  where not exists(select 1 from goxion_motor.operaciones_contables_v1 o where o.operation_id=b.operation_id)
  union all
  select p.cliente_id,p.fecha_pago,round(p.monto_pagado*100)::bigint from public.pagos_parciales p
  where p.monto_pagado>0 and not exists(select 1 from goxion_motor.operaciones_contables_v1 o where o.operation_id=p.operation_id)
  union all
  select p.cliente_id,p.fecha,round(p.monto*100)::bigint from public.pagos p where p.estado='pagado' and p.monto>0
  and not exists(select 1 from goxion_motor.operaciones_contables_v1 o where o.cliente_id=p.cliente_id and o.periodo=public.goxion_periodo_pago_canonico(p.periodo) and o.saldo_resultante_centavos=0)
  and not exists(select 1 from public.goxion_b2_abonos_aprobados b join public.goxion_b2_cargos ca on ca.id=b.cargo_id
        where b.cliente_id=p.cliente_id and ca.periodo=public.goxion_periodo_pago_canonico(p.periodo))
 )
 select coalesce(sum(f.monto),0)::bigint into ing from flujo f
 where f.fecha>=lo and f.fecha<hi and not exists(select 1 from public.goxion_finanzas_exclusiones_v1 e where e.cliente_id=f.cliente_id);
 -- B2 aporta mora imputada exacta. Mensual solo cuando está identificada
 -- por la nueva atestación de Admin; no estimar la mora histórica.
 with moras as (
 select b.cliente_id,coalesce((select e.fecha_pago from public.goxion_admin_pagos_externos_v1 e where exists(select 1 from jsonb_array_elements(e.resultado->'operaciones') a where a->>'operation_id'=b.operation_id::text)),b.fecha_aprobacion) fecha,
   b.aplicado_mora_centavos::bigint monto from public.goxion_b2_abonos_aprobados b
 union all
 select e.cliente_id,e.fecha_pago,(e.resultado->>'mora_centavos')::bigint from public.goxion_admin_pagos_externos_v1 e
 where not exists(select 1 from jsonb_array_elements(e.resultado->'operaciones') a join public.goxion_b2_abonos_aprobados b on b.operation_id=(a->>'operation_id')::uuid)
 )
 select coalesce(sum(m.monto),0)::bigint into mora from moras m where m.fecha>=lo and m.fecha<hi
 and not exists(select 1 from public.goxion_finanzas_exclusiones_v1 e where e.cliente_id=m.cliente_id);
 select coalesce(sum(m.monto_centavos) filter(where tipo='egreso'),0)::bigint,coalesce(sum(m.monto_centavos) filter(where tipo='incobrable'),0)::bigint
 into eg,inc from public.goxion_finanzas_movimientos_v1 m where fecha>=lo and fecha<hi
 and not exists(select 1 from public.goxion_finanzas_exclusiones_v1 e where e.cliente_id=m.cliente_id);
 select coalesce(sum(s.costo*s.cuentas),0) into costo from public.servicios s;
 select coalesce(sum(cs.monto),0) into previsto from public.cliente_servicios cs join public.clientes cl on cl.id=cs.cliente_id
 where cs.activo and cl.estado<>'suspendido' and not exists(select 1 from public.goxion_finanzas_exclusiones_v1 e where e.cliente_id=cl.id);
 for c in select id from public.clientes cl where estado<>'suspendido' and not exists(select 1 from public.goxion_finanzas_exclusiones_v1 e where e.cliente_id=cl.id)
 loop
  begin
   q:=goxion_motor.cotizar_obligaciones_v1(c.id,hoy);
   if q->>'ok' is distinct from 'true' then omit:=omit+1; continue;end if;
   for j in select value from jsonb_array_elements(q->'obligaciones') loop
    if (j->>'liquidado')::boolean=false then
     pend:=pend+greatest(0,(j->>'saldo_pendiente_centavos')::bigint);
     if (j->>'vencimiento')::date<hoy then venc:=venc+greatest(0,(j->>'saldo_pendiente_centavos')::bigint);end if;
    end if;
   end loop;
  exception when others then omit:=omit+1;
  end;
 end loop;
 select coalesce(jsonb_agg(jsonb_build_object('id',s.id,'nombre',s.nombre,'cuentas',s.cuentas,'costo_mensual_mxn',s.costo,'costo_total_mxn',s.costo*s.cuentas,
 'moneda',f.moneda,'importe_original',f.importe_original,'periodicidad_meses',f.periodicidad_meses,'vencimiento',f.vencimiento,'vencimiento_confirmado',f.vencimiento_confirmado,
 'tipo_cambio_mxn',f.tipo_cambio_mxn,'tipo_cambio_fecha',f.tipo_cambio_fecha,'mercado_mensual_mxn',f.mercado_mensual_mxn,'mercado_plan',f.mercado_plan,'mercado_fuente',f.mercado_fuente,'mercado_revisado',f.mercado_revisado) order by s.nombre),'[]') into plataformas
 from public.servicios s left join public.goxion_finanzas_costos_v1 f on f.servicio_id=s.id;
 select coalesce(jsonb_agg(to_jsonb(m) order by m.fecha desc,m.creado_en desc),'[]') into movimientos from (select operation_id,tipo,fecha,servicio_id,cliente_id,monto_centavos,concepto,creado_en from public.goxion_finanzas_movimientos_v1 mov where fecha>=lo and fecha<hi and not exists(select 1 from public.goxion_finanzas_exclusiones_v1 e where e.cliente_id=mov.cliente_id) order by fecha desc,creado_en desc limit 100) m;
 return jsonb_build_object('ok',true,'mes',p_mes,'fecha_snapshot',hoy,
 'fecha_apertura_contable',apertura,'inicio_caja',case when lo<hi then lo end,
 'estado_caja',case when hi<=apertura then 'fuera_del_historial' when hoy<apertura then 'programada' else 'activa' end,'ingresos_registrados_centavos',ing,'egresos_registrados_centavos',eg,
 'flujo_registrado_centavos',ing-eg,'mora_identificada_centavos',mora,'incobrables_registrados_centavos',inc,
 'saldo_actual_centavos',pend,'saldo_vencido_actual_centavos',venc,'clientes_no_cotizados',omit,
 'ingreso_mensual_proyectado_mxn',previsto,'costo_mensual_proyectado_mxn',costo,
 'margen_bruto_proyectado_mxn',previsto-costo,'plataformas',plataformas,'movimientos',movimientos);
end $function$;

CREATE OR REPLACE FUNCTION public.goxion_finanzas_resumen_divisas_v1(p_mes date)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare base jsonb; fx jsonb; items jsonb; costo numeric; costo_base numeric;
 ingreso_asignado numeric; sin_asignar numeric; sin_costos integer;
begin
 base:=public.goxion_finanzas_resumen_v1(p_mes);
 fx:=public.goxion_finanzas_leer_divisas_v1();
 with contratos as (
   select cs.servicio_id,count(*) as contratos,sum(cs.monto) as ingreso
   from public.cliente_servicios cs join public.clientes cl on cl.id=cs.cliente_id
   where cs.activo and cl.estado<>'suspendido'
    and not exists(select 1 from public.goxion_finanzas_exclusiones_v1 e where e.cliente_id=cl.id)
   group by cs.servicio_id
 ), accesos as (
   select a.servicio_id,count(*) filter(where e.cliente_id is null and cl.estado<>'suspendido') as comerciales,
     count(*) filter(where e.cliente_id is not null) as pruebas
   from public.cliente_accesos a join public.clientes cl on cl.id=a.cliente_id
   join public.cliente_servicios cs on cs.id=a.cliente_servicio_id and cs.activo
   left join public.goxion_finanzas_exclusiones_v1 e on e.cliente_id=cl.id
   where a.activo group by a.servicio_id
 ), calculos as (
   select p,s.cuentas,s.limite,p->>'nombre' nombre,
     f.servicio_id is not null configurado,f.moneda,d.tipo_cambio_mxn tasa,d.fecha_fuente,d.fuente,
     case when f.servicio_id is not null then round(f.importe_original*f.tipo_cambio_mxn/f.periodicidad_meses,2) end mensual_base,
     case when f.servicio_id is not null then round(f.importe_original*coalesce(d.tipo_cambio_mxn,f.tipo_cambio_mxn)/f.periodicidad_meses,2) end mensual,
     coalesce(c.contratos,0) contratos, coalesce(c.ingreso,0) ingreso,
     coalesce(a.comerciales,0) accesos,coalesce(a.pruebas,0) accesos_prueba,
     (select count(*) from public.servicio_cuentas sc where sc.servicio_id=s.id and sc.activo) inventario_registrado
   from jsonb_array_elements(base->'plataformas') p
   join public.servicios s on s.id=(p->>'id')::uuid
   left join public.goxion_finanzas_costos_v1 f on f.servicio_id=s.id
   left join public.goxion_finanzas_divisas_v1 d on d.moneda=f.moneda
   left join contratos c on c.servicio_id=s.id
   left join accesos a on a.servicio_id=s.id
 ), filas as (
   select *, (not configurado and (cuentas>0 or contratos>0 or accesos>0)) as costo_pendiente,
     case when configurado then mensual*cuentas when cuentas=0 and contratos=0 and accesos=0 then 0 end total,
     case when configurado then mensual_base*cuentas when cuentas=0 and contratos=0 and accesos=0 then 0 end total_base
   from calculos
 )
 select coalesce(jsonb_agg(p||jsonb_build_object(
   'costo_configurado',configurado,'costo_pendiente',costo_pendiente,
   'costo_mensual_base_mxn',mensual_base,'costo_mensual_mxn',mensual,
   'costo_total_mxn',total,'tipo_cambio_referencia_mxn',tasa,
   'tipo_cambio_referencia_fecha',fecha_fuente,'tipo_cambio_referencia_fuente',fuente,
   'ingreso_asignado_mxn',ingreso,'contratos_comerciales',contratos,
   'accesos_comerciales',accesos,'accesos_prueba',accesos_prueba,
   'cuentas_inventario_registrado',inventario_registrado,'capacidad_configurada',greatest(0,cuentas*limite),
   'margen_bruto_asignado_mxn',case when total is not null then ingreso-total end
 ) order by nombre),'[]'::jsonb),coalesce(sum(total),0),coalesce(sum(total_base),0),
 coalesce(sum(ingreso),0),count(*) filter(where costo_pendiente)
 into items,costo,costo_base,ingreso_asignado,sin_costos from filas;
 sin_asignar:=(base->>'ingreso_mensual_proyectado_mxn')::numeric-ingreso_asignado;
 return base||jsonb_build_object('plataformas',items,'divisas',fx->'tasas',
   'costo_mensual_base_proyectado_mxn',costo_base,
   'costo_mensual_proyectado_mxn',costo,'costos_sin_configurar',sin_costos,
   'ingreso_asignado_mxn',ingreso_asignado,'ingreso_sin_asignar_mxn',sin_asignar,
   'proyeccion_costos_incompleta',sin_costos>0,
   'clientes_periodo_cubierto',(select count(distinct pg.cliente_id) from public.pagos pg
     where pg.estado='pagado' and public.goxion_periodo_pago_canonico(pg.periodo)=p_mes
       and not exists(select 1 from public.goxion_finanzas_exclusiones_v1 e where e.cliente_id=pg.cliente_id)),
   'clientes_excluidos',(select count(*) from public.goxion_finanzas_exclusiones_v1),
   'egresos_registrados_count',(select count(*) from public.goxion_finanzas_movimientos_v1 mv
     where mv.tipo='egreso' and mv.fecha>=greatest(p_mes,public.goxion_finanzas_fecha_apertura_v1()) and mv.fecha<p_mes+interval '1 month'
       and not exists(select 1 from public.goxion_finanzas_exclusiones_v1 e where e.cliente_id=mv.cliente_id)),
   'margen_bruto_proyectado_mxn',(base->>'ingreso_mensual_proyectado_mxn')::numeric-costo);
end $function$;

CREATE OR REPLACE FUNCTION public.goxion_finanzas_registrar_movimiento_v1(p_operation_id uuid, p_tipo text, p_fecha date, p_servicio_id uuid, p_cliente_id uuid, p_monto_centavos bigint, p_concepto text, p_confirmado boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare previo record; v_concepto text:=btrim(coalesce(p_concepto,''));
begin
 if p_confirmado is distinct from true or p_operation_id is null or p_fecha is null or p_fecha>(now() at time zone 'America/Mexico_City')::date
   or p_tipo not in ('egreso','incobrable') or p_monto_centavos is null or p_monto_centavos not between 1 and 1000000000
   or length(v_concepto) not between 3 and 240 or (p_tipo='egreso' and p_cliente_id is not null)
   or (p_tipo='incobrable' and (p_cliente_id is null or p_servicio_id is not null))
 then raise exception 'FIN_MOVIMIENTO_INVALIDO';end if;
 if p_fecha<public.goxion_finanzas_fecha_apertura_v1() then raise exception 'FIN_FECHA_ANTERIOR_APERTURA';end if;
 insert into public.goxion_finanzas_movimientos_v1(operation_id,tipo,fecha,servicio_id,cliente_id,monto_centavos,concepto)
 values(p_operation_id,p_tipo,p_fecha,p_servicio_id,p_cliente_id,p_monto_centavos,v_concepto) on conflict(operation_id) do nothing;
 select * into previo from public.goxion_finanzas_movimientos_v1 where operation_id=p_operation_id;
 if previo.tipo is distinct from p_tipo or previo.fecha is distinct from p_fecha or previo.servicio_id is distinct from p_servicio_id
   or previo.cliente_id is distinct from p_cliente_id or previo.monto_centavos is distinct from p_monto_centavos or previo.concepto is distinct from v_concepto
 then raise exception 'FIN_CLAVE_REUTILIZADA';end if;
 return jsonb_build_object('ok',true,'operation_id',p_operation_id);
end $function$;

-- CREATE OR REPLACE conserva ACL; reforzar acceso exclusivo de servidor.
revoke all on function public.goxion_finanzas_resumen_v1(date),public.goxion_finanzas_resumen_divisas_v1(date),public.goxion_finanzas_registrar_movimiento_v1(uuid,text,date,uuid,uuid,bigint,text,boolean) from public,anon,authenticated;
grant execute on function public.goxion_finanzas_resumen_v1(date),public.goxion_finanzas_resumen_divisas_v1(date),public.goxion_finanzas_registrar_movimiento_v1(uuid,text,date,uuid,uuid,bigint,text,boolean) to service_role;
