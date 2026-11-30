-- Run exclusively in QA, in a single BEGIN/ROLLBACK with N1 and N2.
-- All modifications are ephemeral. No dispatch, HTTP, cron or provider send.
do $test$
declare cid uuid; other_id uuid; did uuid; did2 uuid; d_other uuid; st jsonb; got jsonb; ver int; cyc int; b uuid; per date; n int; before_benefits int; totals jsonb;
begin
 select id into cid from public.clientes where usuario_acceso='qa-v2-push-k1';
 if cid is null then raise exception 'Missing isolated QA account'; end if;
 if has_function_privilege('anon','public.goxion_push_campaign_claim(uuid)','EXECUTE') or has_function_privilege('authenticated','public.goxion_push_campaign_mark(uuid,text,integer,integer,integer,text,uuid)','EXECUTE')
 or has_function_privilege('anon','public.goxion_push_campaign_admin()','EXECUTE') then raise exception 'RPC exposed';end if;
 begin perform public.goxion_push_start_campaign();raise exception 'gate bypass';exception when others then if SQLERRM<>'PUSH_GATE_CERRADO' then raise;end if;end;
 update public.goxion_push_settings set official_enabled=true,dispatch_enabled=false where singleton;
 -- QA fixtures only: demonstrate missing/unfinished rounds fail closed, then prepare closed rounds, including dedicated QA account.
 begin perform public.goxion_push_start_campaign();raise exception 'missing round bypass';exception when others then if SQLERRM<>'RONDAS_ANTERIORES_PENDIENTES' then raise;end if;end;
 insert into public.gamificacion(cliente_id,misiones_activas) select id,false from public.clientes c
 where public.goxion_push_channel_eligible(c.id,'official') and not exists(select 1 from public.gamificacion g where g.cliente_id=c.id);
 update public.gamificacion set misiones_activas=false where public.goxion_push_channel_eligible(cliente_id,'official');
 select count(*) into before_benefits from public.beneficios_programados where cliente_id=cid;
 got:=public.goxion_push_start_campaign();
 if (got->>'assigned')::int<>(select count(*) from public.clientes c where public.goxion_push_channel_eligible(c.id,'official')) or ((got->>'endsAt')::timestamptz-(got->>'startsAt')::timestamptz)<>interval '30 days'
 then raise exception 'assignment/window'; end if;
 begin perform public.goxion_push_start_campaign();raise exception 'duplicate assignment';exception when others then if SQLERRM<>'CAMPANA_YA_INICIADA' then raise;end if;end;
 st:=public.goxion_push_campaign_state(cid);ver:=(st->>'version')::int;cyc:=(st->>'cycle')::int;
 if (st->>'active')::boolean is not true or public.goxion_push_campaign_mark(cid,'notificaciones-nov2026',ver,cyc,0,'push_activacion',null) then raise exception 'no device credited';end if;
 if (public.goxion_push_campaign_claim(cid)->>'ok')::boolean then raise exception 'premature claim';end if;
 begin update public.gamificacion set misiones_version=ver+1 where cliente_id=cid;raise exception 'reset bypass';exception when others then if SQLERRM<>'CAMPANA_PUSH_EN_CURSO' then raise;end if;end;
 begin update public.gamificacion set cupon_reclamado=true,cupon_reclamado_ciclo=cyc where cliente_id=cid;raise exception 'claim bypass';exception when others then if SQLERRM<>'CANJE_PUSH_REQUIERE_RPC' then raise;end if;end;
 select cliente_id into other_id from public.goxion_push_campaign_rounds where cliente_id<>cid limit 1;
 did:=public.goxion_push_register_channel(cid,'official','https://fcm.googleapis.com/n2-fake-one',repeat('a',87),repeat('b',22),array['cuenta']);
 did2:=public.goxion_push_register_channel(cid,'official','https://fcm.googleapis.com/n2-fake-two',repeat('a',87),repeat('b',22),array['servicios']);
 d_other:=public.goxion_push_register_channel(other_id,'official','https://fcm.googleapis.com/n2-fake-other',repeat('a',87),repeat('b',22),array['cuenta']);
 if did is null or did2 is null or d_other is null then raise exception 'device fixture';end if;
 if not public.goxion_push_campaign_mark(cid,'notificaciones-nov2026',ver,cyc,0,'push_activacion',did)
 or public.goxion_push_campaign_mark(cid,'notificaciones-nov2026',ver,cyc,0,'push_activacion',did)
 or public.goxion_push_campaign_mark(cid,'notificaciones-nov2026',ver,cyc,1,'push_feedback_si',d_other)
 or public.goxion_push_campaign_mark(cid,'notificaciones-nov2026',ver+1,cyc,1,'push_feedback_si',did)
 or public.goxion_push_campaign_mark(cid,null,ver,cyc,1,'push_feedback_si',did)
 then raise exception 'ownership or idempotence';end if;
 if (public.goxion_push_campaign_claim(cid)->>'ok')::boolean then raise exception 'claim before feedback';end if;
 if not public.goxion_push_campaign_mark(cid,'notificaciones-nov2026',ver,cyc,1,'push_feedback_no',did) then raise exception 'honest negative answer not accepted';end if;
 if public.goxion_push_campaign_mark(cid,'notificaciones-nov2026',ver,cyc,1,'push_feedback_si',did) then raise exception 'feedback duplicate';end if;
 got:=public.goxion_push_campaign_claim(cid);
 if (got->>'ok')::boolean is not true or (got->>'descuento')::numeric<>10 then raise exception 'claim failed: %',got;end if;
 if (public.goxion_push_campaign_claim(cid)->>'ya_reclamado')::boolean is not true then raise exception 'claim replay';end if;
 select benefit_id into b from public.goxion_push_campaign_rounds where cliente_id=cid;
 select periodo_inicio into per from public.beneficios_programados where id=b;
 if b is null or per is null or (select count(*) from public.beneficios_programados where cliente_id=cid)<>before_benefits+1 then raise exception 'unique canonical benefit';end if;
 if (public.goxion_beneficios_periodo(cid,per,100,100)->>'total')::numeric<>10 then raise exception '10 percent calculation';end if;
 if exists(select 1 from jsonb_array_elements(public.goxion_beneficios_periodo(cid,per,100,95)->'detalles') x where x->>'id'=b::text) then raise exception 'stacked with existing discount';end if;
 insert into public.beneficios_programados(cliente_id,origen,origen_ref,concepto,tipo,valor,modo,periodo_inicio,periodos_total,periodos_consumidos,prioridad,estado,activo)
 values(cid,'misiones','n2-qa-test-other','Synthetic competing benefit','porcentaje',5,'una_vez_elegible',per,1,0,90,'activo',true);
 totals:=public.goxion_beneficios_periodo(cid,per,100,100);
 if (totals->>'total')::numeric<>5 or exists(select 1 from jsonb_array_elements(totals->'detalles') x where x->>'id'=b::text) then raise exception 'stacked with programmed benefit';end if;
 got:=public.goxion_push_campaign_admin();
 if (got->>'activeCustomers')::int<>2 or (got->>'completed')::int<>1 or (got->>'claimed')::int<>1 or got::text like '%fcm.googleapis.com%' then raise exception 'admin aggregate/privacy';end if;
 update public.goxion_push_campaigns set starts_at=now()-interval '31 days',ends_at=now()-interval '1 day' where id='notificaciones-nov2026';
 st:=public.goxion_push_campaign_state(other_id);
 if (st->>'active')::boolean or public.goxion_push_campaign_mark(other_id,'notificaciones-nov2026',(st->>'version')::int,(st->>'cycle')::int,0,'push_activacion',d_other)
 or (public.goxion_push_campaign_claim(other_id)->>'ok')::boolean then raise exception 'expired progress/claim';end if;
end $test$;
select 'N2 QA PASS' as result;
