-- K6.2: tipos de cambio de referencia, sin revalorar egresos ni alterar tarifas.
-- Ejecutar DESPUÉS de admin_finanzas_costos_v1.sql.
alter table public.goxion_finanzas_costos_v1 drop constraint goxion_finanzas_costos_v1_moneda_check;
alter table public.goxion_finanzas_costos_v1 add constraint goxion_finanzas_costos_v1_moneda_check
 check(moneda in ('MXN','TRY','INR','ARS'));

create table public.goxion_finanzas_divisas_v1 (
 moneda text primary key check(moneda in ('TRY','INR','ARS')),
 tipo_cambio_mxn numeric(18,8) not null check(tipo_cambio_mxn>0 and tipo_cambio_mxn<=1000),
 fecha_fuente date not null,
 fuente text not null default 'Frankfurter' check(fuente='Frankfurter'),
 consultado_en timestamptz not null default now()
);
alter table public.goxion_finanzas_divisas_v1 enable row level security;
revoke all on public.goxion_finanzas_divisas_v1 from public,anon,authenticated;
grant select,insert,update on public.goxion_finanzas_divisas_v1 to service_role;

create function public.goxion_finanzas_leer_divisas_v1()
returns jsonb language sql stable set search_path='' as $fn$
 select jsonb_build_object(
 'ok',true,
 'tasas',coalesce(jsonb_agg(to_jsonb(d)||jsonb_build_object(
    'desactualizada',d.fecha_fuente<((now() at time zone 'UTC')::date-7)
  ) order by d.moneda),'[]'::jsonb),
 'cache_usable',count(*)=3 and coalesce(bool_and(
   consultado_en>=now()-interval '5 minutes' and fecha_fuente>=((now() at time zone 'UTC')::date-7)
 ),false)
 ) from public.goxion_finanzas_divisas_v1 d
$fn$;

create function public.goxion_finanzas_guardar_divisas_v1(p_cotizaciones jsonb)
returns jsonb language plpgsql set search_path='' as $fn$
declare item jsonb; m text; r numeric; f date; hoy date:=(now() at time zone 'UTC')::date;
 guardadas integer:=0; n integer;
begin
 if jsonb_typeof(p_cotizaciones) is distinct from 'array' then raise exception 'FX_DATOS_INVALIDOS';end if;
 if jsonb_array_length(p_cotizaciones) not between 1 and 3 or
   (select count(distinct x->>'moneda') from jsonb_array_elements(p_cotizaciones) x)<>jsonb_array_length(p_cotizaciones)
 then raise exception 'FX_DATOS_INVALIDOS';end if;
 for item in select value from jsonb_array_elements(p_cotizaciones) order by value->>'moneda'
 loop
   m:=item->>'moneda';r:=(item->>'tipo_cambio_mxn')::numeric;f:=(item->>'fecha_fuente')::date;
   if m is null or m not in ('TRY','INR','ARS') or r is null or r::text in ('NaN','Infinity','-Infinity') or
      r<0.00000001 or r>1000 or f is null or f>hoy or f<hoy-7 then raise exception 'FX_DATOS_INVALIDOS';end if;
   insert into public.goxion_finanzas_divisas_v1 as d(moneda,tipo_cambio_mxn,fecha_fuente)
   values(m,r,f) on conflict(moneda) do update set tipo_cambio_mxn=excluded.tipo_cambio_mxn,
     fecha_fuente=excluded.fecha_fuente,consultado_en=now()
   where excluded.fecha_fuente>=d.fecha_fuente;
   get diagnostics n=row_count;guardadas:=guardadas+n;
 end loop;
 return public.goxion_finanzas_leer_divisas_v1()||jsonb_build_object('guardadas',guardadas);
end $fn$;

-- Parámetros privados, no altera tarifas de venta ni contabiliza una salida.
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
 update public.servicios set costo=normalizado where id=p_servicio_id;
 return jsonb_build_object('ok',true,'costo_mensual_mxn',normalizado);
end $fn$;
revoke all on function public.goxion_finanzas_configurar_costo_v1(uuid,text,numeric,integer,numeric,date,date,boolean,numeric,text,text,date,boolean) from public,anon,authenticated;
grant execute on function public.goxion_finanzas_configurar_costo_v1(uuid,text,numeric,integer,numeric,date,date,boolean,numeric,text,text,date,boolean) to service_role;

-- Mismo resumen contable canónico. Solo proyecta a la tasa de referencia.
-- La tarifa de compra base y todos los movimientos reales permanecen intactos.
create function public.goxion_finanzas_resumen_divisas_v1(p_mes date)
returns jsonb language plpgsql set search_path='' as $fn$
declare base jsonb; fx jsonb; items jsonb; costo numeric;
begin
 base:=public.goxion_finanzas_resumen_v1(p_mes);
 fx:=public.goxion_finanzas_leer_divisas_v1();
 with cotizadas as (
   select p, d.tipo_cambio_mxn as tasa, d.fecha_fuente, d.fuente,
     coalesce(round((p->>'importe_original')::numeric*d.tipo_cambio_mxn/nullif((p->>'periodicidad_meses')::numeric,0),2),
       (p->>'costo_mensual_mxn')::numeric) as mensual
   from jsonb_array_elements(base->'plataformas') p
   left join public.goxion_finanzas_divisas_v1 d on d.moneda=p->>'moneda'
 )
 select coalesce(jsonb_agg(p||jsonb_build_object(
   'costo_mensual_base_mxn',p->'costo_mensual_mxn',
   'costo_mensual_mxn',mensual,'costo_total_mxn',mensual*(p->>'cuentas')::integer,
   'tipo_cambio_referencia_mxn',tasa,'tipo_cambio_referencia_fecha',fecha_fuente,
   'tipo_cambio_referencia_fuente',fuente) order by p->>'nombre'),'[]'::jsonb),
   coalesce(sum(mensual*(p->>'cuentas')::integer),0) into items,costo from cotizadas;
 return base||jsonb_build_object('plataformas',items,'divisas',fx->'tasas',
   'costo_mensual_base_proyectado_mxn',base->'costo_mensual_proyectado_mxn',
   'costo_mensual_proyectado_mxn',costo,
   'margen_bruto_proyectado_mxn',(base->>'ingreso_mensual_proyectado_mxn')::numeric-costo);
end $fn$;

revoke all on function public.goxion_finanzas_leer_divisas_v1() from public,anon,authenticated;
revoke all on function public.goxion_finanzas_guardar_divisas_v1(jsonb) from public,anon,authenticated;
revoke all on function public.goxion_finanzas_resumen_divisas_v1(date) from public,anon,authenticated;
grant execute on function public.goxion_finanzas_leer_divisas_v1(),public.goxion_finanzas_guardar_divisas_v1(jsonb),public.goxion_finanzas_resumen_divisas_v1(date) to service_role;
