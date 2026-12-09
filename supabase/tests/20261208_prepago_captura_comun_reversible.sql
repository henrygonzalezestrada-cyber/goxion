-- QA: common Admin financial capture, monthly plus 2 independent packages.
-- The high synthetic client UUID forces both pkg operations before the monthly one.
do $qa$
declare cid uuid:='ffffffff-ffff-4fff-bfff-ffffffffffff'; sid uuid; rid uuid; pid uuid; aid uuid; bid uuid;
 h date:=(now() at time zone 'America/Mexico_City')::date; p date:=date_trunc('month',h::timestamp)::date;
 r jsonb; q jsonb; a jsonb; key uuid:=gen_random_uuid();
begin
 insert into public.servicios(nombre,precio,costo,cuentas,limite,tipo_producto,modo_acceso,activo)
 values('QA captura paquete '||gen_random_uuid(),45,0,3,5,'individual','invitacion',true) returning id into sid;
 insert into public.servicios(nombre,precio,costo,cuentas,limite,tipo_producto,modo_acceso,activo)
 values('QA captura mensual '||gen_random_uuid(),50,0,3,5,'individual','invitacion',true) returning id into rid;
 insert into public.clientes(id,clave,folio,nombre,dia_pago,estado,periodo_pendiente,pagos_puntuales)
 values(cid,'QAM'||substr(cid::text,1,8),'QAM'||substr(cid::text,10,4),'QA captura conjunta',extract(day from h)::int,'pendiente',p,0);
 insert into public.cliente_servicios(cliente_id,servicio_id,nombre,monto,activo)
 select cid,id,nombre,precio,true from public.servicios where id=rid;
 insert into public.promociones_catalogo(servicio_id,nombre,precio_promocional,duracion_periodos,inicio,fin,activa,publicada,adquisicion_habilitada,mecanica,audiencia)
 values(sid,'QA paquete 3 meses',99,3,now()-interval '2 days',now()+interval '20 days',true,true,true,'precio_fijo','todos') returning id into pid;
 insert into public.promocion_items(promocion_id,servicio_id,rol) values(pid,sid,'principal');
 r:=goxion_motor.admin_adquirir_prepago_qa_v1(cid,pid,h,1,gen_random_uuid());aid:=(r->>'adquisicion_id')::uuid;
 r:=goxion_motor.admin_adquirir_prepago_qa_v1(cid,pid,h,1,gen_random_uuid());bid:=(r->>'adquisicion_id')::uuid;
 q:=public.goxion_admin_cotizar_pago_externo_seleccion_v1(cid,h,p);
 if q->>'total_pendiente_centavos'<>'24800' or jsonb_array_length(q->'obligaciones')<>3 then raise exception 'QA cotización común %',q;end if;
 a:=jsonb_build_array(jsonb_build_object('origen_tipo','mensual','origen_id',cid,'monto_centavos',5000,'saldo_esperado_centavos',5000),
 jsonb_build_object('origen_tipo','prepago','origen_id',aid,'monto_centavos',9900,'saldo_esperado_centavos',9900),
 jsonb_build_object('origen_tipo','prepago','origen_id',bid,'monto_centavos',4000,'saldo_esperado_centavos',9900));
 r:=public.goxion_admin_pago_externo_seleccion_v1(cid,p,h,'QA evidencia de cobro conjunto',key,true,a);
 if r->>'monto_centavos'<>'18900' or r->>'mora_centavos'<>'0' or jsonb_array_length(r->'operaciones')<>3 then raise exception 'QA captura común %',r;end if;
 r:=public.goxion_admin_pago_externo_seleccion_v1(cid,p,h,'QA evidencia de cobro conjunto',key,true,a);
 if r->>'repetida'<>'true' then raise exception 'QA replay común';end if;
 q:=public.goxion_admin_cotizar_pago_externo_seleccion_v1(cid,h,p);
 if q->>'total_pendiente_centavos'<>'5900' or jsonb_array_length(q->'obligaciones')<>1 or q->'obligaciones'->0->>'origen_id'<>bid::text then raise exception 'QA saldo exclusivo paquete %',q;end if;
 if (select count(*) from public.pagos where cliente_id=cid and estado='pagado')<>1
 or (select monto from public.pagos where cliente_id=cid and estado='pagado')<>50
 or (select count(*) from public.goxion_admin_pagos_externos_v1 where cliente_id=cid)<>1 then raise exception 'QA recibo duplicado';end if;
