-- Ejecutar junto a ambas migraciones en un BEGIN/ROLLBACK exclusivo de QA.
do $qa$
declare
 cid uuid:=gen_random_uuid(); sid uuid; cyc uuid; beneficio uuid;
 c1 uuid:=gen_random_uuid(); c2 uuid:=gen_random_uuid(); c3 uuid:=gen_random_uuid();
 c4 uuid:=gen_random_uuid(); c5 uuid:=gen_random_uuid(); c6 uuid:=gen_random_uuid();
 c7 uuid:=gen_random_uuid(); a uuid; v jsonb; snapshot jsonb; asnap jsonb; proof_snapshot jsonb;
 paid_id uuid; part_id uuid; due_id uuid; report_id uuid; old_cargos uuid[];
 p date:='2026-12-01'; d15 date:='2026-12-15'; d20 date:='2026-12-20'; d25 date:='2026-12-25';
 rowc record; v_total numeric; n int;
begin
 insert into public.servicios(nombre,precio,costo,cuentas,limite,tipo_producto,modo_acceso,activo)
 values('QA ALTAS B2 ABIERTAS',79,0,3,5,'individual','invitacion',true) returning id into sid;
 insert into public.clientes(id,clave,folio,nombre,dia_pago,estado,periodo_pendiente,pagos_puntuales)
 values(cid,'QAB'||substr(cid::text,1,8),'QAB'||substr(cid::text,10,4),'QA ALTAS B2 ABIERTAS',15,'pendiente',p,0);
 -- Dos fechas, tres cargos; vía original de preparación, no un motor alterno.
 for n in 1..3 loop
   a:=(array[c1,c2,c3])[n];
   v:=public.goxion_alta_servicio_admin_v1(a,cid,sid,79);
   select id into a from public.cliente_accesos where cliente_servicio_id=(array[c1,c2,c3])[n] and activo;
   v:=public.goxion_hibrido_guardar_calendario_confirmado_v1((array[c1,c2,c3])[n],
      jsonb_build_array(jsonb_build_object('acceso_id',a,'cobertura_hasta',case when n=3 then d20 else d15 end,
      'dia_corte',case when n=3 then 20 else 15 end,'precio_centavos',7900,'confirmado',true)),'admin:qa');
 end loop;
 select id into cyc from public.goxion_b2_ciclos where cliente_id=cid and periodo=p;
 if cyc is null then raise exception 'Caso base no creó ciclo';end if;
 select array_agg(id order by id) into old_cargos from public.goxion_b2_cargos where ciclo_id=cyc;
 select jsonb_agg(to_jsonb(b) order by b.id) into snapshot from public.goxion_b2_cargos b where id=any(old_cargos);
 v:=public.goxion_alta_servicio_fecha_admin_v1(c4,cid,sid,79,d25,25::smallint,'admin:qa');
 if v->>'codigo'<>'ALTA_B2_CARGO_PREPARADO' then raise exception 'Cuarta alta: %',v;end if;
 v:=public.goxion_b2_cotizar_ciclo(cid,p,'2026-12-06');
 if (v->>'total_pendiente_centavos')::int<>31600 or jsonb_array_length(v->'cargos')<>4 then raise exception 'Cuarto cargo ausente: %',v;end if;
 if snapshot is distinct from (select jsonb_agg(to_jsonb(b) order by b.id) from public.goxion_b2_cargos b where id=any(old_cargos)) then
   raise exception 'Se reescribieron los cargos originales';end if;
 v:=public.goxion_alta_servicio_fecha_admin_v1(c4,cid,sid,79,d25,25::smallint,'admin:qa');
 if v->>'repetida'<>'true' or v->>'fecha_confirmada'<>'true' then raise exception 'Replay incorrecto';end if;
 begin
  perform public.goxion_alta_servicio_fecha_admin_v1(c4,cid,sid,79,d20,20::smallint,'admin:qa');
  raise exception 'Aceptó fecha distinta en misma clave';
 exception when others then if sqlerrm<>'ALTA_CLAVE_REUTILIZADA' then raise;end if;end;
 select id into paid_id from public.goxion_b2_cargos where cliente_servicio_id=c1 and ciclo_id=cyc;
 select id into part_id from public.goxion_b2_cargos where cliente_servicio_id=c2 and ciclo_id=cyc;
 select id into due_id from public.goxion_b2_cargos where cliente_servicio_id=c3 and ciclo_id=cyc;
 v:=public.goxion_b2_aprobar_abono(cid,paid_id,7900,7900,gen_random_uuid(),'QA reversible');
 v:=public.goxion_b2_aprobar_abono(cid,part_id,3000,7900,gen_random_uuid(),'QA reversible');
 -- Comprobante real de esquema con evidencia sintética: sin subir archivos.
 insert into public.goxion_b2_comprobantes(cliente_id,ciclo_id,periodo,monto_reportado_centavos,
   evidencia_ref,reporte_operation_id,cargos_solicitados)
 values(cid,cyc,p,7900,'qa/altas-b2-reversible',gen_random_uuid(),array[due_id]) returning id into report_id;
 select to_jsonb(b) into proof_snapshot from public.goxion_b2_comprobantes b where id=report_id;
 select jsonb_agg(to_jsonb(b) order by b.id) into snapshot from public.goxion_b2_cargos b where ciclo_id=cyc;
 select jsonb_agg(to_jsonb(b) order by b.operation_id) into asnap from public.goxion_b2_abonos_aprobados b where cliente_id=cid;
 v:=public.goxion_alta_servicio_fecha_admin_v1(c5,cid,sid,79,d15,15::smallint,'admin:qa');
 if v->>'codigo'<>'ALTA_B2_CARGO_PREPARADO' then raise exception 'Quinta alta %',v;end if;
 if snapshot is distinct from (select jsonb_agg(to_jsonb(b) order by b.id) from public.goxion_b2_cargos b where ciclo_id=cyc and cliente_servicio_id<>c5)
   or proof_snapshot is distinct from (select to_jsonb(b) from public.goxion_b2_comprobantes b where id=report_id)
   or asnap is distinct from (select jsonb_agg(to_jsonb(b) order by b.operation_id) from public.goxion_b2_abonos_aprobados b where cliente_id=cid)
   then raise exception 'Alta cambió pago parcial, acreditado o comprobante';end if;
 v:=public.goxion_b2_cotizar_ciclo(cid,p,'2026-12-06');
 if (v->>'total_pendiente_centavos')::int<>28600 or jsonb_array_length(v->'cargos')<>5 then
   raise exception 'Saldo esperado 39500-10900: %',v;end if;
 -- Aprobar el mismo comprobante tras contratar: identidades intactas.
 v:=public.goxion_b2_aprobar_comprobante(cid,report_id,jsonb_build_array(jsonb_build_object(
   'cargo_id',due_id,'operation_id',gen_random_uuid(),'monto_centavos',7900,'saldo_esperado_centavos',7900)),
   gen_random_uuid(),'admin:qa');
 if v->>'ok'<>'true' then raise exception 'No aprobó prueba previa: %',v;end if;
 -- Una fecha futura no debe cobrarse por adelantado.
 v:=public.goxion_alta_servicio_fecha_admin_v1(c6,cid,sid,79,'2027-01-20',20::smallint,'admin:qa');
 if v->>'codigo'<>'ALTA_B2_PROXIMO_CICLO' then raise exception 'Fecha futura: %',v;end if;
 v:=public.goxion_alta_servicio_fecha_admin_v1(c6,cid,sid,79,'2027-01-20',20::smallint,'admin:qa');
 if v->>'repetida'<>'true' or v->>'fecha_confirmada'<>'true' then raise exception 'Replay futuro incorrecto';end if;
 if exists(select 1 from public.goxion_b2_cargos where cliente_servicio_id=c6 and periodo=p) then raise exception 'Cobró futuro prematuramente';end if;
 begin
   perform public.goxion_alta_servicio_fecha_admin_v1(c7,cid,sid,79,'2026-12-01',1::smallint,'admin:qa');
   raise exception 'Alta con mora retroactiva';
 exception when others then if sqlerrm<>'ALTA_B2_FECHA_INVALIDA' then raise;end if;end;
 if exists(select 1 from public.cliente_servicios where id=c7) then raise exception 'Alta fallida dejó contrato';end if;
 -- El ciclo sólo queda liquidado cuando se paga también la nueva obligación.
 for rowc in select * from public.goxion_b2_cargos where ciclo_id=cyc and not liquidado order by id loop
   v:=public.goxion_b2_aprobar_abono(cid,rowc.id,rowc.principal_pendiente_centavos,rowc.principal_pendiente_centavos,gen_random_uuid(),'QA cierre reversible');
 end loop;
 if (select estado from public.goxion_b2_ciclos where id=cyc)<>'liquidado'
   or (select count(*) from public.pagos where cliente_id=cid and estado='pagado')<>1
   or (select monto from public.pagos where cliente_id=cid and estado='pagado')<>395
   or (select count(*) from public.goxion_b2_cargos where cliente_id=cid and periodo='2027-01-01')<>6
 then raise exception 'Cierre y renovación no conciliados: %',v;end if;
 v:=public.goxion_alta_servicio_fecha_admin_v1(c4,cid,sid,79,d25,25::smallint,'admin:qa');
 if v->>'repetida'<>'true' or v->>'fecha_confirmada'<>'true' then raise exception 'Replay tras renovación';end if;
 if has_function_privilege('anon','public.goxion_alta_servicio_fecha_admin_v1(uuid,uuid,uuid,numeric,date,smallint,text)','EXECUTE')
 or has_function_privilege('authenticated','public.goxion_alta_servicio_fecha_admin_v1(uuid,uuid,uuid,numeric,date,smallint,text)','EXECUTE')
 or not has_function_privilege('service_role','public.goxion_alta_servicio_fecha_admin_v1(uuid,uuid,uuid,numeric,date,smallint,text)','EXECUTE')
 then raise exception 'Permisos de alta B2 incorrectos';end if;
