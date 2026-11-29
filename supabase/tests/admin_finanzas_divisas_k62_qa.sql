-- Solo QA. Todas las mutaciones de prueba se revierten.
begin;
set local role service_role;
do $$
declare hoy date:=(now() at time zone 'UTC')::date;
 mx date:=(now() at time zone 'America/Mexico_City')::date;
 m date:=date_trunc('month',mx)::date;
 sid uuid; precio_base numeric; costo_catalogo numeric; r jsonb; before_report jsonb; after_report jsonb; p jsonb;
begin
 if has_table_privilege('anon','public.goxion_finanzas_divisas_v1','select')
 or has_table_privilege('authenticated','public.goxion_finanzas_divisas_v1','update')
 or has_function_privilege('anon','public.goxion_finanzas_guardar_divisas_v1(jsonb)','execute')
 or has_function_privilege('authenticated','public.goxion_finanzas_resumen_divisas_v1(date)','execute')
 then raise exception 'TEST_ACL'; end if;
 select id,precio,costo into strict sid,precio_base,costo_catalogo from public.servicios where activo order by id limit 1;
 perform public.goxion_finanzas_configurar_costo_v1(sid,'TRY',300,12,0.4,mx,null,false,null,null,null,null,true);
 before_report:=public.goxion_finanzas_resumen_v1(m);
 r:=public.goxion_finanzas_guardar_divisas_v1(jsonb_build_array(
  jsonb_build_object('moneda','TRY','tipo_cambio_mxn',0.5,'fecha_fuente',hoy),
  jsonb_build_object('moneda','INR','tipo_cambio_mxn',0.2,'fecha_fuente',hoy),
  jsonb_build_object('moneda','ARS','tipo_cambio_mxn',0.01,'fecha_fuente',hoy)));
 if (r->>'guardadas')::int<>3 or r->>'cache_usable'<>'true' then raise exception 'TEST_CACHE';end if;
 after_report:=public.goxion_finanzas_resumen_divisas_v1(m);
 select value into strict p from jsonb_array_elements(after_report->'plataformas') where value->>'id'=sid::text;
 if (p->>'costo_mensual_mxn')::numeric<>12.50 or (p->>'costo_mensual_base_mxn')::numeric<>10
 or (p->>'tipo_cambio_mxn')::numeric<>0.4 or (p->>'tipo_cambio_referencia_mxn')::numeric<>0.5
 or (select costo from public.servicios where id=sid) is distinct from costo_catalogo or (select precio from public.servicios where id=sid)<>precio_base
 then raise exception 'TEST_PROYECCION';end if;
 if before_report->'ingresos_registrados_centavos'<>after_report->'ingresos_registrados_centavos'
 or before_report->'egresos_registrados_centavos'<>after_report->'egresos_registrados_centavos'
 or before_report->'flujo_registrado_centavos'<>after_report->'flujo_registrado_centavos'
 then raise exception 'TEST_CAJA';end if;
 r:=public.goxion_finanzas_guardar_divisas_v1(jsonb_build_array(jsonb_build_object('moneda','TRY','tipo_cambio_mxn',0.8,'fecha_fuente',hoy-1)));
 if (r->>'guardadas')::int<>0 or (select tipo_cambio_mxn from public.goxion_finanzas_divisas_v1 where moneda='TRY')<>0.5 then raise exception 'TEST_REGRESION';end if;
 begin
  perform public.goxion_finanzas_guardar_divisas_v1(jsonb_build_array(jsonb_build_object('moneda','ARS','tipo_cambio_mxn',-1,'fecha_fuente',hoy)));
  raise exception 'TEST_NEGATIVO';
 exception when others then if sqlerrm not like '%FX_DATOS_INVALIDOS%' then raise;end if;end;
 begin
  perform public.goxion_finanzas_guardar_divisas_v1(jsonb_build_array(jsonb_build_object('moneda','ARS','tipo_cambio_mxn',0.1,'fecha_fuente',hoy+1)));
  raise exception 'TEST_FUTURO';
 exception when others then if sqlerrm not like '%FX_DATOS_INVALIDOS%' then raise;end if;end;
 begin
  perform public.goxion_finanzas_guardar_divisas_v1(jsonb_build_array(jsonb_build_object('moneda','ARS','tipo_cambio_mxn',0.1,'fecha_fuente',hoy-8)));
  raise exception 'TEST_CADUCADO';
 exception when others then if sqlerrm not like '%FX_DATOS_INVALIDOS%' then raise;end if;end;
 perform public.goxion_finanzas_configurar_costo_v1(sid,'ARS',50000,12,0.01,mx,null,false,null,null,null,null,true);
 if (select moneda from public.goxion_finanzas_costos_v1 where servicio_id=sid)<>'ARS' then raise exception 'TEST_ARS';end if;
end $$;
rollback;
