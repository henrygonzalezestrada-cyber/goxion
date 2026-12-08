-- Synthetic isolated QA; run inside BEGIN/ROLLBACK, never production.
do $test$
declare
 cid uuid:=gen_random_uuid(); sid uuid; s1 uuid; s2 uuid; a1 uuid; a2 uuid; oldcycle uuid; nextcycle uuid;
 h date:=(now() at time zone 'America/Mexico_City')::date;
 p2 date:=date_trunc('month',h)::date; p date:=(p2-interval '1 month')::date;
 q jsonb; q2 jsonb; r jsonb; item jsonb; asign jsonb; op uuid; original jsonb; rejected boolean:=false;
begin
 insert into public.servicios(nombre,precio,costo,cuentas,limite,tipo_producto,modo_acceso,activo)
 values('QA periodos '||gen_random_uuid(),100,0,4,4,'individual','invitacion',true) returning id into sid;
 insert into public.clientes(id,clave,folio,nombre,dia_pago,estado,periodo_pendiente,pagos_puntuales)
 values(cid,'QAP'||substr(cid::text,1,8),'QAP'||substr(cid::text,10,4),'QA DOS PERIODOS',6,'pendiente',p,0);
 insert into public.cliente_servicios(cliente_id,servicio_id,nombre,monto,activo)
 values(cid,sid,'QA A',100,true) returning id into s1;
 insert into public.cliente_servicios(cliente_id,servicio_id,nombre,monto,activo)
 values(cid,sid,'QA B',100,true) returning id into s2;
 select id into a1 from public.cliente_accesos where cliente_servicio_id=s1 and activo;
 select id into a2 from public.cliente_accesos where cliente_servicio_id=s2 and activo;
 insert into public.goxion_calendario_accesos(cliente_acceso_id,cliente_servicio_id,cliente_id,cobertura_hasta,dia_corte,precio_centavos,estado,verificado_en,actualizado_por,revision)
 values(a1,s1,cid,p2+5,6,10000,'verificado',now(),'qa:fixture',1),
 (a2,s2,cid,p+19,20,10000,'verificado',now(),'qa:fixture',1);
 insert into public.goxion_b2_regimen_cliente(cliente_id,activo,periodo_inicio,autorizado_por)
 values(cid,true,p,'admin:qa');
 insert into public.goxion_b2_ciclos(cliente_id,periodo,nivel_lealtad,porcentaje_lealtad,racha_inicio,lealtad_perdida,fuentes_fecha_snapshot)
 values(cid,p,0,0,0,true,p) returning id into oldcycle;
 insert into public.goxion_b2_cargos(ciclo_id,cliente_id,cliente_servicio_id,cliente_acceso_id,periodo,fecha_vencimiento,calendario_revision,base_centavos,descuento_original_centavos,descuento_vigente_centavos,principal_pendiente_centavos,mora_calculada_hasta,liquidado)
 values(oldcycle,cid,s1,a1,p,p+5,1,10000,0,0,0,p+5,true),
 (oldcycle,cid,s2,a2,p,p+19,1,10000,0,0,10000,p+19,false);
 insert into public.goxion_b2_abonos_aprobados(operation_id,cargo_id,cliente_id,monto_centavos,aplicado_principal_centavos,aplicado_mora_centavos,fecha_aprobacion,concepto)
 select gen_random_uuid(),id,cid,10000,10000,0,p+5,'QA predecesor' from public.goxion_b2_cargos where ciclo_id=oldcycle and cliente_acceso_id=a1;
 insert into public.goxion_b2_ciclos(cliente_id,periodo,nivel_lealtad,porcentaje_lealtad,racha_inicio,lealtad_perdida,fuentes_fecha_snapshot,renovacion_anticipada)
 values(cid,p2,0,0,0,false,p2,true) returning id into nextcycle;
 insert into public.goxion_b2_cargos(ciclo_id,cliente_id,cliente_servicio_id,cliente_acceso_id,periodo,fecha_vencimiento,calendario_revision,base_centavos,descuento_original_centavos,descuento_vigente_centavos,principal_pendiente_centavos,mora_calculada_hasta,liquidado)
 values(nextcycle,cid,s1,a1,p2,p2+5,1,10000,0,0,10000,p2+5,false),
 (nextcycle,cid,s2,a2,p2,p2+19,1,10000,0,0,10000,p2+19,false);
 q:=public.goxion_admin_cotizar_pago_externo_seleccion_v1(cid,h);
 if q->>'periodo'<>p::text or jsonb_array_length(q->'periodos_disponibles')<>2 then raise exception 'Expected old default and two real options %',q;end if;
 q2:=public.goxion_admin_cotizar_pago_externo_seleccion_v1(cid,h,p2);
 if q2->>'periodo'<>p2::text or jsonb_array_length(q2->'periodos_disponibles')<>2 then raise exception 'Chosen period invalid %',q2;end if;
 select jsonb_agg(to_jsonb(b) order by id) into original from public.goxion_b2_cargos b where ciclo_id=oldcycle;
 select value into item from jsonb_array_elements(q2->'obligaciones') where value->>'acceso_id'=a1::text;
 asign:=jsonb_build_array(jsonb_build_object('origen_tipo','acceso','origen_id',item->>'origen_id','monto_centavos',(item->>'saldo_pendiente_centavos')::bigint,'saldo_esperado_centavos',(item->>'saldo_pendiente_centavos')::bigint));
 op:=gen_random_uuid();
 r:=public.goxion_admin_pago_externo_seleccion_v1(cid,p2,h,'QA pago segundo periodo',op,true,asign);
 if r->>'ok'<>'true' or not (select liquidado from public.goxion_b2_cargos where id=(item->>'origen_id')::uuid)
 or original is distinct from (select jsonb_agg(to_jsonb(b) order by id) from public.goxion_b2_cargos b where ciclo_id=oldcycle)
 or (select periodo_pendiente from public.clientes where id=cid)<>p
 or exists(select 1 from public.pagos where cliente_id=cid and estado='pagado') then raise exception 'New period mutated predecessor %',r;end if;
 r:=public.goxion_admin_pago_externo_seleccion_v1(cid,p2,h,'QA pago segundo periodo',op,true,asign);
 if r->>'repetida'<>'true' then raise exception 'New-period replay failed';end if;
 begin
  perform public.goxion_admin_cotizar_pago_externo_seleccion_v1(cid,h,(p2+interval '1 month')::date);
 exception when others then if SQLERRM like '%FIN_PERIODO_NO_DISPONIBLE%' then rejected:=true;else raise;end if;end;
 if not rejected then raise exception 'Unprepared period accepted';end if;
 -- Close the predecessor separately; successor credit must persist.
 select jsonb_agg(jsonb_build_object('origen_tipo','acceso','origen_id',value->>'origen_id','monto_centavos',(value->>'saldo_pendiente_centavos')::bigint,'saldo_esperado_centavos',(value->>'saldo_pendiente_centavos')::bigint))
 into asign from jsonb_array_elements(q->'obligaciones') where value->>'liquidado'='false';
 r:=public.goxion_admin_pago_externo_seleccion_v1(cid,p,h,'QA liquidar periodo anterior',gen_random_uuid(),true,asign);
 if r->>'ok'<>'true' or (select periodo_pendiente from public.clientes where id=cid)<>p2
 or not (select liquidado from public.goxion_b2_cargos where ciclo_id=nextcycle and cliente_acceso_id=a1)
 or (select count(*) from public.pagos where cliente_id=cid and estado='pagado')<>1 then raise exception 'Predecessor closure failed %',r;end if;
end $test$;
