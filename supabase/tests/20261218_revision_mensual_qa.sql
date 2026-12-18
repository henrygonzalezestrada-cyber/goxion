-- Synthetic accounts on isolated GOXION QA only. Always roll back.
begin;
do $test$
declare
 c uuid:=gen_random_uuid(); rid uuid:=gen_random_uuid(); op uuid:=gen_random_uuid();
 hoy date:=(now() at time zone 'America/Mexico_City')::date;
 periodo date:=date_trunc('month',hoy)::date;
 vence date:=greatest(periodo,hoy-2);
 q jsonb; inicial jsonb; a jsonb; res jsonb; replay jsonb; monto bigint; mora bigint;
begin
 insert into public.clientes(id,clave,folio,nombre,estado,dia_pago,periodo_pendiente,pago_en_revision,pago_revision_estado,pago_revision_updated_at)
 values(c,'qa-adapt-'||c::text,'QA-'||left(c::text,8),'QA adaptativo','pendiente',extract(day from vence)::integer,periodo,false,null,null);
 insert into public.cliente_servicios(cliente_id,nombre,monto,activo,created_at,updated_at)
 values(c,'Servicio QA',100,true,periodo::timestamptz-interval '1 day',periodo::timestamptz-interval '1 day');
 inicial:=public.goxion_admin_cotizar_pago_externo_seleccion_v1(c,hoy,periodo);
 monto:=(inicial->>'total_pendiente_centavos')::bigint;
 insert into public.goxion_comprobantes_mensuales_envios_v1(id,cliente_id,periodo,monto_esperado_centavos,archivo_sha256,estado,referencia_externa,actualizado_en,alcance_snapshot)
 values(rid,c,periodo,monto,repeat('a',64),'confirmado','123456789012345',now(),
  jsonb_build_object('modo','mensual','cliente_id',c,'periodo',periodo,'monto_centavos',monto,'prepago_centavos',0,'asignaciones',jsonb_build_array(jsonb_build_object('origen_tipo','mensual','origen_id',c))));
 update public.clientes set pago_en_revision=true,pago_revision_estado='revision',pago_revision_updated_at=now() where id=c;
 q:=public.goxion_admin_revision_mensual_v1(c,hoy,null,null,null,null,false,null);
 if q->>'reporte_id' is distinct from rid::text or q->>'total_pendiente_centavos' is distinct from monto::text then raise exception 'cotizacion incorrecta'; end if;
 if not (select pago_en_revision from public.clientes where id=c) or exists(select 1 from goxion_motor.operaciones_contables_v1 where cliente_id=c) then raise exception 'cotizacion modifico cliente'; end if;
 q:=public.goxion_admin_revision_mensual_v1(c,vence,rid,null,null,null,false,null);
 if (q->>'total_pendiente_centavos')::bigint<>10000 or (q->'obligaciones'->0->>'mora_centavos')::bigint<>0 then raise exception 'fecha puntual incorrecta'; end if;
 if hoy>vence and monto<=10000 then raise exception 'no se recalculo la mora'; end if;
 a:=jsonb_build_array(jsonb_build_object('origen_tipo','mensual','origen_id',c,'monto_centavos',10000,'saldo_esperado_centavos',10000));
 begin
  perform public.goxion_admin_revision_mensual_v1(c,vence,gen_random_uuid(),op,10000,'Prueba aislada',true,a);
  raise exception 'se permitio otro reporte';
 exception when others then if sqlerrm<>'REVISION_MENSUAL_CAMBIO' then raise; end if; end;
 begin
  perform public.goxion_admin_revision_mensual_v1(c,vence,rid,op,10000,'Prueba aislada',true,jsonb_set(a,'{0,saldo_esperado_centavos}','10001'));
  raise exception 'se permitio saldo obsoleto';
 exception when others then if sqlerrm<>'FIN_SALDO_O_PERIODO_DESACTUALIZADO' then raise; end if; end;
 if not (select pago_en_revision from public.clientes where id=c) then raise exception 'se perdio revision'; end if;
 res:=public.goxion_admin_revision_mensual_v1(c,vence,rid,op,10000,'Prueba aislada',true,a);
 if res->>'ok' is distinct from 'true' or res->>'saldo_periodo_centavos' is distinct from '0' or res->>'fecha_pago' is distinct from vence::text then raise exception 'pago incorrecto'; end if;
 replay:=public.goxion_admin_revision_mensual_v1(c,vence,rid,op,10000,'Prueba aislada',true,a);
 if replay->>'repetida' is distinct from 'true' then raise exception 'fallo reintento'; end if;
 begin
  perform public.goxion_admin_revision_mensual_v1(c,vence,rid,gen_random_uuid(),10000,'Prueba aislada',true,a);
  raise exception 'se permitio segunda operacion';
 exception when others then if sqlerrm<>'FIN_CLAVE_REUTILIZADA' then raise; end if; end;
 if (select count(*) from goxion_motor.operaciones_contables_v1 where cliente_id=c)<>1 or (select pago_en_revision from public.clientes where id=c) then raise exception 'operacion duplicada o pendiente'; end if;
