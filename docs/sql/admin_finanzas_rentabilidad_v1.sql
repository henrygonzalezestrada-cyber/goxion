-- K6.4/K6.5: los costos de adquisición son privados; nunca se escriben al catálogo.
-- Aplicar después de admin_finanzas_divisas_v1.sql. No cambia los pagos ni tarifas.
create or replace function public.goxion_finanzas_configurar_costo_v1(
 p_servicio_id uuid, p_moneda text,p_importe_original numeric,p_periodicidad_meses integer,
 p_tipo_cambio_mxn numeric,p_tipo_cambio_fecha date,p_vencimiento date,p_vencimiento_confirmado boolean,
 p_mercado_mensual_mxn numeric,p_mercado_plan text,p_mercado_fuente text,p_mercado_revisado date,p_confirmado boolean
) returns jsonb language plpgsql set search_path='' as $fn$
declare normalizado numeric; hoy date:=(now() at time zone 'America/Mexico_City')::date;
begin
 if p_confirmado is distinct from true or p_servicio_id is null or p_moneda not in ('MXN','TRY','INR','ARS')
   or p_importe_original is null or p_importe_original<0 or p_importe_original>10000000
   or p_periodicidad_meses not in (1,12) or p_tipo_cambio_mxn is null or p_tipo_cambio_mxn<=0 or p_tipo_cambio_mxn>1000
   or (p_moneda='MXN' and p_tipo_cambio_mxn<>1) or p_tipo_cambio_fecha is null or p_tipo_cambio_fecha>hoy
   or (p_vencimiento_confirmado and p_vencimiento is null)
   or (p_mercado_mensual_mxn is not null and (p_mercado_mensual_mxn<0 or p_mercado_mensual_mxn>10000000 or nullif(btrim(p_mercado_plan),'') is null or nullif(btrim(p_mercado_fuente),'') is null or p_mercado_revisado is null or p_mercado_revisado>hoy))
   or length(coalesce(p_mercado_plan,''))>160 or length(coalesce(p_mercado_fuente,''))>500
 then raise exception 'FIN_COSTO_INVALIDO';end if;
 perform 1 from public.servicios where id=p_servicio_id for update;
 if not found then raise exception 'FIN_SERVICIO_INEXISTENTE';end if;
 normalizado:=round(p_importe_original*p_tipo_cambio_mxn/p_periodicidad_meses,2);
 insert into public.goxion_finanzas_costos_v1(servicio_id,moneda,importe_original,periodicidad_meses,tipo_cambio_mxn,tipo_cambio_fecha,
   vencimiento,vencimiento_confirmado,mercado_mensual_mxn,mercado_plan,mercado_fuente,mercado_revisado)
 values(p_servicio_id,p_moneda,p_importe_original,p_periodicidad_meses,p_tipo_cambio_mxn,p_tipo_cambio_fecha,
   p_vencimiento,coalesce(p_vencimiento_confirmado,false),p_mercado_mensual_mxn,p_mercado_plan,p_mercado_fuente,p_mercado_revisado)
 on conflict(servicio_id) do update set moneda=excluded.moneda,importe_original=excluded.importe_original,
 periodicidad_meses=excluded.periodicidad_meses,tipo_cambio_mxn=excluded.tipo_cambio_mxn,tipo_cambio_fecha=excluded.tipo_cambio_fecha,
 vencimiento=excluded.vencimiento,vencimiento_confirmado=excluded.vencimiento_confirmado,mercado_mensual_mxn=excluded.mercado_mensual_mxn,
 mercado_plan=excluded.mercado_plan,mercado_fuente=excluded.mercado_fuente,mercado_revisado=excluded.mercado_revisado,actualizado_en=now();
 return jsonb_build_object('ok',true,'costo_mensual_mxn',normalizado);
end $fn$;
revoke all on function public.goxion_finanzas_configurar_costo_v1(uuid,text,numeric,integer,numeric,date,date,boolean,numeric,text,text,date,boolean) from public,anon,authenticated;
grant execute on function public.goxion_finanzas_configurar_costo_v1(uuid,text,numeric,integer,numeric,date,date,boolean,numeric,text,text,date,boolean) to service_role;

-- La proyección por plataforma usa únicamente contratos identificados, no distribuye
-- a ciegas combos históricos. Ingreso proyectado no equivale a caja ni a margen neto.
create or replace function public.goxion_finanzas_resumen_divisas_v1(p_mes date)
returns jsonb language plpgsql set search_path='' as $fn$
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
     where mv.tipo='egreso' and mv.fecha>=p_mes and mv.fecha<p_mes+interval '1 month'),
   'margen_bruto_proyectado_mxn',(base->>'ingreso_mensual_proyectado_mxn')::numeric-costo);
end $fn$;
revoke all on function public.goxion_finanzas_resumen_divisas_v1(date) from public,anon,authenticated;
grant execute on function public.goxion_finanzas_resumen_divisas_v1(date) to service_role;