end $qa$;

-- Pure prepaid account, actual receipt on the day after contracting,
-- and multiple partials. The package anchor must not shift with payment.
do $qa$
declare cid uuid:=gen_random_uuid(); sid uuid; pid uuid; aid uuid;
 h date:=(now() at time zone 'America/Mexico_City')::date; inicio date; p date;
 r jsonb; q jsonb; a jsonb; k uuid:=gen_random_uuid();
begin
 inicio:=h-1;p:=date_trunc('month',inicio::timestamp)::date;
 insert into public.servicios(nombre,precio,costo,cuentas,limite,tipo_producto,modo_acceso,activo)
 values('QA prepago tardío '||gen_random_uuid(),45,0,3,5,'individual','invitacion',true) returning id into sid;
 insert into public.clientes(id,clave,folio,nombre,dia_pago,estado,periodo_pendiente,pagos_puntuales)
 values(cid,'QAL'||substr(cid::text,1,8),'QAL'||substr(cid::text,10,4),'QA prepago tardío',extract(day from h)::int,'pendiente',date_trunc('month',h::timestamp)::date,0);
 insert into public.promociones_catalogo(servicio_id,nombre,precio_promocional,duracion_periodos,inicio,fin,activa,publicada,adquisicion_habilitada,mecanica,audiencia)
 values(sid,'QA paquete 3 meses',99,3,now()-interval '3 days',now()+interval '20 days',true,true,true,'precio_fijo','todos') returning id into pid;
 insert into public.promocion_items(promocion_id,servicio_id,rol) values(pid,sid,'principal');
 r:=goxion_motor.admin_adquirir_prepago_qa_v1(cid,pid,inicio,1,gen_random_uuid());aid:=(r->>'adquisicion_id')::uuid;
 q:=public.goxion_admin_cotizar_pago_externo_seleccion_v1(cid,h,null);
 if q->>'modo'<>'prepago' or q->>'periodo'<>p::text or q->>'total_pendiente_centavos'<>'9900' then raise exception 'QA sin mensual %',q;end if;
 a:=jsonb_build_array(jsonb_build_object('origen_tipo','prepago','origen_id',aid,'monto_centavos',4000,'saldo_esperado_centavos',9900));
 r:=public.goxion_admin_pago_externo_seleccion_v1(cid,p,inicio,'QA pago inicial parcial',k,true,a);
 if r->>'mora_centavos'<>'0' then raise exception 'QA mora prepago';end if;
 q:=public.goxion_admin_cotizar_pago_externo_seleccion_v1(cid,h,p);
 if q->>'total_pendiente_centavos'<>'5900' then raise exception 'QA prepago saldo tardío %',q;end if;
 a:=jsonb_build_array(jsonb_build_object('origen_tipo','prepago','origen_id',aid,'monto_centavos',5900,'saldo_esperado_centavos',5900));
 r:=public.goxion_admin_pago_externo_seleccion_v1(cid,p,h,'QA complemento posterior',gen_random_uuid(),true,a);
 q:=goxion_motor.cotizar_prepago_adquisicion_v1(cid,aid,h);
 if q->>'cobertura_pagada_hasta'<>(inicio+interval '3 months')::date::text or q->>'exigible_hoy_centavos'<>'0' then raise exception 'QA prepago ancla alterada %',q;end if;
 if (select count(*) from goxion_motor.operaciones_contables_v1 where cliente_id=cid and origen_tipo='prepago' and puntual)<>1
 or (select count(*) from goxion_motor.operaciones_contables_v1 where cliente_id=cid and origen_tipo='prepago' and not puntual)<>1
 or exists(select 1 from public.pagos where cliente_id=cid) then raise exception 'QA prepago puntualidad o recibo falso';end if;
end $qa$;
