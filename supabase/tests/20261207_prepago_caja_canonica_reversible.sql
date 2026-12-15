-- Ejecutar en QA exclusivamente. Esta prueba reproduce el defecto ANTES del
-- delta y verifica la caja DESPUÉS. No modifica la apertura 15/dic.
do $qa$
declare
 cid uuid:=gen_random_uuid(); aid uuid:=gen_random_uuid(); op uuid:=gen_random_uuid();
 mes date:=date '2027-03-01'; fecha date:=date '2027-03-07';
 base bigint; r jsonb; old text:='and o.saldo_resultante_centavos=0)'; f text;
begin
 base:=(public.goxion_finanzas_resumen_v1(mes)->>'ingresos_registrados_centavos')::bigint;
 insert into public.clientes(id,clave,folio,nombre,dia_pago,estado,periodo_pendiente,pagos_puntuales)
 values(cid,'QAC'||substr(cid::text,1,8),'QAC'||substr(cid::text,10,4),'QA prepago caja',7,'pendiente',mes,0);
 -- Un recibo mensual legítimo de 100 y un paquete independiente de 99
 -- en el mismo cliente y mes. No crear otro recibo mensual para el paquete.
 insert into public.pagos(cliente_id,fecha,periodo,monto,estado,puntual,notas)
 values(cid,fecha,'marzo de 2027',100,'pagado',true,'QA recibo mensual sintético');
 if public.goxion_periodo_pago_canonico('marzo de 2027') is distinct from mes
 then raise exception 'QA_PREPAGO_PERIODO_FIXTURE';end if;
 insert into goxion_motor.obligaciones_v1(cliente_id,periodo,origen_tipo,origen_id,fecha_vencimiento,base_centavos,
  descuento_centavos,mora_centavos,saldo_pendiente_centavos,liquidado,fecha_snapshot)
 values(cid,mes,'prepago',aid,fecha,9900,0,0,0,true,fecha);
 insert into goxion_motor.operaciones_contables_v1(operation_id,cliente_id,periodo,origen_tipo,origen_id,
  monto_centavos,saldo_esperado_centavos,saldo_resultante_centavos,fecha_snapshot,puntual,nota,actor,respuesta)
 values(op,cid,mes,'prepago',aid,9900,9900,0,fecha,true,'QA caja paquete','qa:fixture',
  '{"ok":true,"contabilidad_real_actualizada":true,"solo_qa":false}');
 insert into public.goxion_admin_pagos_externos_v1(operation_id,cliente_id,periodo,monto_centavos,fecha_pago,evidencia_nota,resultado)
 values(op,cid,mes,9900,fecha,'QA caja paquete',jsonb_build_object('mora_centavos',0,'operaciones',jsonb_build_array(jsonb_build_object('operation_id',op))));
 r:=public.goxion_finanzas_resumen_v1(mes);
 if (r->>'ingresos_registrados_centavos')::bigint-base<>9900
 then raise exception 'QA_PREPAGO_NO_REPRODUJO_DEDUPE';end if;
 -- Same guarded delta as supabase/qa/prepago_caja_canonica_v1.sql.
 select pg_get_functiondef('public.goxion_finanzas_resumen_v1(date)'::regprocedure) into f;
 if length(f)-length(replace(f,old,''))<>length(old)
 then raise exception 'PREPAGO_CAJA_OWNER_DELTA_FAILED';end if;
 execute replace(f,old,'and o.saldo_resultante_centavos=0 and o.origen_tipo in (''mensual'',''acceso''))');
 r:=public.goxion_finanzas_resumen_v1(mes);
 if (r->>'ingresos_registrados_centavos')::bigint-base<>19900
 then raise exception 'QA_PREPAGO_CAJA_DOBLE_O_PERDIDA';end if;
end $qa$;
