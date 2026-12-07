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
 -- Henry clarified that a fixed-duration package is paid in advance. The
 -- old 33/month fixture is no longer a valid success condition.
 -- This writer must not create monthly charges for a prepaid package.
 begin
   perform public.goxion_admin_adquirir_promocion_fecha_v1(cid,pid,hoy-2,op,1);
   raise exception 'PREPAGO_ACEPTO_MENSUALIDADES';
 exception when others then
   if SQLERRM<>'PROMO_ADMIN_PREPAGO_REQUIERE_INTEGRACION' then raise;end if;
 end;
 if exists(select 1 from public.cliente_servicios where cliente_id=cid) or
    exists(select 1 from public.promocion_adquisiciones where cliente_id=cid)
 then raise exception 'PREPAGO_ESCRITURA_PARCIAL';end if;
 if (select count(*) from public.pagos)<>before_pagos then raise exception 'Wrote payment';end if;
 if (select precio from public.servicios where id=sid)<>45 then raise exception 'Base price changed';end if;
end $qa$;

rollback;
