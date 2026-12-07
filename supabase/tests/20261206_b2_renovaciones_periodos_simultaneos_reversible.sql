-- QA synthetic fixture only; execute inside transaction with migrations installed.
update goxion_motor.renovaciones_anticipadas_control set habilitado=true;
do $test$
declare
 cid uuid:=gen_random_uuid(); sid uuid; c1 uuid; c2 uuid; a1 uuid; a2 uuid; cyc uuid;
 p date:='2026-11-01'; h date:=(now() at time zone 'America/Mexico_City')::date; v jsonb; saved jsonb; newcycle uuid; ca uuid; cb uuid; cents integer; oldpaid uuid; olddue uuid; proof uuid; proofop uuid; approvalop uuid; evidence text; assignments jsonb;
begin
 insert into public.servicios(nombre,precio,costo,cuentas,limite,tipo_producto,modo_acceso,activo)
 values('QA RENOVACIONES INDEPENDIENTES '||substr(cid::text,1,8),49,0,2,4,'individual','invitacion',true) returning id into sid;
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
 insert into public.goxion_b2_ciclos(cliente_id,periodo,nivel_lealtad,porcentaje_lealtad,racha_inicio,lealtad_perdida,fuentes_fecha_snapshot)
 values(cid,p,2,6,10,true,'2026-11-01') returning id into cyc;
 insert into public.goxion_b2_cargos(ciclo_id,cliente_id,cliente_servicio_id,cliente_acceso_id,periodo,fecha_vencimiento,calendario_revision,base_centavos,descuento_original_centavos,descuento_vigente_centavos,principal_pendiente_centavos,mora_calculada_hasta,liquidado)
 values(cyc,cid,c1,a1,p,'2026-11-06',1,4900,294,294,0,'2026-11-06',true),
 (cyc,cid,c2,a2,p,'2026-11-30',1,4900,294,0,4900,'2026-11-30',false);
 select id into oldpaid from public.goxion_b2_cargos where ciclo_id=cyc and cliente_acceso_id=a1;
 select id into olddue from public.goxion_b2_cargos where ciclo_id=cyc and cliente_acceso_id=a2;
 insert into public.goxion_b2_abonos_aprobados(operation_id,cargo_id,cliente_id,monto_centavos,aplicado_principal_centavos,aplicado_mora_centavos,fecha_aprobacion,concepto)
 values(gen_random_uuid(),oldpaid,cid,4606,4606,0,'2026-11-06','QA historical paid fixture');
 -- Reverification changes metadata revision but not price, dates or access.
 update public.goxion_calendario_accesos set actualizado_por='qa:reconfirmacion',verificado_en=now() where cliente_id=cid;
 select jsonb_agg(to_jsonb(b) order by b.id) into saved from public.goxion_b2_cargos b where ciclo_id=cyc;
 v:=public.goxion_b2_preparar_renovacion_anticipada_v1(cid);
 if v->>'creado'<>'true' then raise exception 'Preparation failed %',v;end if;
 newcycle:=(v->>'ciclo_id')::uuid;
 v:=public.goxion_b2_cotizar_cuenta_v1(cid,'2026-12-06');
 if v->>'ok'<>'true' or (v->>'total_exigible_centavos')::int<>11270
 or (v->>'total_pendiente_centavos')::int<>16170
 or jsonb_array_length(v->'cargos_historicos')<>1 or v->>'permite_pago_total'<>'false'
 then raise exception 'Aggregate quote invalid %',v;end if;
 v:=public.goxion_hibrido_contrato_unico_v1(cid,'2026-12-06');
 if v->>'ok'<>'true' or (v->>'total_exigible_centavos')::int<>11270 or (v->>'periodos_abiertos')::int<>2
 then raise exception 'Unified contract wrong %',v;end if;

 if saved is distinct from (select jsonb_agg(to_jsonb(b) order by b.id) from public.goxion_b2_cargos b where ciclo_id=cyc) then raise exception 'Rewrote prior charges';end if;
 v:=public.goxion_b2_preparar_renovacion_anticipada_v1(cid);
 if v->>'repetida'<>'true' then raise exception 'Replay not idempotent %',v;end if;
 select id into ca from public.goxion_b2_cargos where ciclo_id=newcycle and cliente_acceso_id=a1;
 select id into cb from public.goxion_b2_cargos where ciclo_id=newcycle and cliente_acceso_id=a2;
 v:=goxion_motor.cotizar_obligaciones_periodo_v1(cid,h,'2026-12-01');
 if (v->>'ok')::boolean is not true then raise exception 'December quote %',v;end if;
 select (q->>'saldo_pendiente_centavos')::int into cents from jsonb_array_elements(v->'obligaciones') q where (q->>'origen_id')::uuid=ca;
 evidence:=cid::text||'/'||gen_random_uuid()::text||'-fixture.png';
 proofop:=gen_random_uuid();approvalop:=gen_random_uuid();
 insert into storage.objects(bucket_id,name) values('goxion-b2-evidencias',evidence);
 v:=public.goxion_b2_registrar_comprobante_seguro(cid,newcycle,cents,evidence,proofop,array[ca]);
 if v->>'ok'<>'true' then raise exception 'Proof register failed %',v;end if;
 proof:=(v->>'reporte_id')::uuid;
 assignments:=jsonb_build_array(jsonb_build_object('cargo_id',ca,'operation_id',gen_random_uuid(),'monto_centavos',cents,'saldo_esperado_centavos',cents));
 v:=public.goxion_motor_aprobar_comprobante_v1(cid,proof,assignments,approvalop,'admin:qa',false,'');
 if v->>'ok'<>'true' then raise exception 'Proof approve failed %',v;end if;
 v:=public.goxion_motor_aprobar_comprobante_v1(cid,proof,assignments,approvalop,'admin:qa',false,'');
 if v->>'repetido'<>'true' then raise exception 'Proof replay failed %',v;end if;
 if v->>'ok'<>'true' or not (select liquidado from public.goxion_b2_cargos where id=ca) then raise exception 'December approval failed %',v;end if;
 if (select periodo_pendiente from public.clientes where id=cid)<>p or exists(select 1 from public.pagos where cliente_id=cid) then raise exception 'Closed old cycle early';end if;
 v:=goxion_motor.cotizar_obligaciones_periodo_v1(cid,h,p);
 select (q->>'saldo_pendiente_centavos')::int into cents from jsonb_array_elements(v->'obligaciones') q where (q->>'origen_id')::uuid=olddue;
 v:=goxion_motor.aprobar_con_efectos_v1(cid,p,'acceso',olddue,gen_random_uuid(),cents,cents,h,false,'QA noviembre','admin:qa');
 if v->>'ok'<>'true' or (select periodo_pendiente from public.clientes where id=cid)<>date '2026-12-01'
 or (select count(*) from public.pagos where cliente_id=cid)<>1
 or not (select liquidado from public.goxion_b2_cargos where id=ca) then raise exception 'Old cycle closure failed %',v;end if;
 v:=goxion_motor.cotizar_obligaciones_periodo_v1(cid,h,'2026-12-01');
 select (q->>'saldo_pendiente_centavos')::int into cents from jsonb_array_elements(v->'obligaciones') q where (q->>'origen_id')::uuid=cb;
 v:=goxion_motor.aprobar_con_efectos_v1(cid,'2026-12-01','acceso',cb,gen_random_uuid(),cents,cents,h,true,'QA diciembre cierre','admin:qa');
 if v->>'ok'<>'true' or (select periodo_pendiente from public.clientes where id=cid)<>date '2027-01-01'
 or (select count(*) from public.pagos where cliente_id=cid)<>2 then raise exception 'December closure failed %',v;end if;
