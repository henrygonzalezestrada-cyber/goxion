-- QA sintética, envolver DDL + test en BEGIN / ROLLBACK. No probar en oficial.
-- Inyecta eventos contables sintéticos (NO usa ni certifica un escritor).
do $qa$
declare
 cid uuid:=gen_random_uuid(); otro uuid:=gen_random_uuid();
 ids uuid[]:=array[gen_random_uuid(),gen_random_uuid(),gen_random_uuid(),gen_random_uuid()];
 aid uuid; i int; inicio date:=date '2026-12-07'; f date;
 p date; r jsonb; total bigint; n int; rechazado bool;
begin
 insert into public.clientes(id,clave,folio,nombre,dia_pago,estado,periodo_pendiente,pagos_puntuales)
 values(cid,'QAP'||substr(cid::text,1,8),'QAP'||substr(cid::text,10,4),'QA prepago cartera',7,'pendiente',inicio-6,0),
 (otro,'QAP'||substr(otro::text,1,8),'QAP'||substr(otro::text,10,4),'QA prepago otra cuenta',7,'pendiente',inicio-6,0);
 for i in 1..4 loop
  aid:=ids[i];f:=case when i=3 then inicio+2 else inicio end;
  insert into public.promocion_adquisiciones(
   id,cliente_id,promocion_revision_snapshot,mecanica_snapshot,nombre_snapshot,titulo_publico_snapshot,badge_snapshot,
   audiencia_snapshot,segmentacion_snapshot,acumulacion_snapshot,subtotal_normal_snapshot,
   total_promocional_snapshot,ahorro_snapshot,periodos_totales,periodos_consumidos,periodo_inicio,periodo_fin,
   estado,origen,operation_id,condiciones_snapshot)
  values(aid,cid,1,case when i=4 then 'combo' else 'precio_fijo' end,'QA paquete 99','QA paquete','QA',
   'todos','{}','{}',135,99,36,3,3,date_trunc('month',f::timestamp)::date,date_trunc('month',f::timestamp)::date+interval '2 months',
   'activa','qa:fixture',gen_random_uuid(),jsonb_build_object('modelo_cobro','prepago_v1','fecha_contratacion',f));
  -- Incluso si un proceso legacy marca periodos_consumidos=3, sin dinero
  -- canónico conciliado la adquisición no adquiere cobertura.
  r:=goxion_motor.cotizar_prepago_adquisicion_v1(cid,aid,f);
  if r->>'cobertura_pagada_hasta' is not null or (r->>'exigible_hoy_centavos')::int<>9900
    or r->>'listo_para_acreditar'<>'false' then raise exception 'QA_PREPAGO_NO_PAGADO %',r;end if;
 end loop;
 -- Cuatro compras de la misma oferta (dos mismo día, una fecha distinta,
 -- una combo), cada identidad independiente. No hay pagos en tabla real.
 for i in 1..4 loop
  aid:=ids[i];f:=case when i=3 then inicio+2 else inicio end;p:=date_trunc('month',f::timestamp)::date;
  insert into goxion_motor.obligaciones_v1(cliente_id,periodo,origen_tipo,origen_id,fecha_vencimiento,base_centavos,
   descuento_centavos,mora_centavos,saldo_pendiente_centavos,liquidado,fecha_snapshot)
  values(cid,p,'prepago',aid,f,9900,0,0,5900,false,f);
  insert into goxion_motor.operaciones_contables_v1(operation_id,cliente_id,periodo,origen_tipo,origen_id,monto_centavos,
   saldo_esperado_centavos,saldo_resultante_centavos,fecha_snapshot,puntual,nota,actor,respuesta)
  values(gen_random_uuid(),cid,p,'prepago',aid,4000,9900,5900,f,true,'QA parcial sintético','qa:fixture',
   '{"ok":true,"contabilidad_real_actualizada":true,"solo_qa":false}');
  r:=goxion_motor.cotizar_prepago_adquisicion_v1(cid,aid,f);
  if r->>'cobertura_pagada_hasta' is not null or (r->>'exigible_hoy_centavos')::int<>5900
  then raise exception 'QA_PREPAGO_PARCIAL %',r;end if;
  if i=2 then continue;end if;
  insert into goxion_motor.operaciones_contables_v1(operation_id,cliente_id,periodo,origen_tipo,origen_id,monto_centavos,
   saldo_esperado_centavos,saldo_resultante_centavos,fecha_snapshot,puntual,nota,actor,respuesta)
  values(gen_random_uuid(),cid,p,'prepago',aid,5900,5900,0,f,true,'QA cierre sintético','qa:fixture',
   '{"ok":true,"contabilidad_real_actualizada":true,"solo_qa":false}');
  update goxion_motor.obligaciones_v1 set saldo_pendiente_centavos=0,liquidado=true
   where cliente_id=cid and periodo=p and origen_tipo='prepago' and origen_id=aid;
  r:=goxion_motor.cotizar_prepago_adquisicion_v1(cid,aid,f+30);
  if (r->>'exigible_hoy_centavos')::int<>0 or r->>'cobertura_pagada_hasta'<>(f+interval '3 months')::date::text
   then raise exception 'QA_PREPAGO_COBERTURA %',r;end if;
 end loop;
 -- Simultaneidad de compras: al terminar el primer paquete se exige sólo
 -- lo debido por las compras correspondientes, nunca por la otra fecha.
 total:=0;
 foreach aid in array ids loop
  r:=goxion_motor.cotizar_prepago_adquisicion_v1(cid,aid,date '2027-03-07');
  total:=total+(r->>'exigible_hoy_centavos')::int;
 end loop;
 if total<>25700 then raise exception 'QA_PREPAGO_MULTIPLES %',total;end if;
 -- Siguiente paquete completo tras pago previo. No se crea otro cargo
 -- después de una renovación vencida no liquidada.
 aid:=ids[1];p:=date '2027-03-01';
 insert into goxion_motor.obligaciones_v1(cliente_id,periodo,origen_tipo,origen_id,fecha_vencimiento,base_centavos,
   descuento_centavos,mora_centavos,saldo_pendiente_centavos,liquidado,fecha_snapshot)
 values(cid,p,'prepago',aid,date '2027-03-07',9900,0,0,9900,false,date '2027-03-07');
 r:=goxion_motor.cotizar_prepago_adquisicion_v1(cid,aid,date '2027-06-07');
 if (r->>'exigible_hoy_centavos')::int<>9900 or r->>'proximo_cobro'<>'2027-03-07'
 then raise exception 'QA_PREPAGO_SIN_DOBLE_CARGO %',r;end if;
 -- No reconocer la liquidación por un flag sin respaldo de operaciones.
 begin
  update goxion_motor.obligaciones_v1 set saldo_pendiente_centavos=0,liquidado=true
   where cliente_id=cid and periodo=p and origen_tipo='prepago' and origen_id=aid;
  perform goxion_motor.cotizar_prepago_adquisicion_v1(cid,aid,date '2027-03-07');
  raise exception 'QA_PREPAGO_FALSO_PAGO_ACEPTADO';
 exception when others then
  if SQLERRM<>'PREPAGO_CARTERA_REQUIERE_CONCILIACION' then raise;end if;
 end;
 -- No permitir que una renovación posterior o un cargo duplicado oculte
 -- la renovación todavía pendiente; el ledger tiene clave única.
 begin
  insert into goxion_motor.obligaciones_v1(cliente_id,periodo,origen_tipo,origen_id,fecha_vencimiento,base_centavos,
   descuento_centavos,mora_centavos,saldo_pendiente_centavos,liquidado,fecha_snapshot)
  values(cid,date '2027-06-01','prepago',aid,date '2027-06-07',9900,0,0,9900,false,date '2027-06-07');
  perform goxion_motor.cotizar_prepago_adquisicion_v1(cid,aid,date '2027-06-07');
  raise exception 'QA_PREPAGO_CARGO_SALTADO_ACEPTADO';
 exception when others then
  if SQLERRM<>'PREPAGO_CARTERA_REQUIERE_CONCILIACION' then raise;end if;
 end;
 -- Un pago de renovación íntegro extiende tres meses, aunque se capture
 -- después de la vigencia (fecha snapshot efectiva acreditada).
 insert into goxion_motor.operaciones_contables_v1(operation_id,cliente_id,periodo,origen_tipo,origen_id,monto_centavos,
   saldo_esperado_centavos,saldo_resultante_centavos,fecha_snapshot,puntual,nota,actor,respuesta)
 values(gen_random_uuid(),cid,p,'prepago',aid,9900,9900,0,date '2027-03-07',true,'QA renovación sintética','qa:fixture',
   '{"ok":true,"contabilidad_real_actualizada":true,"solo_qa":false}');
 update goxion_motor.obligaciones_v1 set saldo_pendiente_centavos=0,liquidado=true
   where cliente_id=cid and periodo=p and origen_tipo='prepago' and origen_id=aid;
 r:=goxion_motor.cotizar_prepago_adquisicion_v1(cid,aid,date '2027-04-01');
 if r->>'cobertura_pagada_hasta'<>'2027-06-07' or r->>'proximo_cobro'<>'2027-06-07'
  or (r->>'exigible_hoy_centavos')::int<>0 or (r->>'importe_proximo_centavos')::int<>9900
 then raise exception 'QA_PREPAGO_RENOVACION_COMPLETA %',r;end if;
 -- Una cancelación de un paquete con abono parcial no puede esconder la deuda.
 begin
  update public.promocion_adquisiciones set estado='cancelada' where id=ids[2];
  perform goxion_motor.cotizar_prepago_adquisicion_v1(cid,ids[2],inicio);
  raise exception 'QA_PREPAGO_CANCELACION_OCULTA_DEUDA';
 exception when others then
  if SQLERRM<>'PREPAGO_CANCELACION_SALDO_PENDIENTE' then raise;end if;
 end;
 -- Cancelación: conservar cobertura ya ganada, sin cobro futuro.
 update public.promocion_adquisiciones set estado='cancelada' where id=ids[3];
 r:=goxion_motor.cotizar_prepago_adquisicion_v1(cid,ids[3],date '2027-01-01');
 if r->>'cobertura_pagada_hasta'<>'2027-03-09' or r->>'proximo_cobro' is not null
 then raise exception 'QA_PREPAGO_CANCELACION %',r;end if;
 -- No exponer otras cuentas o legacy como si tuvieran un prepago.
 begin
  perform goxion_motor.cotizar_prepago_adquisicion_v1(otro,ids[1],inicio);
  raise exception 'QA_PREPAGO_CRUCE_CUENTA';
 exception when others then if SQLERRM<>'PREPAGO_ADQUISICION_NO_CONCILIADA' then raise;end if;end;
 begin
  update public.promocion_adquisiciones set condiciones_snapshot='{}' where id=ids[4];
  perform goxion_motor.cotizar_prepago_adquisicion_v1(cid,ids[4],inicio);
  raise exception 'QA_PREPAGO_LEGACY_CONVERTIDO';
 exception when others then if SQLERRM<>'PREPAGO_ADQUISICION_NO_CONCILIADA' then raise;end if;end;
 -- Operación posterior a fecha efectiva no se atribuye a una fecha anterior.
 begin
  perform goxion_motor.cotizar_prepago_adquisicion_v1(cid,ids[3],inicio);
  raise exception 'QA_PREPAGO_PAGO_FUTURO_ACEPTADO';
 exception when others then if SQLERRM<>'PREPAGO_OPERACIONES_REQUIEREN_CONCILIACION' then raise;end if;end;
 if exists(select 1 from public.pagos where cliente_id in (cid,otro))
 then raise exception 'QA_PREPAGO_ESCRITURA_PAGOS';end if;
end $qa$;
