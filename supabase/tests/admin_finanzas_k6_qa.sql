-- Ejecutar EXCLUSIVAMENTE en proyecto QA aislado (expedientes sintéticos
-- creados antes de K6). No usar contra producción.
begin;
set local role service_role;
do $$
declare cid uuid; q jsonb; r jsonb; op uuid; hoy date:=(now() at time zone 'America/Mexico_City')::date; modo boolean; n bigint; antes bigint; despues bigint; x text; apertura date; m date:=date_trunc('month',hoy)::date; c record; sid uuid; venta numeric;
begin
 if has_function_privilege('anon','public.goxion_admin_pago_externo_v1(uuid,date,bigint,date,text,uuid,boolean)','execute')
 or has_function_privilege('authenticated','public.goxion_admin_pago_externo_v1(uuid,date,bigint,date,text,uuid,boolean)','execute')
 or has_table_privilege('anon','public.goxion_finanzas_costos_v1','select')
 then raise exception 'TEST_ACL';end if;
 if to_regprocedure('public.goxion_finanzas_fecha_apertura_v1()') is not null then execute 'select public.goxion_finanzas_fecha_apertura_v1()' into apertura;end if;
 for x in select unnest(array['QA Cierre Residuales 261126','QA Calendario']) loop
  select id,ciclo_cobro_manual into strict cid,modo from public.clientes where nombre=x;
  q:=public.goxion_admin_cotizar_pago_externo_v1(cid); op:=gen_random_uuid();
  antes:=(public.goxion_finanzas_resumen_v1(m)->>'ingresos_registrados_centavos')::bigint;
  begin
   perform public.goxion_admin_pago_externo_v1(cid,(q->>'periodo')::date,(q->>'total_pendiente_centavos')::bigint+1,hoy,'Evidencia sintética reversible',op,true); raise exception 'TEST_MONTO_INCORRECTO_ACEPTADO';
  exception when others then if sqlerrm not like '%FIN_SALDO_O_PERIODO_DESACTUALIZADO%' then raise;end if;end;
  r:=public.goxion_admin_pago_externo_v1(cid,(q->>'periodo')::date,(q->>'total_pendiente_centavos')::bigint,hoy,'Evidencia sintética reversible',op,true);
  if r->>'ok'<>'true' then raise exception 'TEST_PAGO_NO_CONFIRMADO';end if;
  if (select ciclo_cobro_manual from public.clientes where id=cid) is distinct from modo then raise exception 'TEST_CICLO_CAMBIO';end if;
  despues:=(public.goxion_finanzas_resumen_v1(m)->>'ingresos_registrados_centavos')::bigint;
  if despues-antes<>(case when hoy<apertura then 0 else (q->>'total_pendiente_centavos')::bigint end) then raise exception 'TEST_DOBLE_CONTEO';end if;
  r:=public.goxion_admin_pago_externo_v1(cid,(q->>'periodo')::date,(q->>'total_pendiente_centavos')::bigint,hoy,'Evidencia sintética reversible',op,true);
  if r->>'repetida'<>'true' or (public.goxion_finanzas_resumen_v1(m)->>'ingresos_registrados_centavos')::bigint<>despues then raise exception 'TEST_REPLAY_DUPLICADO';end if;
 end loop;
 op:=gen_random_uuid(); antes:=(public.goxion_finanzas_resumen_v1(m)->>'egresos_registrados_centavos')::bigint;
 if apertura is not null and hoy<apertura then
  begin
   perform public.goxion_finanzas_registrar_movimiento_v1(op,'egreso',hoy,null,null,12345,'Prueba sintética reversible',true);
   raise exception 'TEST_EGRESO_ANTES_APERTURA';
  exception when others then if sqlerrm<>'FIN_FECHA_ANTERIOR_APERTURA' then raise;end if;end;
  if (public.goxion_finanzas_resumen_v1(m)->>'egresos_registrados_centavos')::bigint<>antes then raise exception 'TEST_EGRESO_APERTURA';end if;
 else
  perform public.goxion_finanzas_registrar_movimiento_v1(op,'egreso',hoy,null,null,12345,'Prueba sintética reversible',true);
  perform public.goxion_finanzas_registrar_movimiento_v1(op,'egreso',hoy,null,null,12345,'Prueba sintética reversible',true);
  if (public.goxion_finanzas_resumen_v1(m)->>'egresos_registrados_centavos')::bigint-antes<>12345 then raise exception 'TEST_EGRESO_DUPLICADO';end if;
 end if;
 select id,precio into sid,venta from public.servicios where activo order by id limit 1;
 r:=public.goxion_finanzas_configurar_costo_v1(sid,'TRY',300,12,0.4,hoy,hoy+365,true,100,'Plan QA','Fuente QA',hoy,true);
 if (r->>'costo_mensual_mxn')::numeric<>10 or (select precio from public.servicios where id=sid)<>venta then raise exception 'TEST_COSTO';end if;
end $$;
rollback;
-- Estado y reactivación en transacción aparte tras restaurar el periodo previo.
begin;
set local role service_role;
do $$
declare c record; n bigint;
begin
 select id,periodo_pendiente,ciclo_cobro_manual into strict c from public.clientes where nombre='QA Cierre Residuales 261126';
 select count(*) into n from public.pagos where cliente_id=c.id;
 perform public.goxion_admin_estado_operativo_v1(c.id,'suspendido',c.periodo_pendiente,'Prueba reversible',gen_random_uuid(),true);
 if (select estado from public.clientes where id=c.id)<>'suspendido' then raise exception 'TEST_SUSPENSION';end if;
 perform public.goxion_admin_estado_operativo_v1(c.id,'pendiente',c.periodo_pendiente,'Prueba reversible',gen_random_uuid(),true);
 if (select estado from public.clientes where id=c.id)<>'pendiente' or (select ciclo_cobro_manual from public.clientes where id=c.id) is distinct from c.ciclo_cobro_manual or (select count(*) from public.pagos where cliente_id=c.id)<>n then raise exception 'TEST_ESTADO';end if;
 begin
 perform public.goxion_admin_estado_operativo_v1(c.id,'pagado',c.periodo_pendiente,'Prueba reversible',gen_random_uuid(),true);
 raise exception 'TEST_PAGADO_DIRECTO_ACEPTADO';
 exception when others then if sqlerrm not like '%FIN_ESTADO_DATOS_INVALIDOS%' then raise;end if;end;
end $$;
rollback;