end $qa$;

-- Beneficios y lealtad: sólo el incremento del beneficio porcentual se
-- atribuye al acceso nuevo; recibo anterior y descuentos congelados intactos.
do $qa$
declare
 cid uuid:=gen_random_uuid(); sid uuid; cyc uuid; bp uuid; bf uuid;
 c1 uuid:=gen_random_uuid(); c2 uuid:=gen_random_uuid(); c3 uuid:=gen_random_uuid(); c4 uuid:=gen_random_uuid();
 a1 uuid; a2 uuid; v jsonb; r record; snapshot jsonb; asnap jsonb;
 p date:='2026-12-01'; d15 date:='2026-12-15'; d20 date:='2026-12-20';
 a uuid; paid_id uuid; paid_amount int;
begin
 insert into public.servicios(nombre,precio,costo,cuentas,limite,tipo_producto,modo_acceso,activo)
 values('QA ALTAS B2 BENEFICIOS',79,0,3,5,'individual','invitacion',true) returning id into sid;
 insert into public.clientes(id,clave,folio,nombre,dia_pago,estado,periodo_pendiente,pagos_puntuales)
 values(cid,'QAC'||substr(cid::text,1,8),'QAC'||substr(cid::text,10,4),'QA ALTAS B2 BENEFICIOS',15,'pendiente',p,10);
 perform public.goxion_alta_servicio_admin_v1(c1,cid,sid,79);
 perform public.goxion_alta_servicio_admin_v1(c2,cid,sid,79);
 select id into a1 from public.cliente_accesos where cliente_servicio_id=c1 and activo;
 select id into a2 from public.cliente_accesos where cliente_servicio_id=c2 and activo;
 perform public.goxion_guardar_calendario_contrato_borrador(c1,jsonb_build_array(
   jsonb_build_object('acceso_id',a1,'cobertura_hasta',d15,'dia_corte',15,'precio_centavos',7900,'confirmado',true)),'admin:qa');
 perform public.goxion_guardar_calendario_contrato_borrador(c2,jsonb_build_array(
   jsonb_build_object('acceso_id',a2,'cobertura_hasta',d20,'dia_corte',20,'precio_centavos',7900,'confirmado',true)),'admin:qa');
 insert into public.beneficios_programados(cliente_id,origen,concepto,tipo,valor,modo,periodo_inicio,periodos_total)
 values(cid,'misiones','QA cupón 10%','porcentaje',10,'una_vez_elegible',p,1) returning id into bp;
 insert into public.beneficios_programados(cliente_id,origen,concepto,tipo,valor,modo,periodo_inicio,periodos_total)
 values(cid,'manual','QA descuento fijo','monto',5,'una_vez_elegible',p,1) returning id into bf;
 v:=public.goxion_b2_guardar_atribuciones(cid,p,jsonb_build_array(
    jsonb_build_object('fuente','programado','referencia_id',bp,'cliente_acceso_id',a1,'monto_centavos',790,'justificacion','Fixture QA porcentaje uno'),
    jsonb_build_object('fuente','programado','referencia_id',bp,'cliente_acceso_id',a2,'monto_centavos',790,'justificacion','Fixture QA porcentaje dos'),
    jsonb_build_object('fuente','programado','referencia_id',bf,'cliente_acceso_id',a1,'monto_centavos',500,'justificacion','Fixture QA beneficio fijo')
 ),'admin:qa');
 v:=public.goxion_b2_activar_cliente(cid,p,true,'admin:qa');
 cyc:=(v->>'ciclo_id')::uuid;
 v:=public.goxion_b2_cotizar_ciclo(cid,p,'2026-12-06');
 if (v->>'total_pendiente_centavos')::int<>12820 then raise exception 'Base beneficios/lealtad no coincide: %',v;end if;
 select id,principal_pendiente_centavos into paid_id,paid_amount from public.goxion_b2_cargos where cliente_servicio_id=c1 and ciclo_id=cyc;
 v:=public.goxion_b2_aprobar_abono(cid,paid_id,paid_amount,paid_amount,gen_random_uuid(),'QA con beneficios');
 select jsonb_agg(to_jsonb(b) order by b.id) into snapshot from public.goxion_b2_cargos b where ciclo_id=cyc;
 select jsonb_agg(to_jsonb(b) order by b.id) into asnap from public.goxion_b2_atribuciones_comerciales b where cliente_id=cid and periodo=p;
 v:=public.goxion_alta_servicio_fecha_admin_v1(c3,cid,sid,79,d20,20::smallint,'admin:qa');
 if v->>'codigo'<>'ALTA_B2_CARGO_PREPARADO' then raise exception 'Alta con beneficios: %',v;end if;
 if snapshot is distinct from (select jsonb_agg(to_jsonb(b) order by b.id) from public.goxion_b2_cargos b where ciclo_id=cyc and cliente_servicio_id<>c3)
 or asnap is distinct from (select jsonb_agg(to_jsonb(b) order by b.id) from public.goxion_b2_atribuciones_comerciales b where cliente_id=cid and periodo=p and cliente_acceso_id in(a1,a2))
 then raise exception 'Reescribió los descuentos del ciclo';end if;
 if (select descuento_comercial_centavos from public.goxion_b2_cargos where cliente_servicio_id=c3 and ciclo_id=cyc)<>790
  or (select descuento_vigente_centavos from public.goxion_b2_cargos where cliente_servicio_id=c3 and ciclo_id=cyc)<>500
  or (select sum(monto_centavos) from public.goxion_b2_atribuciones_comerciales where cliente_id=cid and periodo=p and referencia_id=bp)<>2370
  or (select sum(monto_centavos) from public.goxion_b2_atribuciones_comerciales where cliente_id=cid and periodo=p and referencia_id=bf)<>500
 then raise exception 'Incrementos comerciales/lealtad incorrectos';end if;
 -- No permitir mutaciones de beneficios congelados en el ciclo existente.
 begin
  update public.goxion_b2_atribuciones_comerciales set monto_centavos=monto_centavos+1 where cliente_id=cid and periodo=p and cliente_acceso_id=a1;
  raise exception 'Se cambió descuento congelado';
 exception when others then if sqlerrm<>'ATRIBUCION_CICLO_INMUTABLE' then raise;end if;end;
 -- Fecha del próximo ciclo que alteraría un cupón ya comprometido:
 -- no crear contrato/cargo inconciliable ni aplicar un descuento indebido.
 begin
  perform public.goxion_alta_servicio_fecha_admin_v1(c4,cid,sid,79,'2027-01-20',20::smallint,'admin:qa');
  raise exception 'Se aceptó un alta futura con descuento actual alterado';
 exception when others then if sqlerrm<>'ALTA_B2_BENEFICIOS_REQUIEREN_REVISION' then raise;end if;end;
 if exists(select 1 from public.cliente_servicios where id=c4) then raise exception 'Error financiero dejó un alta parcial';end if;
 for r in select * from public.goxion_b2_cargos where ciclo_id=cyc and not liquidado order by id loop
    v:=public.goxion_b2_aprobar_abono(cid,r.id,r.principal_pendiente_centavos,r.principal_pendiente_centavos,gen_random_uuid(),'QA cierre con beneficios');
 end loop;
 if (select estado from public.goxion_b2_ciclos where id=cyc)<>'liquidado'
   or (select monto from public.pagos where cliente_id=cid and estado='pagado')<>194.30
   or (select count(*) from public.beneficio_aplicaciones where cliente_id=cid and periodo=p and estado='consumido')<>2
   or (select monto_aplicado from public.beneficio_aplicaciones where cliente_id=cid and periodo=p and beneficio_id=bp)<>23.70
   or (select monto_aplicado from public.beneficio_aplicaciones where cliente_id=cid and periodo=p and beneficio_id=bf)<>5
   or (select pagos_puntuales from public.clientes where id=cid)<>11
   or (select count(*) from public.goxion_b2_cargos where cliente_id=cid and periodo='2027-01-01')<>3
 then raise exception 'Cierre con beneficios no consumió exactamente lo conciliado: %',v;end if;
end $qa$;
