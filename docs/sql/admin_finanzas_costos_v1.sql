-- Parámetros privados, no altera tarifas de venta ni contabiliza una salida.
create function public.goxion_finanzas_configurar_costo_v1(
 p_servicio_id uuid, p_moneda text,p_importe_original numeric,p_periodicidad_meses integer,
 p_tipo_cambio_mxn numeric,p_tipo_cambio_fecha date,p_vencimiento date,p_vencimiento_confirmado boolean,
 p_mercado_mensual_mxn numeric,p_mercado_plan text,p_mercado_fuente text,p_mercado_revisado date,p_confirmado boolean
) returns jsonb language plpgsql set search_path='' as $fn$
declare normalizado numeric; hoy date:=(now() at time zone 'America/Mexico_City')::date;
begin
 if p_confirmado is distinct from true or p_servicio_id is null or p_moneda not in ('MXN','TRY','INR')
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
 update public.servicios set costo=normalizado where id=p_servicio_id;
 return jsonb_build_object('ok',true,'costo_mensual_mxn',normalizado);
end $fn$;
revoke all on function public.goxion_finanzas_configurar_costo_v1(uuid,text,numeric,integer,numeric,date,date,boolean,numeric,text,text,date,boolean) from public,anon,authenticated;
grant execute on function public.goxion_finanzas_configurar_costo_v1(uuid,text,numeric,integer,numeric,date,date,boolean,numeric,text,text,date,boolean) to service_role;

create or replace function public.goxion_finanzas_resumen_v1(p_mes date)
returns jsonb language plpgsql set search_path='' as $fn$
declare hi date; hoy date:=(now() at time zone 'America/Mexico_City')::date; ing bigint;
 mora bigint; eg bigint; inc bigint; costo numeric; previsto numeric; pend bigint:=0; venc bigint:=0; omit int:=0;
 c record; q jsonb; j jsonb; plataformas jsonb; movimientos jsonb;
begin
 if p_mes is null or p_mes<>date_trunc('month',p_mes)::date then raise exception 'FIN_MES_INVALIDO';end if;
 hi:=(p_mes+interval '1 month')::date;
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
 where f.fecha>=p_mes and f.fecha<hi and not exists(select 1 from public.goxion_finanzas_exclusiones_v1 e where e.cliente_id=f.cliente_id);
 -- B2 aporta mora imputada exacta. Mensual solo cuando está identificada
 -- por la nueva atestación de Admin; no estimar la mora histórica.
 with moras as (
 select b.cliente_id,coalesce((select e.fecha_pago from public.goxion_admin_pagos_externos_v1 e where exists(select 1 from jsonb_array_elements(e.resultado->'operaciones') a where a->>'operation_id'=b.operation_id::text)),b.fecha_aprobacion) fecha,
   b.aplicado_mora_centavos::bigint monto from public.goxion_b2_abonos_aprobados b
 union all
 select e.cliente_id,e.fecha_pago,(e.resultado->>'mora_centavos')::bigint from public.goxion_admin_pagos_externos_v1 e
 where not exists(select 1 from jsonb_array_elements(e.resultado->'operaciones') a join public.goxion_b2_abonos_aprobados b on b.operation_id=(a->>'operation_id')::uuid)
 )
 select coalesce(sum(m.monto),0)::bigint into mora from moras m where m.fecha>=p_mes and m.fecha<hi
 and not exists(select 1 from public.goxion_finanzas_exclusiones_v1 e where e.cliente_id=m.cliente_id);
 select coalesce(sum(m.monto_centavos) filter(where tipo='egreso'),0)::bigint,coalesce(sum(m.monto_centavos) filter(where tipo='incobrable'),0)::bigint
 into eg,inc from public.goxion_finanzas_movimientos_v1 m where fecha>=p_mes and fecha<hi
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
 select coalesce(jsonb_agg(to_jsonb(m) order by m.fecha desc,m.creado_en desc),'[]') into movimientos from (select operation_id,tipo,fecha,servicio_id,cliente_id,monto_centavos,concepto,creado_en from public.goxion_finanzas_movimientos_v1 mov where fecha>=p_mes and fecha<hi and not exists(select 1 from public.goxion_finanzas_exclusiones_v1 e where e.cliente_id=mov.cliente_id) order by fecha desc,creado_en desc limit 100) m;
 return jsonb_build_object('ok',true,'mes',p_mes,'fecha_snapshot',hoy,'ingresos_registrados_centavos',ing,'egresos_registrados_centavos',eg,
 'flujo_registrado_centavos',ing-eg,'mora_identificada_centavos',mora,'incobrables_registrados_centavos',inc,
 'saldo_actual_centavos',pend,'saldo_vencido_actual_centavos',venc,'clientes_no_cotizados',omit,
 'ingreso_mensual_proyectado_mxn',previsto,'costo_mensual_proyectado_mxn',costo,
 'margen_bruto_proyectado_mxn',previsto-costo,'plataformas',plataformas,'movimientos',movimientos);
end $fn$;