end $test$;
select 'OK' as revision_mensual;
rollback;

-- Synthetic accounts on isolated GOXION QA only. Always roll back.
begin;
do $test$
declare
 c uuid:=gen_random_uuid(); rid uuid:=gen_random_uuid(); op uuid:=gen_random_uuid();
 hoy date:=(now() at time zone 'America/Mexico_City')::date;
 periodo date:=date_trunc('month',hoy)::date;
 vence date:=greatest(periodo,hoy-2);
 q jsonb; inicial jsonb; a jsonb; res jsonb; replay jsonb; monto bigint; mora bigint;
begin
 insert into public.clientes(id,clave,folio,nombre,estado,dia_pago,periodo_pendiente,pago_en_revision,pago_revision_estado,pago_revision_updated_at)
 values(c,'qa-adapt-'||c::text,'QA-'||left(c::text,8),'QA adaptativo','pendiente',extract(day from vence)::integer,periodo,false,null,null);
 insert into public.cliente_servicios(cliente_id,nombre,monto,activo,created_at,updated_at)
 values(c,'Servicio QA',100,true,periodo::timestamptz-interval '1 day',periodo::timestamptz-interval '1 day');
 inicial:=public.goxion_admin_cotizar_pago_externo_seleccion_v1(c,hoy,periodo);
 monto:=(inicial->>'total_pendiente_centavos')::bigint;
 insert into public.goxion_comprobantes_mensuales_envios_v1(id,cliente_id,periodo,monto_esperado_centavos,archivo_sha256,estado,referencia_externa,actualizado_en,alcance_snapshot)
 values(rid,c,periodo,monto,repeat('a',64),'confirmado','123456789012345',now(),
  jsonb_build_object('modo','mensual','cliente_id',c,'periodo',periodo,'monto_centavos',monto,'prepago_centavos',0,'asignaciones',jsonb_build_array(jsonb_build_object('origen_tipo','mensual','origen_id',c))));
 update public.clientes set pago_en_revision=true,pago_revision_estado='revision',pago_revision_updated_at=now() where id=c;
 q:=public.goxion_admin_revision_mensual_v1(c,hoy,null,null,null,null,false,null);
 if q->>'reporte_id' is distinct from rid::text or q->>'total_pendiente_centavos' is distinct from monto::text then raise exception 'cotizacion incorrecta'; end if;
 if not (select pago_en_revision from public.clientes where id=c) or exists(select 1 from goxion_motor.operaciones_contables_v1 where cliente_id=c) then raise exception 'cotizacion modifico cliente'; end if;
 q:=public.goxion_admin_revision_mensual_v1(c,vence,rid,null,null,null,false,null);
 if (q->>'total_pendiente_centavos')::bigint<>10000 or (q->'obligaciones'->0->>'mora_centavos')::bigint<>0 then raise exception 'fecha puntual incorrecta'; end if;
 if hoy>vence and monto<=10000 then raise exception 'no se recalculo la mora'; end if;
 a:=jsonb_build_array(jsonb_build_object('origen_tipo','mensual','origen_id',c,'monto_centavos',10000,'saldo_esperado_centavos',10000));
 begin
  perform public.goxion_admin_revision_mensual_v1(c,vence,gen_random_uuid(),op,10000,'Prueba aislada',true,a);
  raise exception 'se permitio otro reporte';
 exception when others then if sqlerrm<>'REVISION_MENSUAL_CAMBIO' then raise; end if; end;
 begin
  perform public.goxion_admin_revision_mensual_v1(c,vence,rid,op,10000,'Prueba aislada',true,jsonb_set(a,'{0,saldo_esperado_centavos}','10001'));
  raise exception 'se permitio saldo obsoleto';
 exception when others then if sqlerrm<>'FIN_SALDO_O_PERIODO_DESACTUALIZADO' then raise; end if; end;
 if not (select pago_en_revision from public.clientes where id=c) then raise exception 'se perdio revision'; end if;
 begin
  perform public.goxion_admin_revision_mensual_v1(c,hoy+1,rid,null,null,null,false,null);
  raise exception 'fecha futura aceptada';
 exception when others then if sqlerrm<>'FIN_FECHA_PAGO_INVALIDA' then raise; end if; end;
 begin
  perform public.goxion_admin_revision_mensual_v1(c,vence,rid,op,10000,'Prueba aislada',true,jsonb_set(a,'{0,origen_tipo}','"prepago"'));
  raise exception 'se altero el paquete';
 exception when others then if sqlerrm<>'FIN_ASIGNACIONES_INVALIDAS' then raise; end if; end;
 a:=jsonb_set(a,'{0,monto_centavos}','4000');
 res:=public.goxion_admin_revision_mensual_v1(c,vence,rid,op,4000,'Prueba aislada',true,a);
 if res->>'saldo_periodo_centavos' is distinct from '6000' or not exists(select 1 from public.clientes where id=c and pago_revision_estado='incompleto' and pago_revision_monto_faltante=60)
 then raise exception 'saldo parcial incorrecto'; end if;
end $test$;
select 'OK' as parcial_y_limites;
rollback;