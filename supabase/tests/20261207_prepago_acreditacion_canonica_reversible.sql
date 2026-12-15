-- Sólo QA: ejecutar tras los dos borradores y calendario, con rollback.
do $qa$
declare cid uuid:=gen_random_uuid();aid uuid:=gen_random_uuid();op uuid:=gen_random_uuid();
 hoy date:=(now() at time zone 'America/Mexico_City')::date;
 inicio date;p date;r jsonb; q jsonb; op2 uuid:=gen_random_uuid();op3 uuid:=gen_random_uuid();
begin
 -- La primera compra y los abonos son retrospectivos; el tercer mes
 -- vence hoy. No cambiar la fecha de corte ni el período mensual.
 inicio:=(hoy-interval '3 months')::date;
 p:=date_trunc('month',inicio::timestamp)::date;
 insert into public.clientes(id,clave,folio,nombre,dia_pago,estado,periodo_pendiente,pagos_puntuales)
 values(cid,'QAW'||substr(cid::text,1,8),'QAW'||substr(cid::text,10,4),'QA prepago acreditación',15,'pendiente',date_trunc('month',hoy::timestamp)::date,4);
 insert into public.promocion_adquisiciones(id,cliente_id,promocion_revision_snapshot,mecanica_snapshot,nombre_snapshot,titulo_publico_snapshot,badge_snapshot,
  audiencia_snapshot,segmentacion_snapshot,acumulacion_snapshot,subtotal_normal_snapshot,total_promocional_snapshot,ahorro_snapshot,
  periodos_totales,periodos_consumidos,periodo_inicio,periodo_fin,estado,origen,operation_id,condiciones_snapshot)
 values(aid,cid,1,'precio_fijo','QA paquete','QA paquete','QA','todos','{}','{}',135,99,36,3,0,p,p+interval '2 months','activa','qa:fixture',
  gen_random_uuid(),jsonb_build_object('modelo_cobro','prepago_v1','fecha_contratacion',inicio));
 -- Un llamante que intenta saltarse la atestación no acredita dinero.
 begin
  perform goxion_motor.aprobar_con_efectos_v1(cid,p,'prepago',aid,op,4000,9900,inicio,true,'QA comprobante','admin:prepago-v1');
  raise exception 'QA_PREPAGO_BYPASS';
 exception when others then if SQLERRM<>'PREPAGO_ACREDITACION_NO_ATESTADA' then raise;end if;end;
 begin
  perform goxion_motor.admin_acreditar_prepago_qa_v1(cid,aid,p,4000,9900,inicio,'QA comprobante parcial',op,false);
  raise exception 'QA_PREPAGO_SIN_CONFIRMACION';
 exception when others then if SQLERRM<>'FIN_PAGO_EXTERNO_DATOS_INVALIDOS' then raise;end if;end;
 r:=goxion_motor.admin_acreditar_prepago_qa_v1(cid,aid,p,4000,9900,inicio,'QA comprobante parcial',op,true);
 if (r->>'saldo_restante_centavos')::int<>5900 or r->>'cobertura_pagada_hasta' is not null
 then raise exception 'QA_PREPAGO_ACREDITACION_PARCIAL %',r;end if;
 r:=goxion_motor.admin_acreditar_prepago_qa_v1(cid,aid,p,4000,9900,inicio,'QA comprobante parcial',op,true);
 if r->>'repetida'<>'true' then raise exception 'QA_PREPAGO_REPLAY';end if;
 -- La misma evidencia no puede convertirse en pago de otra clase.
 begin
  perform public.goxion_admin_pago_externo_v1(cid,p,4000,inicio,'QA comprobante parcial',op,true);
  raise exception 'QA_PREPAGO_REPLAY_MENSUAL';
 exception when others then if SQLERRM<>'FIN_CLAVE_REUTILIZADA' then raise;end if;end;

 begin
  perform goxion_motor.admin_acreditar_prepago_qa_v1(cid,aid,p,4900,9900,inicio,'QA comprobante parcial',op,true);
  raise exception 'QA_PREPAGO_REPLAY_DIFERENTE';
 exception when others then if SQLERRM<>'FIN_CLAVE_REUTILIZADA' then raise;end if;end;
 begin
  perform goxion_motor.admin_acreditar_prepago_qa_v1(cid,aid,p,5900,9900,inicio,'QA comprobante final',op2,true);
  raise exception 'QA_PREPAGO_SALDO_ANTIGUO_ACEPTADO';
 exception when others then if SQLERRM<>'FIN_SALDO_O_PERIODO_DESACTUALIZADO' then raise;end if;end;
 r:=goxion_motor.admin_acreditar_prepago_qa_v1(cid,aid,p,5900,5900,inicio,'QA comprobante final',op2,true);
 if r->>'cobertura_pagada_hasta'<>(inicio+interval '3 months')::date::text
 or r->>'mora_centavos'<>'0' or r->>'ciclos_liquidados'<>'1'
 then raise exception 'QA_PREPAGO_CIERRE %',r;end if;
 q:=goxion_motor.cotizar_prepago_adquisicion_v1(cid,aid,inicio+1);
 if q->>'exigible_hoy_centavos'<>'0' then raise exception 'QA_PREPAGO_COBRO_INTERMEDIO';end if;
 -- La renovación se cobra una vez, completa, el día real de vencimiento.
 inicio:=(inicio+interval '3 months')::date;p:=date_trunc('month',inicio::timestamp)::date;
 r:=goxion_motor.admin_acreditar_prepago_qa_v1(cid,aid,p,9900,9900,inicio,'QA comprobante renovación',op3,true);
 if r->>'ciclos_liquidados'<>'2' or r->>'mora_centavos'<>'0'
 then raise exception 'QA_PREPAGO_RENOVACION %',r;end if;
 if (select count(*) from goxion_motor.operaciones_contables_v1 where cliente_id=cid)<>3
 or (select sum(monto_centavos) from goxion_motor.operaciones_contables_v1 where cliente_id=cid)<>19800
 or (select count(*) from public.goxion_admin_pagos_externos_v1 where cliente_id=cid)<>3
 or exists(select 1 from public.pagos where cliente_id=cid)
 or (select pagos_puntuales from public.clientes where id=cid)<>4
 or (select periodo_pendiente from public.clientes where id=cid)<>date_trunc('month',hoy::timestamp)::date
 then raise exception 'QA_PREPAGO_EFECTO_COLATERAL';end if;
end $qa$;
