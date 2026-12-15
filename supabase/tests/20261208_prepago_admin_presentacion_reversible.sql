-- QA: same public Admin route presents $99, not $33 or $45 monthly.
do $qa$
declare cid uuid:=gen_random_uuid(); sid uuid; pid uuid; aid uuid; k uuid:=gen_random_uuid();
 h date:=(now() at time zone 'America/Mexico_City')::date; p date:=date_trunc('month',h::timestamp)::date;
 r jsonb; q jsonb; a jsonb;
begin
 insert into public.servicios(nombre,precio,costo,cuentas,limite,tipo_producto,modo_acceso,activo)
 values('QA presentación Prime '||gen_random_uuid(),45,0,3,5,'individual','invitacion',true) returning id into sid;
 insert into public.clientes(id,clave,folio,nombre,dia_pago,estado,periodo_pendiente,pagos_puntuales)
 values(cid,'QAP'||substr(cid::text,1,8),'QAP'||substr(cid::text,10,4),'QA presentación',extract(day from h)::int,'pendiente',p,0);
 insert into public.promociones_catalogo(servicio_id,nombre,precio_promocional,duracion_periodos,inicio,fin,activa,publicada,adquisicion_habilitada,mecanica,audiencia)
 values(sid,'QA paquete 3 meses',99,3,now()-interval '2 days',now()+interval '20 days',true,true,true,'precio_fijo','todos') returning id into pid;
 insert into public.promocion_items(promocion_id,servicio_id,rol) values(pid,sid,'principal');
 r:=public.goxion_admin_adquirir_prepago_v1(cid,pid,h,k,1);aid:=(r->>'adquisicion_id')::uuid;
 if r->>'modelo_cobro'<>'prepago_v1' or r->>'precio_paquete_centavos'<>'9900' then raise exception 'QA adquisición Admin %',r;end if;
 q:=public.goxion_hibrido_contrato_unico_v1(cid,h);
 if q->>'total_prepago_pendiente_centavos'<>'9900' or q->>'total_con_prepagos_centavos'<>'9900'
 or q->'prepagos'->0->>'precio_paquete_centavos'<>'9900' or q->'prepagos'->0->>'cobertura_pagada_hasta' is not null
 then raise exception 'QA proyección paquete pendiente %',q;end if;
 a:=jsonb_build_array(jsonb_build_object('origen_tipo','prepago','origen_id',aid,'monto_centavos',9900,'saldo_esperado_centavos',9900));
 r:=public.goxion_admin_pago_externo_seleccion_v1(cid,p,h,'QA pago real paquete',gen_random_uuid(),true,a);
 q:=public.goxion_hibrido_contrato_unico_v1(cid,h);
 if q->>'total_prepago_pendiente_centavos'<>'0' or q->>'total_con_prepagos_centavos'<>'0'
 or q->'prepagos'->0->>'cobertura_pagada_hasta'<>(h+interval '3 months')::date::text
 then raise exception 'QA proyección paquete liquidado %',q;end if;
 if has_function_privilege('anon','public.goxion_admin_adquirir_prepago_v1(uuid,uuid,date,uuid,integer)','EXECUTE')
 or has_function_privilege('authenticated','public.goxion_admin_adquirir_prepago_v1(uuid,uuid,date,uuid,integer)','EXECUTE')
 then raise exception 'QA permisos adquisición';end if;
end $qa$;
