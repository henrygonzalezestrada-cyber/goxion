-- Isolated QA: after prepago modules and acquisition owner delta. Roll back.
do $qa$
declare cid uuid:=gen_random_uuid(); sid uuid; rid uuid; pid uuid; op uuid:=gen_random_uuid();
 hoy date:=(now() at time zone 'America/Mexico_City')::date; mes date:=date_trunc('month',hoy::timestamp)::date;
 a uuid; b uuid; r jsonb; q jsonb;
begin
 insert into public.servicios(nombre,precio,costo,cuentas,limite,tipo_producto,modo_acceso,activo)
 values('QA paquete '||gen_random_uuid(),45,0,3,5,'individual','invitacion',true) returning id into sid;
 insert into public.servicios(nombre,precio,costo,cuentas,limite,tipo_producto,modo_acceso,activo)
 values('QA mensual '||gen_random_uuid(),50,0,3,5,'individual','invitacion',true) returning id into rid;
 insert into public.clientes(id,clave,folio,nombre,dia_pago,estado,periodo_pendiente,pagos_puntuales)
 values(cid,'QAR'||substr(cid::text,1,8),'QAR'||substr(cid::text,10,4),'QA independiente',extract(day from hoy)::int,'pendiente',mes,0);
 insert into public.cliente_servicios(cliente_id,servicio_id,nombre,monto,activo)
 select cid,id,nombre,precio,true from public.servicios where id=rid;
 insert into public.promociones_catalogo(servicio_id,nombre,precio_promocional,duracion_periodos,inicio,fin,activa,publicada,adquisicion_habilitada,mecanica,audiencia)
 values(sid,'QA paquete 3 meses',99,3,now()-interval '2 days',now()+interval '20 days',true,true,true,'precio_fijo','todos') returning id into pid;
 insert into public.promocion_items(promocion_id,servicio_id,rol) values(pid,sid,'principal');
 r:=goxion_motor.admin_adquirir_prepago_qa_v1(cid,pid,hoy,1,op);a:=(r->>'adquisicion_id')::uuid;
 if r->>'precio_paquete_centavos'<>'9900' or (r->>'subtotal_normal')::numeric<>135 or (r->>'total_promocional')::numeric<>99 then raise exception 'QA_PRECIO_PAQUETE %',r;end if;
 q:=goxion_motor.cotizar_prepago_adquisicion_v1(cid,a,hoy);
 if q->>'cobertura_pagada_hasta' is not null or q->>'exigible_hoy_centavos'<>'9900' then raise exception 'QA_PREPAGO_SIN_PAGO %',q;end if;
 r:=goxion_motor.admin_adquirir_prepago_qa_v1(cid,pid,hoy,1,op);
 if r->>'repetida'<>'true' or r->>'adquisicion_id'<>a::text then raise exception 'QA_ADQ_REPLAY %',r;end if;
 r:=goxion_motor.admin_adquirir_prepago_qa_v1(cid,pid,hoy,1,gen_random_uuid());b:=(r->>'adquisicion_id')::uuid;
 if b=a or (select count(*) from public.cliente_servicios where cliente_id=cid and servicio_id=sid and activo)<>2 then raise exception 'QA_ADQ_DUPLICADA';end if;
 q:=goxion_motor.cotizar_obligaciones_v1(cid,hoy);
 if q->>'total_pendiente_centavos'<>'5000' then raise exception 'QA_PREPAGO_CONTAMINA_MENSUAL %',q;end if;
 if exists(select 1 from public.pagos where cliente_id=cid) then raise exception 'QA_PAGO_INVENTADO';end if;
 r:=goxion_motor.admin_acreditar_prepago_qa_v1(cid,a,mes,9900,9900,hoy,'QA pago confirmado',gen_random_uuid(),true);
 if r->>'cobertura_pagada_hasta'<>(hoy+interval '3 months')::date::text then raise exception 'QA_COBERTURA %',r;end if;
 q:=goxion_motor.cotizar_prepago_adquisicion_v1(cid,b,hoy);
 if q->>'cobertura_pagada_hasta' is not null or q->>'exigible_hoy_centavos'<>'9900' then raise exception 'QA_ADQ_OTRA_COBERTURA';end if;
 update public.promociones_catalogo set precio_promocional=110,revision=2 where id=pid;
 q:=goxion_motor.cotizar_prepago_adquisicion_v1(cid,a,hoy+1);
 if q->>'precio_paquete_centavos'<>'9900' or q->>'exigible_hoy_centavos'<>'0' then raise exception 'QA_PRECIO_NO_CONGELADO %',q;end if;
end $qa$;
