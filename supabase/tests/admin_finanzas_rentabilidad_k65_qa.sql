-- Sólo QA. La prueba altera únicamente una configuración privada y hace rollback.
begin;
set local role service_role;
do $$
declare sid uuid; antes numeric; venta numeric; padre jsonb; r jsonb; row_data jsonb;
 m date:=date_trunc('month',now() at time zone 'America/Mexico_City')::date;
 hoy date:=(now() at time zone 'America/Mexico_City')::date;
begin
 select id,costo,precio into strict sid,antes,venta from public.servicios where activo and cuentas>0 order by id limit 1;
 padre:=public.goxion_finanzas_resumen_divisas_v1(m);
 perform public.goxion_finanzas_configurar_costo_v1(sid,'MXN',120,12,1,hoy,null,false,null,null,null,null,true);
 r:=public.goxion_finanzas_resumen_divisas_v1(m);
 select value into strict row_data from jsonb_array_elements(r->'plataformas') where value->>'id'=sid::text;
 if (row_data->>'costo_mensual_base_mxn')::numeric<>10 or (row_data->>'costo_mensual_mxn')::numeric<>10 then raise exception 'TEST_COSTO_PRIVADO'; end if;
 if (select costo from public.servicios where id=sid) is distinct from antes or (select precio from public.servicios where id=sid) is distinct from venta then raise exception 'TEST_CATALOGO_MODIFICADO';end if;
 if (r->>'ingreso_asignado_mxn')::numeric+(r->>'ingreso_sin_asignar_mxn')::numeric<>(r->>'ingreso_mensual_proyectado_mxn')::numeric then raise exception 'TEST_CONCILIACION_INGRESOS';end if;
 if (row_data->>'margen_bruto_asignado_mxn')::numeric<>(row_data->>'ingreso_asignado_mxn')::numeric-(row_data->>'costo_total_mxn')::numeric then raise exception 'TEST_MARGEN';end if;
 if padre->'ingresos_registrados_centavos'<>r->'ingresos_registrados_centavos' or padre->'egresos_registrados_centavos'<>r->'egresos_registrados_centavos' then raise exception 'TEST_CAJA_MODIFICADA';end if;
 if has_function_privilege('anon','public.goxion_finanzas_resumen_divisas_v1(date)','execute') or has_table_privilege('authenticated','public.goxion_finanzas_costos_v1','select') then raise exception 'TEST_ACL';end if;
end $$;
rollback;
