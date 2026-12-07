-- QA synthetic fixture only; execute inside transaction with preflight migration.
do $test$
declare
 cid uuid:=gen_random_uuid(); sid uuid; c1 uuid; c2 uuid; a1 uuid; a2 uuid; cyc uuid;
 p date:='2026-11-01'; h date:='2026-12-06'; v jsonb; saved jsonb;
begin
 insert into public.servicios(nombre,precio,costo,cuentas,limite,tipo_producto,modo_acceso,activo)
 values('QA RENOVACIONES INDEPENDIENTES',49,0,2,4,'individual','invitacion',true) returning id into sid;
 insert into public.clientes(id,clave,folio,nombre,dia_pago,estado,periodo_pendiente,pagos_puntuales)
 values(cid,'QAR'||substr(cid::text,1,8),'QAR'||substr(cid::text,10,4),'QA RENOVACION',6,'pendiente',p,10);
 insert into public.cliente_servicios(cliente_id,servicio_id,nombre,monto,activo)
 values(cid,sid,'QA ViX 1',49,true) returning id into c1;
 insert into public.cliente_servicios(cliente_id,servicio_id,nombre,monto,activo)
 values(cid,sid,'QA ViX 2',49,true) returning id into c2;
 select id into a1 from public.cliente_accesos where cliente_servicio_id=c1 and activo;
 select id into a2 from public.cliente_accesos where cliente_servicio_id=c2 and activo;
 insert into public.goxion_calendario_accesos(cliente_acceso_id,cliente_servicio_id,cliente_id,cobertura_hasta,dia_corte,precio_centavos,estado,verificado_en,actualizado_por,revision)
 values(a1,c1,cid,'2026-11-06',6,4900,'verificado',now(),'qa:fixture',1),
 (a2,c2,cid,'2026-11-30',30,4900,'verificado',now(),'qa:fixture',1);
 insert into public.goxion_b2_regimen_cliente(cliente_id,activo,periodo_inicio,autorizado_por)
 values(cid,true,p,'admin:qa');
 insert into public.goxion_b2_ciclos(cliente_id,periodo,nivel_lealtad,porcentaje_lealtad,racha_inicio,lealtad_perdida)
 values(cid,p,2,6,10,true) returning id into cyc;
 insert into public.goxion_b2_cargos(ciclo_id,cliente_id,cliente_servicio_id,cliente_acceso_id,periodo,fecha_vencimiento,calendario_revision,base_centavos,descuento_original_centavos,descuento_vigente_centavos,principal_pendiente_centavos,mora_calculada_hasta,liquidado)
 values(cyc,cid,c1,a1,p,'2026-11-06',1,4900,294,294,0,'2026-11-06',true),
 (cyc,cid,c2,a2,p,'2026-11-30',1,4900,294,0,4900,'2026-11-30',false);
 select jsonb_agg(to_jsonb(b) order by b.id) into saved from public.goxion_b2_cargos b where cliente_id=cid;
 -- Reproduce the original bug: December is absent while November is open.
 v:=public.goxion_b2_cotizar_ciclo(cid,'2026-12-01',h);
 if v->>'codigo'<>'CICLO_NO_PREPARADO' then raise exception 'Regression fixture failed: %',v;end if;
 -- Not eligible ahead of individual due date.
 v:=public.goxion_b2_renovaciones_independientes_preflight_v1(cid,h-1);
 if jsonb_array_length(v->'renovaciones_pendientes_preparacion')<>0 then raise exception 'Early renewal: %',v; end if;
 v:=public.goxion_b2_renovaciones_independientes_preflight_v1(cid,h);
 if v->>'ok'<>'true' or v->>'cobrable'<>'false'
 or (v->>'saldo_exigible_periodo_centavos')::bigint<>6370
 or jsonb_array_length(v->'renovaciones_pendientes_preparacion')<>1
 or (v->'renovaciones_pendientes_preparacion'->0->>'precio_base_centavos')::int<>4900
 or v->'renovaciones_pendientes_preparacion'->0->>'vence'<>'2026-12-06'
 or (v->'renovaciones_pendientes_preparacion'->0->>'cliente_acceso_id')::uuid<>a1 then
  raise exception 'Unexpected renewal candidate or balance: %',v;
 end if;
 -- The next day old mora changes, but the paid access is never reopened.
 v:=public.goxion_b2_renovaciones_independientes_preflight_v1(cid,h+1);
 if (v->>'saldo_exigible_periodo_centavos')::bigint<>6615 or jsonb_array_length(v->'renovaciones_pendientes_preparacion')<>1 then
  raise exception 'Existing late fees changed: %',v;
 end if;
 if saved is distinct from (select jsonb_agg(to_jsonb(b) order by b.id) from public.goxion_b2_cargos b where cliente_id=cid)
 or (select periodo_pendiente from public.clientes where id=cid)<>p
 or exists(select 1 from public.pagos where cliente_id=cid) then raise exception 'Preflight mutated account';end if;
 if has_function_privilege('anon','public.goxion_b2_renovaciones_independientes_preflight_v1(uuid,date)','EXECUTE')
 or has_function_privilege('authenticated','public.goxion_b2_renovaciones_independientes_preflight_v1(uuid,date)','EXECUTE')
 or not has_function_privilege('service_role','public.goxion_b2_renovaciones_independientes_preflight_v1(uuid,date)','EXECUTE') then
 raise exception 'Preflight permission failure';end if;
end $test$;
