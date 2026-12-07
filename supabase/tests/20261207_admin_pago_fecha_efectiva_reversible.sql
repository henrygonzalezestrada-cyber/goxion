-- Synthetic QA only. Begin/rollback around all SQL. No real payment.
do $test$
declare
  hoy date:=(now() at time zone 'America/Mexico_City')::date;
  vence date:=hoy-3; p date:=date_trunc('month',hoy-3)::date;
  previo timestamptz:=((hoy-5)::timestamp at time zone 'America/Mexico_City');
  cid uuid; sid uuid; s1 uuid; s2 uuid; a1 uuid; a2 uuid; ciclo uuid;
  q jsonb; q2 jsonb; r jsonb; op uuid; oldq jsonb; v_total bigint; v_mora bigint; rejected boolean;
begin
 insert into public.servicios(nombre,precio,costo,cuentas,limite,tipo_producto,modo_acceso,activo)
 values('QA Fecha de pago '||gen_random_uuid(),100,0,4,4,'individual','invitacion',true) returning id into sid;
 for n in 1..3 loop
  cid:=gen_random_uuid();
  insert into public.clientes(id,clave,folio,nombre,dia_pago,estado,periodo_pendiente,pagos_puntuales)
   values(cid,'QAF'||substr(cid::text,1,8),'QAF'||substr(cid::text,10,4),'QA FECHA EFECTIVA',extract(day from vence)::int,'pendiente',p,case when n=3 then 4 else 0 end);
  insert into public.cliente_servicios(cliente_id,servicio_id,nombre,monto,activo,created_at,updated_at)
   values(cid,sid,'QA mensual',100,true,previo,previo) returning id into s1;
  -- Date cannot be advanced or attributed to a different pending period.
  rejected:=false;
  begin perform public.goxion_admin_cotizar_pago_externo_fecha_v1(cid,hoy+1);
  exception when others then if SQLERRM like '%FIN_FECHA_PAGO_INVALIDA%' then rejected:=true;else raise;end if;end;
  if not rejected then raise exception 'Accepted future payment date';end if;
  rejected:=false;
  begin perform public.goxion_admin_cotizar_pago_externo_fecha_v1(cid,p-1);
  exception when others then if SQLERRM like '%FIN_FECHA_ANTES_PERIODO%' then rejected:=true;else raise;end if;end;
  if not rejected then raise exception 'Accepted previous period date';end if;
  -- Direct canonical requests cannot impersonate the audited wrapper.
  rejected:=false;
  begin perform goxion_motor.aprobar_con_efectos_v1(cid,p,'mensual',cid,gen_random_uuid(),10000,10000,vence,true,'QA bypass','admin:pago-externo-v1');
  exception when others then if SQLERRM like '%MOTOR_V1_COTIZACION_FUERA_DE_FECHA%' then rejected:=true;else raise;end if;end;
  if not rejected then raise exception 'Historical writer bypass accepted';end if;
  -- Assert historical quote uses the actual date and official loyalty policy.
  q:=public.goxion_admin_cotizar_pago_externo_fecha_v1(cid,vence);
  if (q->>'total_pendiente_centavos')::int <>(case when n=3 then 9700 else 10000 end)
   or q->>'fecha_calculo'<>vence::text then raise exception 'Quote at cutoff unexpected %',q;end if;
  q2:=public.goxion_admin_cotizar_pago_externo_fecha_v1(cid,vence+1);
  if (q2->>'total_pendiente_centavos')::int<>10500 or (q2->'obligaciones'->0->>'mora_centavos')::int<>500 then raise exception 'Next day quote unexpected %',q2;end if;
  oldq:=public.goxion_admin_cotizar_pago_externo_v1(cid);
  if (oldq->>'total_pendiente_centavos')::int<>11500 then raise exception 'Today quote unexpected %',oldq;end if;
  if n=2 then q:=q2;end if;
  v_total:=(q->>'total_pendiente_centavos')::bigint;
  -- Today's stale amount is rejected, with no write.
  rejected:=false;
  begin
    perform public.goxion_admin_pago_externo_v1(cid,p,11500,(q->>'fecha_calculo')::date,'QA comprobante ficticio',gen_random_uuid(),true);
  exception when others then if SQLERRM like '%FIN_SALDO_O_PERIODO_DESACTUALIZADO%' then rejected:=true;else raise;end if;end;
  if not rejected or exists(select 1 from public.pagos where cliente_id=cid) then raise exception 'Accepted stale amount';end if;
  if n=1 then
   rejected:=false;
   begin
    update public.cliente_servicios set updated_at=now() where id=s1;
    perform public.goxion_admin_cotizar_pago_externo_fecha_v1(cid,vence);
    raise exception 'Unsafe change accepted';
   exception when others then if SQLERRM like '%FIN_FECHA_REQUIERE_CONCILIACION%' then rejected:=true;else raise;end if;end;
   if not rejected then raise exception 'Newer contractual change not blocked';end if;
  end if;
  op:=gen_random_uuid();
  r:=public.goxion_admin_pago_externo_v1(cid,p,v_total,(q->>'fecha_calculo')::date,'QA comprobante ficticio',op,true);
  v_mora:=case when n=2 then 500 else 0 end;
  if r->>'ok'<>'true' or (r->>'mora_centavos')::bigint<>v_mora then raise exception 'External payment wrong %',r;end if;
  if not exists(select 1 from public.goxion_admin_pagos_externos_v1 where operation_id=op and fecha_pago=(q->>'fecha_calculo')::date and monto_centavos=v_total)
   or (select count(*) from public.pagos where cliente_id=cid and estado='pagado')<>1
   or (select pagos_puntuales from public.clientes where id=cid)<>(case when n=3 then 5 when n=2 then 0 else 1 end)
   then raise exception 'Audit/loyalty incorrect';end if;
  r:=public.goxion_admin_pago_externo_v1(cid,p,v_total,(q->>'fecha_calculo')::date,'QA comprobante ficticio',op,true);
  if r->>'repetida'<>'true' then raise exception 'Replay not idempotent';end if;
 end loop;

 -- B2 same date in one period; official writer calculates mora as of actual date.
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
 rejected:=false;
 begin
  update public.goxion_b2_cargos set mora_calculada_hasta=hoy where ciclo_id=ciclo;
  perform public.goxion_admin_cotizar_pago_externo_fecha_v1(cid,vence+1);
  raise exception 'Unsafe B2 rewind accepted';
 exception when others then if SQLERRM like '%FIN_FECHA_REQUIERE_CONCILIACION%' then rejected:=true;else raise;end if;end;
 if not rejected then raise exception 'Materialized later date not blocked';end if;
 q:=public.goxion_admin_cotizar_pago_externo_fecha_v1(cid,vence+1);
 if (q->>'total_pendiente_centavos')::bigint<>20500 then raise exception 'B2 quote incorrect %',q;end if;
 op:=gen_random_uuid();
 r:=public.goxion_admin_pago_externo_v1(cid,p,20500,vence+1,'QA comprobante ficticio B2',op,true);
 if r->>'ok'<>'true' or (r->>'mora_centavos')::bigint<>500 or
  (select sum(aplicado_mora_centavos) from public.goxion_b2_abonos_aprobados where cliente_id=cid)<>500 or
  (select count(*) from public.pagos where cliente_id=cid and estado='pagado')<>1
 then raise exception 'B2 payment incorrect %',r;end if;
 r:=public.goxion_admin_pago_externo_v1(cid,p,20500,vence+1,'QA comprobante ficticio B2',op,true);
 if r->>'repetida'<>'true' then raise exception 'B2 replay failed';end if;
end $test$;
