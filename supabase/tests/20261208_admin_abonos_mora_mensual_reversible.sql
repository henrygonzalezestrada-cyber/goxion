-- Isolated synthetic QA, run in rollback transaction.
do $test$
declare
 cid uuid:=gen_random_uuid(); sid uuid; h date:=(now() at time zone 'America/Mexico_City')::date;
 vence date:=h-1; p date:=date_trunc('month',h-1)::date; q jsonb; r jsonb; a jsonb; op uuid;
begin
 insert into public.servicios(nombre,precio,costo,cuentas,limite,tipo_producto,modo_acceso,activo)
 values('QA mora mensual '||gen_random_uuid(),100,0,4,4,'individual','invitacion',true) returning id into sid;
 insert into public.clientes(id,clave,folio,nombre,dia_pago,estado,periodo_pendiente,pagos_puntuales)
 values(cid,'QAM'||substr(cid::text,1,8),'QAM'||substr(cid::text,10,4),'QA MORA COMPONENTES',extract(day from vence)::int,'pendiente',p,0);
 insert into public.cliente_servicios(cliente_id,servicio_id,nombre,monto,activo,created_at,updated_at)
 values(cid,sid,'QA mensual',100,true,(h-4)::timestamp,(h-4)::timestamp);
 q:=public.goxion_admin_cotizar_pago_externo_seleccion_v1(cid,h,p);
 if (q->>'total_pendiente_centavos')::bigint<>10500 or q->'obligaciones'->0->>'admite_abono'<>'true' then raise exception 'Quote with known mora incorrect %',q;end if;
 a:=jsonb_build_array(jsonb_build_object('origen_tipo','mensual','origen_id',cid,'monto_centavos',4000,'saldo_esperado_centavos',10500));
 op:=gen_random_uuid();
 r:=public.goxion_admin_pago_externo_seleccion_v1(cid,p,h,'QA mora abono principal',op,true,a);
 if r->>'mora_centavos'<>'0' or not exists(select 1 from public.pagos_parciales where cliente_id=cid and activo and principal_restante_centavos=6000 and mora_restante_centavos=500 and mora_generada_centavos=500) then raise exception 'Initial partial split invalid %',r;end if;
 q:=public.goxion_admin_cotizar_pago_externo_seleccion_v1(cid,h,p);
 if (q->>'total_pendiente_centavos')::bigint<>6500 or (q->'obligaciones'->0->>'mora_centavos')::bigint<>500 then raise exception 'Retained mora lost %',q;end if;
 q:=goxion_motor.cotizar_obligaciones_periodo_v1(cid,h+1,p);
 if (q->>'total_pendiente_centavos')::bigint<>6800 or (q->'obligaciones'->0->>'mora_centavos')::bigint<>800 then raise exception 'Next day accrual incorrect %',q;end if;
 a:=jsonb_build_array(jsonb_build_object('origen_tipo','mensual','origen_id',cid,'monto_centavos',6200,'saldo_esperado_centavos',6500));
 r:=public.goxion_admin_pago_externo_seleccion_v1(cid,p,h,'QA mora segundo abono',gen_random_uuid(),true,a);
 if r->>'mora_centavos'<>'200' or not exists(select 1 from public.pagos_parciales where cliente_id=cid and activo and principal_restante_centavos=0 and mora_restante_centavos=300) then raise exception 'Second partial split invalid %',r;end if;
 q:=goxion_motor.cotizar_obligaciones_periodo_v1(cid,h+20,p);
 if (q->>'total_pendiente_centavos')::bigint<>300 or (q->'obligaciones'->0->>'mora_centavos')::bigint<>300 then raise exception 'Mora on mora incorrectly compounded %',q;end if;
 a:=jsonb_build_array(jsonb_build_object('origen_tipo','mensual','origen_id',cid,'monto_centavos',300,'saldo_esperado_centavos',300));
 r:=public.goxion_admin_pago_externo_seleccion_v1(cid,p,h,'QA cerrar mora pendiente',gen_random_uuid(),true,a);
 if r->>'mora_centavos'<>'300' or (select sum((resultado->>'mora_centavos')::bigint) from public.goxion_admin_pagos_externos_v1 where cliente_id=cid)<>500
 or (select sum(monto_centavos) from public.goxion_admin_pagos_externos_v1 where cliente_id=cid)<>10500
 or (select count(*) from public.pagos where cliente_id=cid and estado='pagado')<>1 then raise exception 'Final allocation incorrect %',r;end if;
end $test$;
