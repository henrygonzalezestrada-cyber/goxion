-- Synthetic reversible fixture. Apply prior altas migration first in QA.
begin;
set local statement_timeout='12s';
set local lock_timeout='3s';
do $qa$
declare cid uuid:=gen_random_uuid(); cid2 uuid:=gen_random_uuid(); sid uuid; pid uuid; op uuid:=gen_random_uuid();
 hoy date:=(now() at time zone 'America/Mexico_City')::date;
 p date:=date_trunc('month',hoy)::date;
 r jsonb; r2 jsonb; r3 jsonb; m jsonb; before_pagos int;
begin
 insert into public.servicios(nombre,precio,costo,cuentas,limite,tipo_producto,modo_acceso,activo)
 values('QA DATE PROMO '||gen_random_uuid(),45,0,4,5,'individual','invitacion',true) returning id into sid;
 insert into public.clientes(id,clave,folio,nombre,dia_pago,estado,periodo_pendiente,pagos_puntuales)
 values(cid,'QAP'||substr(cid::text,1,8),'QAP'||substr(cid::text,10,4),'QA DATE PROMO',31,'pendiente',p,0),
 (cid2,'QAP'||substr(cid2::text,1,8),'QAP'||substr(cid2::text,10,4),'QA DATE PROMO OTHER',31,'pendiente',p,0);
 insert into public.promociones_catalogo(servicio_id,nombre,precio_promocional,duracion_periodos,inicio,fin,activa,publicada,adquisicion_habilitada,mecanica,audiencia)
 values(sid,'QA PRIME 3 MESES',99,3,now()-interval '10 days',now()+interval '20 days',true,true,true,'precio_fijo','todos') returning id into pid;
 insert into public.promocion_items(promocion_id,servicio_id,rol) values(pid,sid,'principal');
 select count(*) into before_pagos from public.pagos;
 r:=public.goxion_admin_adquirir_promocion_fecha_v1(cid,pid,hoy-2,op,1);
 r2:=public.goxion_admin_adquirir_promocion_fecha_v1(cid,pid,hoy,gen_random_uuid(),1);
 r3:=public.goxion_admin_adquirir_promocion_fecha_v1(cid,pid,hoy,gen_random_uuid(),1);
 if (r->>'fecha_contratacion')::date<>hoy-2 or (r->>'fecha_fin_cobertura')::date<>(hoy-2+interval '3 months')::date
 or (r2->>'fecha_fin_cobertura')::date<>(hoy+interval '3 months')::date then raise exception 'Bad dates % %',r,r2;end if;
 if r->>'adquisicion_id'=r2->>'adquisicion_id' or r2->>'adquisicion_id'=r3->>'adquisicion_id' then raise exception 'Distinct acquisitions missing';end if;
 if (date '2026-01-31'+interval '1 month')::date<>date '2026-02-28' then raise exception 'Calendar month clamp failed';end if;
 if (select count(*) from public.cliente_servicios where cliente_id=cid and activo and alta_independiente)<>3 then raise exception 'Distinct contracts missing';end if;
 if (select count(*) from public.cliente_accesos where cliente_id=cid and activo)<>3 then raise exception 'Distinct accesses missing';end if;
 if (select count(*) from public.promocion_adquisicion_items i join public.promocion_adquisiciones a on a.id=i.adquisicion_id where a.cliente_id=cid and i.activo)<>3 then raise exception 'Missing linked promotion items';end if;
 if exists(select 1 from public.promocion_adquisiciones where cliente_id=cid and total_promocional_snapshot<>33) then raise exception 'Changed price';end if;
 m:=public.goxion_promociones_periodo(cid,p);
 if (m->>'total_ahorro')::numeric<>36 or jsonb_array_length(m->'detalles')<>3 then raise exception 'Wrong canonical discount %',m;end if;
 m:=goxion_motor.cotizar_obligaciones_v1(cid,hoy);
 if m->>'cobrable'<>'true' or (m->>'total_pendiente_centavos')::int<>9900 then raise exception 'Wrong canonical charge %',m;end if;
 m:=public.goxion_admin_adquirir_promocion_fecha_v1(cid,pid,hoy-2,op,1);
 if m->>'reutilizada'<>'true' or m->>'adquisicion_id'<>r->>'adquisicion_id' then raise exception 'Replay mismatch';end if;
 begin perform public.goxion_admin_adquirir_promocion_fecha_v1(cid,pid,hoy,op,1);
 raise exception 'Accepted changed date';exception when others then if SQLERRM<>'PROMO_ADMIN_CLAVE_REUTILIZADA' then raise;end if;end;
 begin perform public.goxion_admin_adquirir_promocion_fecha_v1(cid2,pid,hoy-2,op,1);
 raise exception 'Accepted wrong owner';exception when others then if SQLERRM<>'PROMO_ADMIN_CLAVE_REUTILIZADA' then raise;end if;end;
 begin perform public.goxion_admin_adquirir_promocion_fecha_v1(cid,pid,hoy+1,gen_random_uuid(),1);
 raise exception 'Accepted future purchase';exception when others then if SQLERRM<>'PROMO_ADMIN_FECHA_INVALIDA' then raise;end if;end;
 m:=public.goxion_promociones_vigencia_contratos_v1(cid);
 if (select count(*) from jsonb_object_keys(m))<>3 or public.goxion_promociones_vigencia_contratos_v1(cid2)<>'{}'::jsonb then raise exception 'Bad read scope %',m;end if;
 if (select count(*) from public.pagos)<>before_pagos then raise exception 'Wrote payment';end if;
 if (select precio from public.servicios where id=sid)<>45 then raise exception 'Base price changed';end if;
end $qa$;

rollback;
