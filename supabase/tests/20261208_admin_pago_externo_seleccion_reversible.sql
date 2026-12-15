-- Synthetic QA only. Begin/rollback around all SQL. No real payment.
do $test$
declare
  hoy date:=(now() at time zone 'America/Mexico_City')::date;
  vence date:=hoy-3; p date:=date_trunc('month',hoy-3)::date;
  previo timestamptz:=((hoy-5)::timestamp at time zone 'America/Mexico_City');
  cid uuid; sid uuid; s1 uuid; s2 uuid; a1 uuid; a2 uuid; ciclo uuid;
  q jsonb; q2 jsonb; r jsonb; op uuid; oldq jsonb; v_total bigint; v_mora bigint; rejected boolean; asign jsonb; fila jsonb; restante bigint;
begin
 insert into public.servicios(nombre,precio,costo,cuentas,limite,tipo_producto,modo_acceso,activo)
 values('QA Fecha de pago '||gen_random_uuid(),100,0,4,4,'individual','invitacion',true) returning id into sid;

 -- Monthly partial without mora: current-date balance, no final receipt.
 cid:=gen_random_uuid();
 insert into public.clientes(id,clave,folio,nombre,dia_pago,estado,periodo_pendiente,pagos_puntuales)
 values(cid,'QAS'||substr(cid::text,1,8),'QAS'||substr(cid::text,10,4),'QA ABONO MENSUAL',extract(day from hoy)::int,'pendiente',date_trunc('month',hoy)::date,0);
 insert into public.cliente_servicios(cliente_id,servicio_id,nombre,monto,activo,created_at,updated_at)
 values(cid,sid,'QA mensual',100,true,previo,previo);
 q:=public.goxion_admin_cotizar_pago_externo_seleccion_v1(cid,hoy);
 fila:=q->'obligaciones'->0;
 if q->>'modo_captura'<>'seleccion_v1' or fila->>'admite_abono'<>'true' or (fila->>'saldo_pendiente_centavos')::bigint<>10000 then raise exception 'Monthly candidate quote %',q;end if;
 asign:=jsonb_build_array(jsonb_build_object('origen_tipo','mensual','origen_id',cid,'monto_centavos',4000,'saldo_esperado_centavos',10000));
 op:=gen_random_uuid();
 r:=public.goxion_admin_pago_externo_seleccion_v1(cid,(q->>'periodo')::date,hoy,'QA parcial ficticio',op,true,asign);
 if r->>'ok'<>'true' or r->>'mora_centavos'<>'0' or exists(select 1 from public.pagos where cliente_id=cid and estado='pagado')
 or (select monto_centavos from public.goxion_admin_pagos_externos_v1 where operation_id=op)<>4000 then raise exception 'Monthly partial incorrect %',r;end if;
 q2:=public.goxion_admin_cotizar_pago_externo_seleccion_v1(cid,hoy);
 if (q2->>'total_pendiente_centavos')::bigint<>6000 then raise exception 'Monthly remaining incorrect %',q2;end if;
 r:=public.goxion_admin_pago_externo_seleccion_v1(cid,(q->>'periodo')::date,hoy,'QA parcial ficticio',op,true,asign);
 if r->>'repetida'<>'true' then raise exception 'Monthly replay failed';end if;
 rejected:=false;
 begin
 perform public.goxion_admin_pago_externo_seleccion_v1(cid,(q->>'periodo')::date,hoy,'QA parcial ficticio',gen_random_uuid(),true,asign);
 exception when others then if SQLERRM like '%FIN_SALDO_O_PERIODO_DESACTUALIZADO%' then rejected:=true;else raise;end if;end;
 if not rejected then raise exception 'Stale monthly amount accepted';end if;
 asign:=jsonb_build_array(jsonb_build_object('origen_tipo','mensual','origen_id',cid,'monto_centavos',6000,'saldo_esperado_centavos',6000));
 r:=public.goxion_admin_pago_externo_seleccion_v1(cid,(q2->>'periodo')::date,hoy,'QA completa ficticio',gen_random_uuid(),true,asign);
 if r->>'ok'<>'true' or (select count(*) from public.pagos where cliente_id=cid and estado='pagado')<>1
 or (select sum(monto_centavos) from public.goxion_admin_pagos_externos_v1 where cliente_id=cid)<>10000
 then raise exception 'Monthly final payment incorrect %',r;end if;
 cid:=gen_random_uuid();
 insert into public.clientes(id,clave,folio,nombre,dia_pago,estado,periodo_pendiente,pagos_puntuales)
 values(cid,'QAF'||substr(cid::text,1,8),'QAF'||substr(cid::text,10,4),'QA FECHA B2',extract(day from vence)::int,'pendiente',p,0);
 insert into public.cliente_servicios(cliente_id,servicio_id,nombre,monto,activo,created_at,updated_at)
 values(cid,sid,'QA B2 1',100,true,previo,previo) returning id into s1;
 insert into public.cliente_servicios(cliente_id,servicio_id,nombre,monto,activo,created_at,updated_at)
 values(cid,sid,'QA B2 2',100,true,previo,previo) returning id into s2;
 select id into a1 from public.cliente_accesos where cliente_servicio_id=s1 and activo;
 select id into a2 from public.cliente_accesos where cliente_servicio_id=s2 and activo;
 insert into public.goxion_calendario_accesos(cliente_acceso_id,cliente_servicio_id,cliente_id,cobertura_hasta,dia_corte,precio_centavos,estado,verificado_en,actualizado_por,revision)
 values(a1,s1,cid,vence,extract(day from vence)::int,10000,'verificado',previo,'qa:fixture',1),
 (a2,s2,cid,vence+1,extract(day from vence+1)::int,10000,'verificado',previo,'qa:fixture',1);
 insert into public.goxion_b2_regimen_cliente(cliente_id,activo,periodo_inicio,autorizado_por)
 values(cid,true,p,'admin:qa');
 insert into public.goxion_b2_ciclos(cliente_id,periodo,nivel_lealtad,porcentaje_lealtad,racha_inicio,lealtad_perdida,fuentes_fecha_snapshot)
 values(cid,p,0,0,0,false,p) returning id into ciclo;
 insert into public.goxion_b2_cargos(ciclo_id,cliente_id,cliente_servicio_id,cliente_acceso_id,periodo,fecha_vencimiento,calendario_revision,base_centavos,descuento_original_centavos,descuento_vigente_centavos,principal_pendiente_centavos,mora_calculada_hasta,liquidado)
 values(ciclo,cid,s1,a1,p,vence,1,10000,0,0,10000,vence,false),
 (ciclo,cid,s2,a2,p,vence+1,1,10000,0,0,10000,vence+1,false);

 -- Apply part of an accrued B2 obligation, and leave its other access untouched.
 q:=public.goxion_admin_cotizar_pago_externo_seleccion_v1(cid,vence+1);
 if (q->>'total_pendiente_centavos')::bigint<>20500 then raise exception 'B2 quote incorrect %',q;end if;
 fila:=q->'obligaciones'->0;
 asign:=jsonb_build_array(jsonb_build_object('origen_tipo','acceso','origen_id',fila->>'origen_id','monto_centavos',10200,'saldo_esperado_centavos',10500));
 op:=gen_random_uuid();
 r:=public.goxion_admin_pago_externo_seleccion_v1(cid,p,vence+1,'QA parcial ficticio B2',op,true,asign);
 if r->>'ok'<>'true' or (r->>'mora_centavos')::bigint<>200 or
  (select sum(aplicado_mora_centavos) from public.goxion_b2_abonos_aprobados where cliente_id=cid)<>200 or
  exists(select 1 from public.pagos where cliente_id=cid and estado='pagado') or
  (select principal_pendiente_centavos from public.goxion_b2_cargos where ciclo_id=ciclo and cliente_acceso_id=a2)<>10000
 then raise exception 'B2 selected payment incorrect %',r;end if;
 r:=public.goxion_admin_pago_externo_seleccion_v1(cid,p,vence+1,'QA parcial ficticio B2',op,true,asign);
 if r->>'repetida'<>'true' then raise exception 'B2 replay failed';end if;
 -- Mismatched replay and duplicated assignments never create a second credit.
 rejected:=false;
 begin perform public.goxion_admin_pago_externo_seleccion_v1(cid,p,vence+1,'QA dato distinto',op,true,asign);
 exception when others then if SQLERRM like '%FIN_CLAVE_REUTILIZADA%' then rejected:=true;else raise;end if;end;
 if not rejected then raise exception 'Mismatched replay accepted';end if;
 rejected:=false;
 begin perform public.goxion_admin_pago_externo_seleccion_v1(cid,p,vence+1,'QA duplicado ficticio',gen_random_uuid(),true,asign||asign);
 exception when others then if SQLERRM like '%FIN_ASIGNACIONES_INVALIDAS%' then rejected:=true;else raise;end if;end;
 if not rejected then raise exception 'Duplicated assignment accepted';end if;
 if (select count(*) from public.goxion_admin_pagos_externos_v1 where cliente_id=cid)<>1 then raise exception 'Duplicate audit';end if;
 q2:=public.goxion_admin_cotizar_pago_externo_seleccion_v1(cid,vence+1);
 if (q2->>'total_pendiente_centavos')::bigint<>10300 then raise exception 'B2 remaining %',q2;end if;
 select jsonb_agg(jsonb_build_object('origen_tipo',value->>'origen_tipo','origen_id',value->>'origen_id','monto_centavos',(value->>'saldo_pendiente_centavos')::bigint,'saldo_esperado_centavos',(value->>'saldo_pendiente_centavos')::bigint))
 into asign from jsonb_array_elements(q2->'obligaciones') where (value->>'saldo_pendiente_centavos')::bigint>0;
 r:=public.goxion_admin_pago_externo_seleccion_v1(cid,p,vence+1,'QA pago multiple ficticio',gen_random_uuid(),true,asign);
 if r->>'ok'<>'true' or (r->>'mora_centavos')::bigint<>300 or
  (select count(*) from public.pagos where cliente_id=cid and estado='pagado')<>1 or
  (select sum(monto_centavos) from public.goxion_admin_pagos_externos_v1 where cliente_id=cid)<>20500
 then raise exception 'B2 multiple final incorrect %',r;end if;
 if has_function_privilege('anon','public.goxion_admin_pago_externo_seleccion_v1(uuid,date,date,text,uuid,boolean,jsonb)','EXECUTE')
 or has_function_privilege('authenticated','public.goxion_admin_pago_externo_seleccion_v1(uuid,date,date,text,uuid,boolean,jsonb)','EXECUTE')
 or not has_function_privilege('service_role','public.goxion_admin_pago_externo_seleccion_v1(uuid,date,date,text,uuid,boolean,jsonb)','EXECUTE')
 then raise exception 'Unsafe RPC privileges';end if;
end $test$;
