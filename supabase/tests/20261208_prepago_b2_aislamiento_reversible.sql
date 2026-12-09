-- QA: package before B2 activation and another package after B2 starts.
-- No package enters the B2 cargo list, no ordinary receipt is changed.
do $qa$
declare cid uuid:=gen_random_uuid(); sid uuid; rid uuid; pid uuid; c1 uuid:=gen_random_uuid(); c2 uuid:=gen_random_uuid(); a1 uuid; a2 uuid;
 hoy date:=(now() at time zone 'America/Mexico_City')::date; mes date:=date_trunc('month',hoy::timestamp)::date;
 d1 date;d2 date; r jsonb; q jsonb; aid uuid; bid uuid; snap jsonb; ciclo uuid;
begin
 d1:=mes+14;d2:=mes+19;
 insert into public.servicios(nombre,precio,costo,cuentas,limite,tipo_producto,modo_acceso,activo)
 values('QA B2 paquete '||gen_random_uuid(),45,0,3,5,'individual','invitacion',true) returning id into sid;
 insert into public.servicios(nombre,precio,costo,cuentas,limite,tipo_producto,modo_acceso,activo)
 values('QA B2 ordinario '||gen_random_uuid(),50,0,3,5,'individual','invitacion',true) returning id into rid;
 insert into public.clientes(id,clave,folio,nombre,dia_pago,estado,periodo_pendiente,pagos_puntuales)
 values(cid,'QAB'||substr(cid::text,1,8),'QAB'||substr(cid::text,10,4),'QA B2 paquetes',15,'pendiente',mes,0);
 insert into public.promociones_catalogo(servicio_id,nombre,precio_promocional,duracion_periodos,inicio,fin,activa,publicada,adquisicion_habilitada,mecanica,audiencia)
 values(sid,'QA paquete 3 meses',99,3,now()-interval '2 days',now()+interval '20 days',true,true,true,'precio_fijo','todos') returning id into pid;
 insert into public.promocion_items(promocion_id,servicio_id,rol) values(pid,sid,'principal');
 r:=goxion_motor.admin_adquirir_prepago_qa_v1(cid,pid,hoy,1,gen_random_uuid());aid:=(r->>'adquisicion_id')::uuid;
 perform public.goxion_alta_servicio_admin_v1(c1,cid,rid,50);
 perform public.goxion_alta_servicio_admin_v1(c2,cid,rid,50);
 select id into a1 from public.cliente_accesos where cliente_servicio_id=c1 and activo;
 select id into a2 from public.cliente_accesos where cliente_servicio_id=c2 and activo;
 perform public.goxion_guardar_calendario_contrato_borrador(c1,jsonb_build_array(jsonb_build_object('acceso_id',a1,'cobertura_hasta',d1,'dia_corte',15,'precio_centavos',5000,'confirmado',true)),'admin:qa');
 perform public.goxion_guardar_calendario_contrato_borrador(c2,jsonb_build_array(jsonb_build_object('acceso_id',a2,'cobertura_hasta',d2,'dia_corte',20,'precio_centavos',5000,'confirmado',true)),'admin:qa');
 r:=public.goxion_hibrido_plan_transicion_v1(cid,hoy);
 if (r->>'accesos_activos')::int<>2 or (r->>'contratos_con_precio_discrepante')::int<>0 then raise exception 'QA B2 paquete contamina plan %',r;end if;
 r:=public.goxion_b2_activar_cliente(cid,mes,true,'admin:qa');ciclo:=(r->>'ciclo_id')::uuid;
 if ciclo is null or (select count(*) from public.goxion_b2_cargos where ciclo_id=ciclo)<>2 then raise exception 'QA B2 paquete contamina ciclo %',r;end if;
 select jsonb_agg(to_jsonb(b) order by b.id) into snap from public.goxion_b2_cargos b where ciclo_id=ciclo;
 r:=goxion_motor.admin_adquirir_prepago_qa_v1(cid,pid,hoy,1,gen_random_uuid());bid:=(r->>'adquisicion_id')::uuid;
 if bid=aid or (select count(*) from public.cliente_servicios where cliente_id=cid and servicio_id=sid and activo)<>2 then raise exception 'QA B2 alta independiente';end if;
 if snap is distinct from (select jsonb_agg(to_jsonb(b) order by b.id) from public.goxion_b2_cargos b where ciclo_id=ciclo) then raise exception 'QA B2 alta modificó cargos';end if;
 r:=goxion_motor.admin_acreditar_prepago_qa_v1(cid,aid,mes,9900,9900,hoy,'QA pago paquete B2',gen_random_uuid(),true);
 if r->>'cobertura_pagada_hasta'<>(hoy+interval '3 months')::date::text then raise exception 'QA B2 cobertura %',r;end if;
 if snap is distinct from (select jsonb_agg(to_jsonb(b) order by b.id) from public.goxion_b2_cargos b where ciclo_id=ciclo) then raise exception 'QA B2 prepago modificó cargos';end if;
 if exists(select 1 from public.pagos where cliente_id=cid) then raise exception 'QA B2 pago mensual inventado';end if;
end $qa$;