end $test$;

-- QA synthetic fixture only; execute inside transaction with migrations installed.
update goxion_motor.renovaciones_anticipadas_control set habilitado=true;
do $test$
declare
 cid uuid:=gen_random_uuid(); sid uuid; c1 uuid; c2 uuid; a1 uuid; a2 uuid; cyc uuid;
 p date:='2026-11-01'; h date:=(now() at time zone 'America/Mexico_City')::date; v jsonb; saved jsonb; newcycle uuid; ca uuid; cb uuid; cents integer; oldpaid uuid; olddue uuid;
begin
 insert into public.servicios(nombre,precio,costo,cuentas,limite,tipo_producto,modo_acceso,activo)
 values('QA RENOVACIONES INDEPENDIENTES '||substr(cid::text,1,8),49,0,2,4,'individual','invitacion',true) returning id into sid;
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
 insert into public.goxion_b2_ciclos(cliente_id,periodo,nivel_lealtad,porcentaje_lealtad,racha_inicio,lealtad_perdida,fuentes_fecha_snapshot)
 values(cid,p,2,6,10,true,'2026-11-01') returning id into cyc;
 insert into public.goxion_b2_cargos(ciclo_id,cliente_id,cliente_servicio_id,cliente_acceso_id,periodo,fecha_vencimiento,calendario_revision,base_centavos,descuento_original_centavos,descuento_vigente_centavos,principal_pendiente_centavos,mora_calculada_hasta,liquidado)
 values(cyc,cid,c1,a1,p,'2026-11-06',1,4900,294,294,0,'2026-11-06',true),
 (cyc,cid,c2,a2,p,'2026-11-30',1,4900,294,0,4900,'2026-11-30',false);
 select id into oldpaid from public.goxion_b2_cargos where ciclo_id=cyc and cliente_acceso_id=a1;
 select id into olddue from public.goxion_b2_cargos where ciclo_id=cyc and cliente_acceso_id=a2;
 insert into public.goxion_b2_abonos_aprobados(operation_id,cargo_id,cliente_id,monto_centavos,aplicado_principal_centavos,aplicado_mora_centavos,fecha_aprobacion,concepto)
 values(gen_random_uuid(),oldpaid,cid,4606,4606,0,'2026-11-06','QA historical paid fixture');
 select jsonb_agg(to_jsonb(b) order by b.id) into saved from public.goxion_b2_cargos b where ciclo_id=cyc;
 v:=public.goxion_b2_preparar_renovacion_anticipada_v1(cid);
 if v->>'creado'<>'true' then raise exception 'Preparation failed %',v;end if;
 newcycle:=(v->>'ciclo_id')::uuid;
 v:=public.goxion_b2_cotizar_cuenta_v1(cid,'2026-12-06');
 if v->>'ok'<>'true' or (v->>'total_exigible_centavos')::int<>11270
 or (v->>'total_pendiente_centavos')::int<>16170
 or jsonb_array_length(v->'cargos_historicos')<>1 or v->>'permite_pago_total'<>'false'
 then raise exception 'Aggregate quote invalid %',v;end if;
 v:=public.goxion_hibrido_contrato_unico_v1(cid,'2026-12-06');
 if v->>'ok'<>'true' or (v->>'total_exigible_centavos')::int<>11270 or (v->>'periodos_abiertos')::int<>2
 then raise exception 'Unified contract wrong %',v;end if;

 if saved is distinct from (select jsonb_agg(to_jsonb(b) order by b.id) from public.goxion_b2_cargos b where ciclo_id=cyc) then raise exception 'Rewrote prior charges';end if;
 v:=public.goxion_b2_preparar_renovacion_anticipada_v1(cid);
 if v->>'repetida'<>'true' then raise exception 'Replay not idempotent %',v;end if;
 select id into ca from public.goxion_b2_cargos where ciclo_id=newcycle and cliente_acceso_id=a1;
 select id into cb from public.goxion_b2_cargos where ciclo_id=newcycle and cliente_acceso_id=a2;
 v:=goxion_motor.cotizar_obligaciones_periodo_v1(cid,h,'2026-12-01');
 if (v->>'ok')::boolean is not true then raise exception 'December quote %',v;end if;
 select (q->>'saldo_pendiente_centavos')::int into cents from jsonb_array_elements(v->'obligaciones') q where (q->>'origen_id')::uuid=ca;
 v:=goxion_motor.aprobar_con_efectos_v1(cid,'2026-12-01','acceso',ca,gen_random_uuid(),cents,cents,h,true,'QA diciembre','admin:qa');
 if v->>'ok'<>'true' or not (select liquidado from public.goxion_b2_cargos where id=ca) then raise exception 'December approval failed %',v;end if;
 if (select periodo_pendiente from public.clientes where id=cid)<>p or exists(select 1 from public.pagos where cliente_id=cid) then raise exception 'Closed old cycle early';end if;
 -- Pay all December while November is still open; consolidated receipt
 -- remains deferred until predecessor settles, then closes chronologically.
 v:=goxion_motor.cotizar_obligaciones_periodo_v1(cid,h,'2026-12-01');
 select (q->>'saldo_pendiente_centavos')::int into cents from jsonb_array_elements(v->'obligaciones') q where (q->>'origen_id')::uuid=cb;
 v:=goxion_motor.aprobar_con_efectos_v1(cid,'2026-12-01','acceso',cb,gen_random_uuid(),cents,cents,h,true,'QA diciembre primero','admin:qa');
 if v->>'ok'<>'true' or v->>'ciclo_liquidado'<>'false' or exists(select 1 from public.pagos where cliente_id=cid)
 then raise exception 'Deferred receipt prematurely emitted %',v;end if;
 v:=goxion_motor.cotizar_obligaciones_periodo_v1(cid,h,p);
 select (q->>'saldo_pendiente_centavos')::int into cents from jsonb_array_elements(v->'obligaciones') q where (q->>'origen_id')::uuid=olddue;
 v:=goxion_motor.aprobar_con_efectos_v1(cid,p,'acceso',olddue,gen_random_uuid(),cents,cents,h,false,'QA noviembre segundo','admin:qa');
 if v->>'ok'<>'true' or (select periodo_pendiente from public.clientes where id=cid)<>date '2027-01-01'
 or (select count(*) from public.pagos where cliente_id=cid)<>2
 or (select estado from public.goxion_b2_ciclos where id=newcycle)<>'liquidado'
 then raise exception 'Ordered deferral failed %',v;end if;
end $test$;
