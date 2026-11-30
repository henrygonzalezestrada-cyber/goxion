-- Real PostgreSQL QA only. Caller wraps N1/N2/N3 migrations and this fixture
-- in one transaction and ROLLBACK. No provider/cron/HTTP call.
do $test$
declare
 h date:=(clock_timestamp() at time zone 'America/Mexico_City')::date;
 per date:=date_trunc('month',h)::date;
 morning timestamptz:=(h+time '10:15') at time zone 'America/Mexico_City';
 evening timestamptz:=(h+time '17:15') at time zone 'America/Mexico_City';
 event_now timestamptz; g uuid:=gen_random_uuid(); b uuid:=gen_random_uuid(); u uuid:=gen_random_uuid();
 sid uuid; sid2 uuid; cs1 uuid; cs2 uuid; a1 uuid; a2 uuid; cyc uuid; ch1 uuid; ch2 uuid; proof uuid;
 did uuid; did2 uuid; db2 uuid; du uuid; notice uuid; pn uuid; inc uuid; susp uuid; aid uuid; eid uuid; m uuid; legacy uuid; b_evening uuid; manual_notice uuid;
 snap jsonb; s text; n int; i int; att smallint;
begin
 -- Schedule only; calendar facts are verified below with the actual owners.
 if public.goxion_push_billing_slot(morning)<>'morning' or public.goxion_push_billing_slot(evening)<>'evening'
 or public.goxion_push_billing_slot((h+time '08:59') at time zone 'America/Mexico_City') is not null
 or public.goxion_push_billing_slot((h+time '19:00') at time zone 'America/Mexico_City') is not null then raise exception 'window';end if;
 for i in 0..13 loop
  s:=public.goxion_push_billing_kind(h+i,h,null,'morning');
  if (i=0 and s is distinct from 'pago_recordatorio') or (i in (2,5,8,10) and s is distinct from 'pago_mora')
   or (i not in (0,2,5,8,10) and s is not null) then raise exception 'cadence day %',i;end if;
 end loop;
 if public.goxion_push_billing_kind(h+2,h,h+3,'morning') is not null
 or public.goxion_push_billing_kind(h+3,h,h+3,'morning') is distinct from 'pago_prorroga_vencimiento'
 or public.goxion_push_billing_kind(h+5,h,h+3,'morning') is distinct from 'pago_mora'
 or public.goxion_push_billing_kind(h,h,null,'evening') is distinct from 'pago_prorroga_disponible'
 or public.goxion_push_billing_kind(h+2,h,null,'evening') is not null then raise exception 'agreement schedule';end if;
 if has_table_privilege('anon','public.goxion_push_operational_events','SELECT') or has_function_privilege('authenticated','public.goxion_push_emit_operational(timestamptz)','EXECUTE')
 or has_function_privilege('anon','public.goxion_push_notice_allowed(uuid,text,uuid,boolean,timestamptz)','EXECUTE') then raise exception 'public operational endpoint';end if;
 if public.goxion_push_emit_operational(morning)<>0 or public.goxion_push_operational_enabled() then raise exception 'closed default';end if;

 insert into public.servicios(nombre,precio,costo,cuentas,limite) values('N3 Synthetic Platform A',100,0,5,5) returning id into sid;
 insert into public.servicios(nombre,precio,costo,cuentas,limite) values('N3 Synthetic Platform B',100,0,5,5) returning id into sid2;
 insert into public.clientes(id,clave,folio,nombre,dia_pago,estado,periodo_pendiente,promo_nuevo_elegible)
 values(g,'N3'||substr(g::text,1,8),'N3'||substr(g::text,10,4),'N3 QA global',extract(day from h)::int,'pendiente',per,false),
 (b,'N3'||substr(b::text,1,8),'N3'||substr(b::text,10,4),'N3 QA multi',extract(day from h)::int,'pendiente',per,false),
 (u,'N3'||substr(u::text,1,8),'N3'||substr(u::text,10,4),'N3 QA unaffected',extract(day from h)::int,'pendiente',per,false);
 insert into public.cliente_servicios(cliente_id,servicio_id,nombre,monto,activo)
 values(g,sid,'N3 Synthetic Platform A',100,true),(b,sid,'N3 Synthetic Platform A',100,true),(u,sid2,'N3 Synthetic Platform B',100,true);
 select id into cs1 from public.cliente_servicios where cliente_id=b and servicio_id=sid;
 insert into public.cliente_servicios(cliente_id,servicio_id,nombre,monto,activo)
 values(b,sid2,'N3 Synthetic Platform B',100,true) returning id into cs2;
 select id into a1 from public.cliente_accesos where cliente_servicio_id=cs1 and activo limit 1;
 if a1 is null then insert into public.cliente_accesos(cliente_servicio_id,cliente_id,servicio_id,ordinal,activo) values(cs1,b,sid,1,true) returning id into a1;end if;
 select id into a2 from public.cliente_accesos where cliente_servicio_id=cs2 and activo limit 1;
 if a2 is null then insert into public.cliente_accesos(cliente_servicio_id,cliente_id,servicio_id,ordinal,activo) values(cs2,b,sid2,1,true) returning id into a2;end if;
 insert into public.goxion_b2_regimen_cliente(cliente_id,activo,periodo_inicio,autorizado_por) values(b,true,per,'fixture:N3');
 insert into public.goxion_b2_ciclos(cliente_id,periodo,nivel_lealtad,porcentaje_lealtad,racha_inicio) values(b,per,0,0,0) returning id into cyc;
 insert into public.goxion_b2_cargos(ciclo_id,cliente_id,cliente_servicio_id,cliente_acceso_id,periodo,fecha_vencimiento,calendario_revision,base_centavos,descuento_original_centavos,descuento_vigente_centavos,principal_pendiente_centavos,mora_calculada_hasta)
 values(cyc,b,cs1,a1,per,h,1,10000,0,0,10000,h) returning id into ch1;
 insert into public.goxion_b2_cargos(ciclo_id,cliente_id,cliente_servicio_id,cliente_acceso_id,periodo,fecha_vencimiento,calendario_revision,base_centavos,descuento_original_centavos,descuento_vigente_centavos,principal_pendiente_centavos,mora_calculada_hasta)
 values(cyc,b,cs2,a2,per,h,1,10000,0,0,10000,h) returning id into ch2;
 update public.goxion_push_settings set official_enabled=true,dispatch_enabled=true where singleton;
 if public.goxion_push_operational_enabled() or public.goxion_push_emit_operational(morning)<>0 then raise exception 'independent operational gate';end if;
 update public.goxion_push_settings set operational_enabled=true where singleton;
 did:=public.goxion_push_register_channel(g,'official','https://fcm.googleapis.com/n3-synthetic-g',repeat('a',87),repeat('b',22),array['cuenta','servicios','importante']);
 did2:=public.goxion_push_register_channel(g,'official','https://fcm.googleapis.com/n3-synthetic-g2',repeat('a',87),repeat('b',22),array['cuenta','servicios','importante']);
 db2:=public.goxion_push_register_channel(b,'official','https://fcm.googleapis.com/n3-synthetic-b',repeat('a',87),repeat('b',22),array['cuenta','servicios']);
 du:=public.goxion_push_register_channel(u,'official','https://fcm.googleapis.com/n3-synthetic-u',repeat('a',87),repeat('b',22),array['servicios']);
 if did is null or did2 is null or db2 is null or du is null then raise exception 'fixture enrollment';end if;
 update public.goxion_push_devices set created_at=morning-interval '1 day',preferences_at=morning-interval '1 day' where id in (did,did2,db2,du);
 -- Verify real financial owners, not fabricated amount calculations.
 snap:=public.goxion_push_billing_snapshot(g,h,'morning');
 if snap->>'kind' is distinct from 'pago_recordatorio' then raise exception 'global financial source not due: %',snap;end if;
 snap:=public.goxion_push_billing_snapshot(g,h+2,'morning');
 if snap->>'kind' is distinct from 'pago_mora' then raise exception 'global overdue source %',snap;end if;
 snap:=public.goxion_push_billing_snapshot(b,h,'morning');
 if snap->>'kind' is distinct from 'pago_recordatorio' or jsonb_array_length(snap->'targets')<>2 then raise exception 'B2 aggregation %',snap;end if;
 -- A B2 proof for one access leaves only the OTHER confirmed due access.
 insert into public.goxion_b2_comprobantes(cliente_id,ciclo_id,periodo,monto_reportado_centavos,evidencia_ref,reporte_operation_id,estado,cargos_solicitados)
 values(b,cyc,per,10000,'fixture-n3-proof-01',gen_random_uuid(),'reportado',array[ch1]) returning id into proof;
 snap:=public.goxion_push_billing_snapshot(b,h,'morning');
 if jsonb_array_length(snap->'targets')<>1 or not (snap->'targets'->>0 like 'b2:'||ch2::text||':%') then raise exception 'B2 scoped proof %',snap;end if;
 if public.goxion_push_emit_operational(morning)<>2 then raise exception 'morning 2 customers';end if;
 if public.goxion_push_emit_operational(morning)<>0 then raise exception 'morning dedupe';end if;
 select notice_id into notice from public.goxion_push_operational_events where cliente_id=g and kind='pago_recordatorio';
 select notice_id into pn from public.goxion_push_operational_events where cliente_id=b and kind='pago_recordatorio';
 if notice is null or pn is null or (select count(*) from public.goxion_push_operational_events where cliente_id=g and kind='pago_recordatorio')<>1
 or not public.goxion_push_notice_allowed(g,'official',notice,true,morning)
 or public.goxion_push_notice_allowed(g,'pilot',notice,true,morning)
 or public.goxion_push_notice_allowed(u,'official',notice,true,morning)
 or public.goxion_push_notice_allowed(g,'official',notice,true,evening)
 then raise exception 'ownership, slot, multidevice: notice=% b2=% count=% own=% pilot=% other=% expired=%',notice is not null,pn is not null,(select count(*) from public.goxion_push_operational_events where cliente_id=g and kind='pago_recordatorio'),public.goxion_push_notice_allowed(g,'official',notice,true,morning),public.goxion_push_notice_allowed(g,'pilot',notice,true,morning),public.goxion_push_notice_allowed(u,'official',notice,true,morning),public.goxion_push_notice_allowed(g,'official',notice,true,evening);end if;
 -- New review and then verified payment suppress a previously queued reminder.
 update public.clientes set pago_en_revision=true,pago_revision_estado='revision' where id=g;
 if public.goxion_push_notice_allowed(g,'official',notice,true,morning) then raise exception 'global review allowed';end if;
 update public.clientes set pago_en_revision=false,pago_revision_estado=null where id=g;
 if public.goxion_push_billing_snapshot(g,h,'evening')->>'kind' is distinct from 'pago_prorroga_disponible'
 then raise exception 'canonical extension eligibility';end if;
 -- The B2 proof can grow to cover the whole cycle; no fallback to global.
 update public.goxion_b2_comprobantes set cargos_solicitados='{}' where id=proof;
 if public.goxion_push_notice_allowed(b,'official',pn,true,morning) then raise exception 'cycle-wide review allowed';end if;
 update public.goxion_b2_comprobantes set estado='rechazado' where id=proof;
 insert into public.goxion_b2_prorrogas(cliente_id,ciclo_id,cargo_id,fecha_original,fecha_pactada,estado,operation_id)
 values(b,cyc,ch2,h,h+3,'aprobada',gen_random_uuid());
 if public.goxion_push_notice_allowed(b,'official',pn,true,morning) then raise exception 'stale charge after approved agreement';end if;
 if not exists(select 1 from public.goxion_push_billing_candidates(b,h+3,'morning') x where x.kind='pago_prorroga_vencimiento' and x.target_key like 'b2:'||ch2::text||':%') then raise exception 'B2 agreed date';end if;
 -- Actual evening reminder only for eligible open obligations, no repeated slots.
 if public.goxion_push_emit_operational(evening)<>2 then raise exception 'evening eligible global and B2';end if;
 if public.goxion_push_emit_operational(evening)<>0 then raise exception 'evening dedupe';end if;
 select notice_id into m from public.goxion_push_operational_events where cliente_id=g and kind='pago_prorroga_disponible';
 if m is null or not public.goxion_push_notice_allowed(g,'official',m,true,evening) then raise exception 'evening offer';end if;
 select notice_id into b_evening from public.goxion_push_operational_events where cliente_id=b and kind='pago_prorroga_disponible';
 update public.goxion_b2_cargos set liquidado=true,principal_pendiente_centavos=0 where id=ch1;
 if b_evening is null or public.goxion_push_notice_allowed(b,'official',b_evening,true,evening) then raise exception 'paid B2 charge allowed';end if;
 insert into public.cliente_notificaciones(cliente_id,tipo,titulo,mensaje,created_at)
 values(g,'campana_pay','N3 manual fixture','N3 manual fixture',evening+interval '1 minute') returning id into manual_notice;
 if public.goxion_push_notice_allowed(g,'official',manual_notice,true,evening+interval '2 minutes') then raise exception 'manual duplicate push';end if;
 insert into public.acuerdos_cobro(cliente_id,periodo,fecha_original,fecha_pactada,motivo,activo,estado)
 values(g,per,h,h+3,'fixture N3',true,'activo');
 if public.goxion_push_notice_allowed(g,'official',m,true,evening)
 or public.goxion_push_billing_snapshot(g,h+2,'morning') is not null
 or public.goxion_push_billing_snapshot(g,h+3,'morning')->>'kind' is distinct from 'pago_prorroga_vencimiento'
 then raise exception 'global agreement hold';end if;
 insert into public.pagos(cliente_id,fecha,periodo,monto,estado) values(g,h,to_char(per,'YYYY-MM'),100,'pagado');
 if public.goxion_push_notice_allowed(g,'official',notice,true,morning) or public.goxion_push_billing_snapshot(g,h+3,'morning') is not null then raise exception 'confirmed payment allowed';end if;
 -- Deleting an in-app notice does not regenerate it.
 delete from public.cliente_notificaciones where id=notice;
 if public.goxion_push_emit_operational(morning)<>0 then raise exception 'bell deletion reset dedupe';end if;

 -- Real incident identity, only active matching subscriptions, no same-save replay.
 if not public.goxion_push_alert_affects(g,'Todos los servicios') or public.goxion_push_alert_affects(g,'') or public.goxion_push_alert_affects(u,'N3 Synthetic Platform A') then raise exception 'alert scope';end if;
 insert into public.alertas(activa,plataforma,falla,mensaje) values(true,'N3 Synthetic Platform A','fixture','fixture') returning id,push_event_id into aid,eid;
 update public.alertas set mensaje='fixture' where id=aid;
 if (select push_event_id from public.alertas where id=aid) is distinct from eid then raise exception 'identical alert reissued';end if;
 event_now:=clock_timestamp();
 if not public.goxion_push_service_window(event_now) then
  event_now:=((h+case when (event_now at time zone 'America/Mexico_City')::time>=time '20:00' then 1 else 0 end)+time '09:01') at time zone 'America/Mexico_City';
 end if;
 perform public.goxion_push_emit_operational(event_now);
 if (select count(*) from public.goxion_push_operational_events where event_key='n3:incident:'||eid::text and cliente_id in (g,b))<>2
 or exists(select 1 from public.goxion_push_operational_events where event_key='n3:incident:'||eid::text and cliente_id=u) then raise exception 'incident targeting';end if;
 select notice_id into inc from public.goxion_push_operational_events where cliente_id=g and event_key='n3:incident:'||eid::text;
 if not public.goxion_push_notice_allowed(g,'official',inc,true,event_now) then raise exception 'active incident disallowed';end if;
 update public.alertas set activa=false where id=aid;
 if public.goxion_push_notice_allowed(g,'official',inc,true,event_now) then raise exception 'resolved incident allowed';end if;

 -- A real suspended transition is necessary; no +11 inferred event. Only
 -- previously enrolled official/important channel can be selected.
 if exists(select 1 from public.goxion_push_operational_events where cliente_id=g and kind='servicio_suspension') then raise exception 'invented suspension';end if;
 update public.clientes set estado='suspendido' where id=g;
 select notice_id into susp from public.goxion_push_operational_events where cliente_id=g and kind='servicio_suspension';
 if susp is null then raise exception 'actual suspension not recorded';end if;
 event_now:=greatest(event_now,clock_timestamp());
 if public.goxion_push_channel_eligible(g,'official') or not public.goxion_push_notice_allowed(g,'official',susp,true,event_now)
 or public.goxion_push_notice_allowed(g,'pilot',susp,true,event_now) then raise exception 'narrow suspension exception';end if;
 update public.clientes set estado='pagado' where id=g;
 if public.goxion_push_notice_allowed(g,'official',susp,true,event_now) then raise exception 'reactivation still suspended';end if;
 -- Regression of touched N1 queue path: normal legacy notice through existing
 -- claim and provider gate, without contacting any provider.
 insert into public.cliente_notificaciones(cliente_id,tipo,titulo,mensaje,created_at)
 values(g,'pago_acreditado','N3 fixture','N3 fixture',clock_timestamp()-interval '1 second') returning id into legacy;
 select attempt into att from public.goxion_push_claim() where device_id=did and notification_id=legacy;
 if att is null or (select count(*) from public.goxion_push_send_current(did,legacy,att))<>1 then raise exception 'legacy queue path';end if;
 update public.goxion_push_settings set dispatch_enabled=false where singleton;
 if public.goxion_push_emit_operational(morning)<>0 or (select count(*) from public.goxion_push_send_current(did,legacy,att))<>0
 or exists(select 1 from public.goxion_push_claim()) then raise exception 'pause gate';end if;
 if (public.goxion_push_operational_status()->'last7Days'->>'scan_error')::int>0 then raise exception 'unverified fixture scan';end if;
 -- No HTTP is performed.
end $test$;
select 'N3 QA PASS' as result;
