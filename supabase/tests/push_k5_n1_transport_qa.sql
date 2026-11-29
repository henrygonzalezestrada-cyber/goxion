-- Reversible QA only. Apply docs/sql/push_k5_n1_global_transport.sql first
-- within the same outer BEGIN/ROLLBACK, never enable a real account.
do $test$
declare cid uuid; p uuid; d1 uuid; d2 uuid; n1 uuid; n2 uuid; n3 uuid; n4 uuid; n5 uuid; anchor timestamptz;
begin
 select id into strict cid from public.clientes where usuario_acceso='qa-v2-push-k1';
 if public.goxion_push_channel_eligible(cid,'official') or public.goxion_push_register_channel(cid,'official','https://fcm.googleapis.com/n1-o1',repeat('a',87),repeat('b',22),array['cuenta']) is not null then raise exception 'official default closed'; end if;
 if not public.goxion_push_dispatch_enabled() then raise exception 'pilot transport default'; end if;
 insert into public.goxion_push_grants(cliente_id,enabled,expires_at) values(cid,true,now()+interval '14 days');
 p:=public.goxion_push_register(cid,'https://fcm.googleapis.com/n1-p',repeat('a',87),repeat('b',22),array['cuenta']);
 if p is null then raise exception 'pilot compatibility'; end if;
 update public.goxion_push_settings set official_enabled=true where singleton;
 if not public.goxion_push_channel_eligible(cid,'official') or public.goxion_push_channel_eligible(cid,'invalid') then raise exception 'official/legal gate'; end if;
 if public.goxion_push_register_channel(cid,'official','https://fcm.googleapis.com/n1-p',repeat('a',87),repeat('b',22),array['cuenta']) is not null then raise exception 'cross-channel reassignment'; end if;
 d1:=public.goxion_push_register_channel(cid,'official','https://fcm.googleapis.com/n1-o1',repeat('a',87),repeat('b',22),array['cuenta','servicios','beneficios','importante']);
 d2:=public.goxion_push_register_channel(cid,'official','https://fcm.googleapis.com/n1-o2',repeat('a',87),repeat('b',22),array['cuenta','servicios','beneficios','importante']);
 if d1 is null or d2 is null or public.goxion_push_register_channel(cid,'official','https://fcm.googleapis.com/n1-o3',repeat('a',87),repeat('b',22),array['cuenta']) is not null then raise exception 'official device limit'; end if;
 if public.goxion_push_auto_allowed(cid,'pilot') or not public.goxion_push_auto_allowed(cid,'official') then raise exception 'pilot/official duplicate routing'; end if;
 if public.goxion_push_renew_official(cid,p,'https://fcm.googleapis.com/n1-p',repeat('a',87),repeat('b',22)) or public.goxion_push_renew_official(cid,d1,'https://fcm.googleapis.com/wrong',repeat('a',87),repeat('b',22)) then raise exception 'renew identity'; end if;
 select preferences_at into anchor from public.goxion_push_devices where id=d1;
 update public.goxion_push_devices set expires_at=now()+interval '1 day' where id=d1;
 if not public.goxion_push_renew_official(cid,d1,'https://fcm.googleapis.com/n1-o1',repeat('a',87),repeat('b',22)) then raise exception 'renew lease'; end if;
 if not exists(select 1 from public.goxion_push_devices where id=d1 and expires_at>=now()+interval '90 days' and preferences_at=anchor) then raise exception 'renew without changing cutoff'; end if;
 insert into public.cliente_notificaciones(cliente_id,tipo,titulo,mensaje,created_at) values(cid,'pago_acreditado','N1 fixture','synthetic QA',now()+interval '1 second') returning id into n1;
 insert into public.cliente_notificaciones(cliente_id,tipo,titulo,mensaje,created_at) values(cid,'pago_acreditado','N1 fixture','synthetic QA',now()+interval '2 seconds') returning id into n2;
 insert into public.cliente_notificaciones(cliente_id,tipo,titulo,mensaje,created_at) values(cid,'cancelacion','N1 fixture','synthetic QA',now()+interval '3 seconds') returning id into n3;
 insert into public.cliente_notificaciones(cliente_id,tipo,titulo,mensaje,created_at) values(cid,'legal_actualizacion','N1 fixture','synthetic QA',now()+interval '4 seconds') returning id into n4;
 insert into public.cliente_notificaciones(cliente_id,tipo,titulo,mensaje,created_at) values(cid,'cupon_disponible','N1 fixture','synthetic QA',now()+interval '5 seconds') returning id into n5;
 perform public.goxion_push_claim();
 if exists(select 1 from public.goxion_push_deliveries where device_id=p) then raise exception 'pilot duplicate queued'; end if;
 if (select count(*) from public.goxion_push_send_current(d1,n1,1::smallint))<>1 or (select count(*) from public.goxion_push_send_current(d2,n1,1::smallint))<>1 then raise exception 'same notice reaches two consenting devices'; end if;
 if (select count(*) from public.goxion_push_rate_events where cliente_id=cid and kind='automatic')<>1 then raise exception 'logical notice counted twice'; end if;
 if exists(select 1 from public.goxion_push_send_current(d1,n2,1::smallint)) then raise exception 'category limit'; end if;
 if not exists(select 1 from public.goxion_push_deliveries where device_id=d1 and notification_id=n2 and state='suppressed') then raise exception 'suppression audit'; end if;
 if (select count(*) from public.goxion_push_send_current(d1,n3,1::smallint))<>1 or (select count(*) from public.goxion_push_send_current(d1,n4,1::smallint))<>1 then raise exception 'other categories allowed'; end if;
 if exists(select 1 from public.goxion_push_send_current(d1,n5,1::smallint)) then raise exception 'rolling total cap'; end if;
 if (select count(*) from public.goxion_push_rate_events where cliente_id=cid and kind='automatic')<>3 then raise exception 'rolling total count'; end if;
 if (select count(*) from public.goxion_push_take_test(cid,'official',d1))<>1 or exists(select 1 from public.goxion_push_take_test(cid,'official',d2)) then raise exception 'account test gap'; end if;
 if exists(select 1 from public.goxion_push_take_test(cid,'pilot',d1)) then raise exception 'cross-channel test'; end if;
 -- Deactivating the tested device cannot reset the budget.
 delete from public.goxion_push_devices where id=d1;
 d1:=public.goxion_push_register_channel(cid,'official','https://fcm.googleapis.com/n1-o1-renew',repeat('a',87),repeat('b',22),array['cuenta']);
 if d1 is null or exists(select 1 from public.goxion_push_take_test(cid,'official',d1)) then raise exception 're-registration bypass'; end if;
 update public.goxion_push_rate_events set reserved_at=clock_timestamp()-interval '11 minutes' where cliente_id=cid and kind='test';
 if not public.goxion_push_reserve(cid,'test',gen_random_uuid(),'test') then raise exception 'test spacing'; end if;
 update public.goxion_push_rate_events set reserved_at=clock_timestamp()-interval '11 minutes' where cliente_id=cid and kind='test';
 if not public.goxion_push_reserve(cid,'test',gen_random_uuid(),'test') then raise exception 'test third'; end if;
 update public.goxion_push_rate_events set reserved_at=clock_timestamp()-interval '11 minutes' where cliente_id=cid and kind='test';
 if public.goxion_push_reserve(cid,'test',gen_random_uuid(),'test') then raise exception 'test daily maximum'; end if;
 update public.goxion_push_settings set dispatch_enabled=false where singleton;
 if exists(select 1 from public.goxion_push_claim()) or exists(select 1 from public.goxion_push_send_current(d2,n1,1::smallint)) or exists(select 1 from public.goxion_push_take_test(cid,'pilot',p)) then raise exception 'emergency stop'; end if;
 if not public.goxion_push_channel_eligible(cid,'official') then raise exception 'emergency pause must preserve enrollment'; end if;
 update public.goxion_push_settings set dispatch_enabled=true,official_enabled=false where singleton;
 if public.goxion_push_auto_allowed(cid,'official') or not public.goxion_push_auto_allowed(cid,'pilot') then raise exception 'official rollback'; end if;
 if has_table_privilege('anon','public.goxion_push_rate_events','SELECT') or has_table_privilege('authenticated','public.goxion_push_rate_events','INSERT')
 or has_function_privilege('anon','public.goxion_push_reserve(uuid,text,uuid,text)','EXECUTE')
 or has_function_privilege('authenticated','public.goxion_push_take_test(uuid,text,uuid)','EXECUTE')
 or not has_function_privilege('service_role','public.goxion_push_take_test(uuid,text,uuid)','EXECUTE') then raise exception 'ACL'; end if;
end
$test$;
