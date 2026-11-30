-- N3: operational reminders on the existing financial sources and K2/N1 queue.
-- Requires N1/N2. No new scheduler, dispatch endpoint or financial writer.
-- Closed independently until the authorized N4 release.
alter table public.goxion_push_settings
 add column operational_enabled boolean not null default false;

-- Private, minimal event/scan ledger. Keep dedupe after a user clears their bell.
-- No money, names, provider endpoints or private message content.
create table public.goxion_push_operational_events(
 cliente_id uuid not null references public.clientes(id) on delete cascade,
 event_key text not null,
 kind text not null check(kind in ('pago_recordatorio','pago_mora','pago_prorroga_disponible','pago_prorroga_vencimiento','servicio_incidencia','servicio_suspension','scan_none','scan_error')),
 event_day date not null,
 slot text check(slot in ('morning','evening')),
 targets text[] not null default '{}',
 notice_id uuid unique references public.cliente_notificaciones(id) on delete set null,
 valid_until timestamptz not null,
 created_at timestamptz not null default now(),
 primary key(cliente_id,event_key)
);
create index goxion_push_operational_events_day_idx on public.goxion_push_operational_events(event_day,kind);
alter table public.goxion_push_operational_events enable row level security;
revoke all on public.goxion_push_operational_events from public,anon,authenticated;
grant select,insert,update,delete on public.goxion_push_operational_events to service_role;

create function public.goxion_push_operational_enabled() returns boolean
language sql stable security invoker set search_path='' as $$
 select coalesce((select official_enabled and dispatch_enabled and operational_enabled from public.goxion_push_settings where singleton),false);
$$;

-- Customer-local civil time. Two bounded billing windows; no catch-up/out-of-hours
-- push. N4 confirms these proposed hours with Henry before enabling.
create function public.goxion_push_billing_slot(p_now timestamptz) returns text
language sql immutable set search_path='' as $$
 select case when (p_now at time zone 'America/Mexico_City')::time>=time '10:00'
             and (p_now at time zone 'America/Mexico_City')::time<time '12:00' then 'morning'
             when (p_now at time zone 'America/Mexico_City')::time>=time '17:00'
             and (p_now at time zone 'America/Mexico_City')::time<time '19:00' then 'evening'
             else null end;
$$;
create function public.goxion_push_service_window(p_now timestamptz) returns boolean
language sql immutable set search_path='' as $$
 select (p_now at time zone 'America/Mexico_City')::time>=time '09:00'
    and (p_now at time zone 'America/Mexico_City')::time<time '20:00';
$$;

-- Pure schedule selection: calendar dates come exclusively from the verified
-- financial snapshot. No monetary calculation; original day +2/5/8/10 only,
-- no mora while an approved agreement protects the obligation.
create function public.goxion_push_billing_kind(p_today date,p_original date,p_pactada date,p_slot text)
returns text language sql immutable set search_path='' as $$
 select case
 when p_today is null or p_original is null then null
 when p_slot='evening' and p_today=p_original and p_pactada is null then 'pago_prorroga_disponible'
 when p_slot is distinct from 'morning' then null
 when p_pactada is not null and p_today=p_pactada then 'pago_prorroga_vencimiento'
 when p_pactada is not null and p_today<p_pactada then null
 when p_today=p_original then 'pago_recordatorio'
 when p_today-p_original in (2,5,8,10) then 'pago_mora'
 else null end;
$$;

-- A quote is the same read-only permission check used by Mi Espacio to offer
-- the self-managed extension. Never create/approve an agreement here.
create function public.goxion_push_extension_eligible(p_cliente_id uuid,p_today date,p_cargo_id uuid)
returns boolean language plpgsql security invoker set search_path='' as $$
declare q jsonb;
begin
 if p_today is distinct from (clock_timestamp() at time zone 'America/Mexico_City')::date then return false; end if;
 q:=public.goxion_prorroga_auto_cotizar(p_cliente_id,p_today+1,p_cargo_id);
 return coalesce((q->>'ok')::boolean,false) and coalesce((q->>'importe_pactado_centavos')::numeric,0)>0;
exception when others then return false; -- fail closed if the owner denies or cannot verify
end $$;

-- Normalize just the due/paid/review/approved agreement facts from the SINGLE
-- correct financial source. B2 never falls back to the global legacy balance.
-- Billing candidates are account-scoped; payment proof review is charge-scoped
-- when B2 has explicit proof targets. Unknown/global review blocks all.
create function public.goxion_push_billing_candidates(p_cliente_id uuid,p_today date,p_slot text)
returns table(target_key text,kind text)
language plpgsql security invoker set search_path='' as $$
declare c record; q jsonb; line jsonb; cyc uuid; oid uuid; orig date; pact date; k text; b2 boolean;
begin
 if p_today is null or p_slot is null or p_slot not in ('morning','evening') or not public.goxion_push_channel_eligible(p_cliente_id,'official') then return; end if;
 select id,periodo_pendiente,pago_en_revision,pago_revision_estado into c
 from public.clientes where id=p_cliente_id;
 if not found or c.periodo_pendiente is null then return; end if;
 -- A confirmed full-period receipt suppresses stale notices even if the
 -- customer summary has not yet been refreshed. Partial proofs use other state.
 if exists(select 1 from public.pagos p where p.cliente_id=p_cliente_id and lower(coalesce(p.estado,'pagado'))='pagado'
   and public.goxion_period_key(coalesce(p.periodo,p.fecha::text))=to_char(c.periodo_pendiente,'YYYY-MM')) then return; end if;
 b2:=exists(select 1 from public.goxion_b2_regimen_cliente r where r.cliente_id=p_cliente_id and r.activo);
 if b2 then
  select id into cyc from public.goxion_b2_ciclos cy where cy.cliente_id=p_cliente_id and cy.periodo=c.periodo_pendiente and cy.estado='pendiente';
  if not found then return; end if;
  if (c.pago_en_revision is true or lower(coalesce(c.pago_revision_estado,''))='revision')
    and not exists(select 1 from public.goxion_b2_comprobantes p where p.cliente_id=p_cliente_id and p.ciclo_id=cyc and p.estado='reportado')
  then return; end if;
  q:=public.goxion_b2_cotizar_ciclo(p_cliente_id,c.periodo_pendiente,p_today);
  if coalesce((q->>'ok')::boolean,false) is not true or coalesce((q->>'cobrable')::boolean,false) is not true
   or q->>'modo'<>'b2_multifecha' or (q->>'periodo')::date is distinct from c.periodo_pendiente
   or jsonb_typeof(q->'cargos') is distinct from 'array' then return; end if;
  for line in select value from jsonb_array_elements(q->'cargos') loop
   if (line->>'pagado')::boolean is distinct from false or coalesce((line->>'total_centavos')::numeric,0)<=0 then continue; end if;
   oid:=(line->>'cargo_id')::uuid; orig:=(line->>'vence')::date;
   if oid is null or orig is null then continue; end if;
   -- Use the canonical charge ownership, period and liquidado safety check.
   if not exists(select 1 from public.goxion_b2_cargos b where b.id=oid and b.cliente_id=p_cliente_id and b.ciclo_id=cyc
    and b.periodo=c.periodo_pendiente and not b.liquidado and b.fecha_vencimiento=orig) then continue; end if;
   if exists(select 1 from public.goxion_b2_comprobantes p where p.cliente_id=p_cliente_id and p.ciclo_id=cyc and p.estado='reportado'
     and (coalesce(cardinality(p.cargos_solicitados),0)=0 or oid=any(p.cargos_solicitados))) then continue; end if;
   pact:=case when line->>'prorroga_estado'='aprobada' then (line->>'fecha_pactada')::date end;
   if line->>'prorroga_estado'='aprobada' and (pact is null or pact<=orig or pact>orig+10) then continue; end if;
   k:=public.goxion_push_billing_kind(p_today,orig,pact,p_slot);
   if k is null or (k='pago_prorroga_disponible' and not public.goxion_push_extension_eligible(p_cliente_id,p_today,oid)) then continue; end if;
   target_key:='b2:'||oid::text||':'||orig::text||':'||coalesce(pact::text,'-');kind:=k;return next;
  end loop;
 else
  if c.pago_en_revision is true or lower(coalesce(c.pago_revision_estado,''))='revision' then return; end if;
  q:=public.goxion_estado_financiero(p_cliente_id,p_today);
  if (q->>'periodo')::date is distinct from c.periodo_pendiente or (q->>'fecha_calculo')::date is distinct from p_today
   or (q->>'esta_pagado_periodo')::boolean is distinct from false or (q->>'pago_en_revision')::boolean is distinct from false
   or coalesce((q->>'total_actual')::numeric,0)<=0 then return; end if;
  orig:=(q->>'fecha_corte_original')::date;
  pact:=case when (q->'acuerdo_cobro'->>'activo')::boolean is true then (q->>'fecha_pactada')::date end;
  if orig is null or ((q->'acuerdo_cobro'->>'activo')::boolean is true and (pact is null or pact<=orig or pact>orig+10)) then return; end if;
  k:=public.goxion_push_billing_kind(p_today,orig,pact,p_slot);
  if k is null or (k='pago_prorroga_disponible' and not public.goxion_push_extension_eligible(p_cliente_id,p_today,null)) then return; end if;
  target_key:='global:'||c.periodo_pendiente::text||':'||orig::text||':'||coalesce(pact::text,'-');kind:=k;return next;
 end if;
end $$;

-- Aggregate multi-date obligations into ONE message per customer/slot. To avoid
-- misleading copy, the highest-priority matching type owns the text and targets.
create function public.goxion_push_billing_snapshot(p_cliente_id uuid,p_today date,p_slot text)
returns jsonb language sql security invoker set search_path='' as $$
 with candid as (
  select b.kind,array_agg(distinct b.target_key order by b.target_key) targets
  from public.goxion_push_billing_candidates(p_cliente_id,p_today,p_slot) b group by b.kind
 )
 select jsonb_build_object('kind',c.kind,'targets',to_jsonb(c.targets))
 from candid c order by case c.kind when 'pago_prorroga_vencimiento' then 0 when 'pago_recordatorio' then 1 when 'pago_mora' then 2 else 3 end limit 1;
$$;

-- Incident identity changes only on a real activation/content/scope change,
-- NOT when Admin saves the same alert. An existing live alert at migration
-- has no new event ID: no retroactive broadcast.
alter table public.alertas add column push_event_id uuid, add column push_event_at timestamptz;
create function public.goxion_push_alert_event() returns trigger
language plpgsql security invoker set search_path='' as $$
begin
 if new.activa is not true then new.push_event_id:=null;new.push_event_at:=null;
 elsif TG_OP='INSERT' then new.push_event_id:=gen_random_uuid();new.push_event_at:=clock_timestamp();
 elsif (new.activa,new.plataforma,new.falla,new.mensaje) is distinct from (old.activa,old.plataforma,old.falla,old.mensaje) then
  new.push_event_id:=gen_random_uuid();new.push_event_at:=clock_timestamp();
 else new.push_event_id:=old.push_event_id;new.push_event_at:=old.push_event_at;
 end if;
 return new;
end $$;
create trigger gx_push_alert_event before insert or update on public.alertas for each row execute function public.goxion_push_alert_event();

-- Exact platform scope from the existing active service relationship; the
-- literal Admin 'Todos los servicios' is the only global scope (not blanks).
create function public.goxion_push_alert_affects(p_cliente_id uuid,p_platform text)
returns boolean language sql stable security invoker set search_path='' as $$
 select exists(select 1 from public.cliente_servicios cs left join public.servicios s on s.id=cs.servicio_id
  where cs.cliente_id=p_cliente_id and cs.activo
  and (lower(btrim(coalesce(p_platform,''))) in ('todos','todos los servicios')
    or (nullif(lower(btrim(coalesce(p_platform,''))),'') is not null
     and lower(btrim(coalesce(s.nombre,case when cs.servicio_id is null then cs.nombre end,'')))=lower(btrim(p_platform)))));
$$;

-- Narrow suspension exception: an ALREADY consented official device may receive
-- one factual status transition, never enroll a suspended account or send other
-- notices there. Legal rejection, revocation, expiry and kill switches still win.
create function public.goxion_push_suspended_allowed(p_cliente_id uuid)
returns boolean language sql stable security invoker set search_path='' as $$
 select public.goxion_push_operational_enabled()
 and exists(select 1 from public.clientes c where c.id=p_cliente_id and lower(c.estado)='suspendido'
 and coalesce((public.goxion_legal_estado_acceso(c.id)->>'bloquea_operaciones')='false',false));
$$;

-- One dedupe owner for generated notices, independent of whether the customer
-- deletes the visible bell entry. Fixed copy, no caller-supplied title/message.
create function public.goxion_push_write_operational(p_cliente_id uuid,p_key text,p_kind text,p_day date,p_slot text,p_targets text[],p_until timestamptz,p_now timestamptz)
returns boolean language plpgsql security invoker set search_path='' as $$
declare nid uuid; title text; msg text; ref text; prio smallint:=2; n int;
begin
 if not public.goxion_push_operational_enabled() then return false; end if;
 if p_kind='pago_recordatorio' then title:='Hoy es tu fecha de pago';msg:='Consulta el saldo y las opciones de pago de tu cuenta.';ref:='estado-cuenta';
 elsif p_kind='pago_mora' then title:='Tienes un pago pendiente';msg:='Revisa tu estado de cuenta actualizado y las opciones para regularizarlo.';ref:='estado-cuenta';
 elsif p_kind='pago_prorroga_disponible' then title:='Puedes solicitar una prórroga';msg:='Si necesitas más tiempo, revisa la opción de prórroga disponible en Mi Espacio.';ref:='estado-cuenta';
 elsif p_kind='pago_prorroga_vencimiento' then title:='Hoy es tu fecha acordada';msg:='Recuerda revisar el pago de tu prórroga en Mi Espacio.';ref:='estado-cuenta';
 elsif p_kind='servicio_incidencia' then title:='Aviso sobre un servicio';msg:='Hay una incidencia vigente que afecta a uno de tus servicios. Consulta el aviso en Mi Espacio.';ref:='servicios';
 elsif p_kind='servicio_suspension' then title:='Tu cuenta cambió de estado';msg:='Tu cuenta ha sido suspendida. Consulta las opciones de atención en Mi Espacio.';ref:='estado-cuenta';prio:=3;
 elsif p_kind not in ('scan_none','scan_error') then return false;
 end if;
 insert into public.goxion_push_operational_events(cliente_id,event_key,kind,event_day,slot,targets,valid_until,created_at)
 values(p_cliente_id,p_key,p_kind,p_day,p_slot,coalesce(p_targets,'{}'),p_until,p_now)
 on conflict(cliente_id,event_key) do nothing;
 get diagnostics n=row_count;
 if n<>1 or title is null then return false; end if;
 insert into public.cliente_notificaciones(cliente_id,tipo,titulo,mensaje,referencia,prioridad,dedupe_key,created_at)
 values(p_cliente_id,p_kind,title,msg,ref,prio,p_key,p_now) on conflict do nothing returning id into nid;
 if nid is null then return false; end if;
 update public.goxion_push_operational_events set notice_id=nid where cliente_id=p_cliente_id and event_key=p_key;
 return true;
end $$;

-- Actual state transition, not inference from +11. If disabled at transition
-- the customer receives no retroactive suspension notification on rollout.
create function public.goxion_push_suspension_event() returns trigger
language plpgsql security invoker set search_path='' as $$
declare t timestamptz:=clock_timestamp();
begin
 if lower(new.estado) is distinct from lower(old.estado) and (lower(new.estado)='suspendido' or lower(old.estado)='suspendido') then
  update public.goxion_push_operational_events set valid_until=least(valid_until,t) where cliente_id=new.id and kind='servicio_suspension' and valid_until>t;
 end if;
 if lower(new.estado)='suspendido' and lower(coalesce(old.estado,''))<>'suspendido'
 and public.goxion_push_suspended_allowed(new.id)
 and exists(select 1 from public.goxion_push_devices d where d.cliente_id=new.id and d.channel='official'
 and d.expires_at>t and 'importante'=any(d.categories)) then
  perform public.goxion_push_write_operational(new.id,'n3:suspension:'||gen_random_uuid()::text,'servicio_suspension',(t at time zone 'America/Mexico_City')::date,null,'{}',t+interval '24 hours',t);
 end if;
 return new;
exception when others then
 -- Notification failure must NEVER roll back an operational suspension.
 return new;
end $$;
create trigger gx_push_suspension_event after update of estado on public.clientes
for each row execute function public.goxion_push_suspension_event();

-- Called from the existing authenticated dispatcher. One scan per customer per
-- window; no scheduled catch-up; source failure isolated per account.
create function public.goxion_push_emit_operational(p_now timestamptz default clock_timestamp())
returns integer language plpgsql security invoker set search_path='' as $$
declare day date; sl text; cutoff timestamptz; c record; a record; snap jsonb; k text; targets text[]; key text; total int:=0;
begin
 if not public.goxion_push_operational_enabled() or p_now is null then return 0; end if;
 if not pg_try_advisory_xact_lock(hashtextextended('goxion-push-operational-scan',0)) then return 0; end if;
 day:=(p_now at time zone 'America/Mexico_City')::date;sl:=public.goxion_push_billing_slot(p_now);
 delete from public.goxion_push_operational_events e where e.kind in ('scan_none','scan_error') and e.created_at<p_now-interval '7 days';
 if sl is not null then
  cutoff:=(day+case when sl='morning' then time '12:00' else time '19:00' end) at time zone 'America/Mexico_City';
  key:='n3:billing:'||day::text||':'||sl;
  for c in select distinct d.cliente_id from public.goxion_push_devices d where d.channel='official'
    and d.expires_at>p_now and 'cuenta'=any(d.categories)
    and d.created_at<=p_now and d.preferences_at<=p_now
    and public.goxion_push_channel_eligible(d.cliente_id,'official')
    and not exists(select 1 from public.goxion_push_operational_events e where e.cliente_id=d.cliente_id and e.event_key=key)
  loop
   begin
    -- Existing manual pay campaign the same day takes precedence; the
    -- evening offer is separate only from the morning automated reminder.
    if exists(select 1 from public.cliente_notificaciones n where n.cliente_id=c.cliente_id and n.tipo='campana_pay'
      and n.created_at>p_now-interval '20 hours' and n.created_at<=p_now) then snap:=null;
    else snap:=public.goxion_push_billing_snapshot(c.cliente_id,day,sl);end if;
    k:=coalesce(snap->>'kind','scan_none');
    select coalesce(array_agg(x),'{}') into targets from jsonb_array_elements_text(coalesce(snap->'targets','[]')) x;
    if public.goxion_push_write_operational(c.cliente_id,key,k,day,sl,targets,cutoff,p_now) then total:=total+1; end if;
   exception when others then
    perform public.goxion_push_write_operational(c.cliente_id,key,'scan_error',day,sl,'{}',cutoff,p_now);
   end;
  end loop;
 end if;
 if public.goxion_push_service_window(p_now) then
  for a in select id,plataforma,push_event_id,push_event_at from public.alertas where activa and push_event_id is not null
   and push_event_at<=p_now and push_event_at>p_now-interval '24 hours'
  loop
   key:='n3:incident:'||a.push_event_id::text;
   for c in select distinct d.cliente_id from public.goxion_push_devices d where d.channel='official'
    and d.expires_at>p_now and 'servicios'=any(d.categories) and greatest(d.created_at,d.preferences_at)<=a.push_event_at
    and public.goxion_push_channel_eligible(d.cliente_id,'official')
    and public.goxion_push_alert_affects(d.cliente_id,a.plataforma)
    and not exists(select 1 from public.goxion_push_operational_events e where e.cliente_id=d.cliente_id and e.event_key=key)
   loop
    -- Re-saving/chattering alert content cannot inundate a customer. Current
    -- banner and in-app history remain authoritative; at most one alert/day.
    if exists(select 1 from public.goxion_push_operational_events e where e.cliente_id=c.cliente_id and e.kind='servicio_incidencia'
      and e.created_at>p_now-interval '24 hours') then continue;end if;
    if public.goxion_push_write_operational(c.cliente_id,key,'servicio_incidencia',day,null,array[a.id::text,a.push_event_id::text],a.push_event_at+interval '24 hours',p_now) then total:=total+1;end if;
   end loop;
  end loop;
 end if;
 return total;
end $$;

-- Preserve category mapping for all old types; operational copy remains in the
-- authenticated bell and provider payload stays generic as in N1.
create or replace function public.goxion_push_category(p_tipo text) returns text
language sql immutable set search_path='' as $$
 select case when p_tipo in ('pago_acreditado','pago_incompleto','pago_rechazado','campana_pay','pago_recordatorio','pago_mora','pago_prorroga_disponible','pago_prorroga_vencimiento') then 'cuenta'
 when p_tipo in ('cancelacion','servicio_incidencia') then 'servicios'
 when p_tipo in ('cupon_disponible','campana_missions') then 'beneficios'
 when p_tipo in ('legal_actualizacion','servicio_suspension') then 'importante' else null end;
$$;

-- One guard tied to the actual notice and channel. At claim use structural
-- eligibility; immediately before provider, re-read financial/incident facts.
create function public.goxion_push_notice_allowed(p_cliente_id uuid,p_channel text,p_notice uuid,p_full boolean default true,p_now timestamptz default clock_timestamp())
returns boolean language plpgsql security invoker set search_path='' as $$
declare n record; e public.goxion_push_operational_events%rowtype; day date;
begin
 select tipo,created_at into n from public.cliente_notificaciones where id=p_notice and cliente_id=p_cliente_id;
 if not found or p_now is null then return false; end if;
 -- If an automatic reminder already exists, a later equivalent manual
 -- pay campaign stays in the bell but does not add a duplicate push.
 if n.tipo='campana_pay' and p_channel='official' and public.goxion_push_operational_enabled()
  and exists(select 1 from public.goxion_push_operational_events prev where prev.cliente_id=p_cliente_id and prev.kind in ('pago_recordatorio','pago_mora','pago_prorroga_disponible','pago_prorroga_vencimiento')
    and prev.created_at<=n.created_at and prev.created_at>n.created_at-interval '20 hours') then return false;end if;
 if n.tipo not in ('pago_recordatorio','pago_mora','pago_prorroga_disponible','pago_prorroga_vencimiento','servicio_incidencia','servicio_suspension') then
  return public.goxion_push_auto_allowed(p_cliente_id,p_channel);
 end if;
 if p_channel is distinct from 'official' or not public.goxion_push_operational_enabled() then return false; end if;
 select * into e from public.goxion_push_operational_events where notice_id=p_notice and cliente_id=p_cliente_id and kind=n.tipo;
 if not found or e.valid_until<=p_now or e.created_at>p_now then return false;end if;
 if n.tipo='servicio_suspension' then return public.goxion_push_service_window(p_now) and public.goxion_push_suspended_allowed(p_cliente_id); end if;
 if not public.goxion_push_auto_allowed(p_cliente_id,p_channel) then return false; end if;
 if n.tipo='servicio_incidencia' then
  return public.goxion_push_service_window(p_now) and exists(select 1 from public.alertas a
   where a.id::text=e.targets[1] and a.push_event_id::text=e.targets[2] and a.activa and public.goxion_push_alert_affects(p_cliente_id,a.plataforma));
 end if;
 day:=(p_now at time zone 'America/Mexico_City')::date;
 if e.event_day is distinct from day or e.slot is distinct from public.goxion_push_billing_slot(p_now) then return false; end if;
 if not p_full then return true; end if;
 -- A new payment, review, moved period/charge, approved extension, resolved
 -- incident or expiry suppresses that exact notice. Never replace it in-flight.
 return exists(select 1 from public.goxion_push_billing_candidates(p_cliente_id,day,e.slot) b where b.kind=e.kind and b.target_key=any(e.targets));
exception when others then return false;
end $$;

create function public.goxion_push_operational_status() returns jsonb
language sql stable security invoker set search_path='' as $$
 select jsonb_build_object('enabled',public.goxion_push_operational_enabled(),
  'last7Days',coalesce((select jsonb_object_agg(kind,n) from (select kind,count(*) n from public.goxion_push_operational_events where event_day>=(now() at time zone 'America/Mexico_City')::date-6 group by kind) e),'{}'::jsonb));
$$;

-- All new entrypoints are service-only; use N1's single-use dispatch ticket.
revoke all on function public.goxion_push_operational_enabled(),public.goxion_push_billing_slot(timestamptz),public.goxion_push_service_window(timestamptz),public.goxion_push_billing_kind(date,date,date,text),public.goxion_push_extension_eligible(uuid,date,uuid),public.goxion_push_billing_candidates(uuid,date,text),public.goxion_push_billing_snapshot(uuid,date,text),public.goxion_push_alert_event(),public.goxion_push_alert_affects(uuid,text),public.goxion_push_suspended_allowed(uuid),public.goxion_push_write_operational(uuid,text,text,date,text,text[],timestamptz,timestamptz),public.goxion_push_suspension_event(),public.goxion_push_emit_operational(timestamptz),public.goxion_push_notice_allowed(uuid,text,uuid,boolean,timestamptz),public.goxion_push_operational_status() from public,anon,authenticated;
grant execute on function public.goxion_push_operational_enabled(),public.goxion_push_billing_slot(timestamptz),public.goxion_push_service_window(timestamptz),public.goxion_push_billing_kind(date,date,date,text),public.goxion_push_extension_eligible(uuid,date,uuid),public.goxion_push_billing_candidates(uuid,date,text),public.goxion_push_billing_snapshot(uuid,date,text),public.goxion_push_alert_event(),public.goxion_push_alert_affects(uuid,text),public.goxion_push_suspended_allowed(uuid),public.goxion_push_write_operational(uuid,text,text,date,text,text[],timestamptz,timestamptz),public.goxion_push_suspension_event(),public.goxion_push_emit_operational(timestamptz),public.goxion_push_notice_allowed(uuid,text,uuid,boolean,timestamptz),public.goxion_push_operational_status() to service_role;

-- Exact N1 queue and budget; only generation hook and notice-aware checks.
create or replace function public.goxion_push_claim()
returns table(device_id uuid,notification_id uuid,attempt smallint)
language plpgsql security invoker set search_path='' as $$
begin
 if not public.goxion_push_dispatch_enabled() then return; end if;
 -- Notification generation errors never block unrelated existing deliveries.
 begin perform public.goxion_push_emit_operational(); exception when others then null; end;
 delete from public.goxion_push_devices d where d.expires_at<=now();
 delete from public.goxion_push_deliveries l where l.created_at<now()-interval '7 days';
 delete from public.goxion_push_rate_events r where r.reserved_at<now()-interval '7 days';
 update public.goxion_push_deliveries l set state='failed' where l.state='claimed' and l.claimed_at<now()-interval '5 minutes';
 insert into public.goxion_push_deliveries(device_id,notification_id)
 select d.id,n.id from public.goxion_push_devices d join public.cliente_notificaciones n on n.cliente_id=d.cliente_id
 where d.expires_at>now() and public.goxion_push_notice_allowed(d.cliente_id,d.channel,n.id,false)
   and n.leida_at is null and n.created_at>=greatest(d.created_at,d.preferences_at)
   and n.created_at>now()-interval '24 hours' and public.goxion_push_category(n.tipo)=any(d.categories)
   and not exists(select 1 from public.goxion_push_deliveries l where l.device_id=d.id and l.notification_id=n.id)
 order by n.created_at,d.id limit 40 on conflict do nothing;
 return query with due as (
  select l.device_id,l.notification_id from public.goxion_push_deliveries l
  join public.cliente_notificaciones n on n.id=l.notification_id
  where l.state in ('pending','retry') and l.next_attempt_at<=now() and l.attempts<3
  order by l.next_attempt_at,n.created_at,l.device_id,l.notification_id limit 20 for update of l skip locked
 )
 update public.goxion_push_deliveries l set state='claimed',attempts=l.attempts+1,claimed_at=now()
 from due where (l.device_id,l.notification_id)=(due.device_id,due.notification_id)
 returning l.device_id,l.notification_id,l.attempts;
end;
$$;

create or replace function public.goxion_push_send_current(p_device uuid,p_notice uuid,p_attempt smallint)
returns table(endpoint text,p256dh text,auth_key text)
language plpgsql security invoker set search_path='' as $$
declare d record;
begin
 select x.cliente_id,x.channel,x.endpoint,x.p256dh,x.auth_key,public.goxion_push_category(n.tipo) as category into d
 from public.goxion_push_deliveries l join public.goxion_push_devices x on x.id=l.device_id
 join public.cliente_notificaciones n on n.id=l.notification_id and n.cliente_id=x.cliente_id
 where l.device_id=p_device and l.notification_id=p_notice and l.attempts=p_attempt and l.state='claimed'
 and x.expires_at>now() and public.goxion_push_notice_allowed(x.cliente_id,x.channel,n.id,true)
 and n.leida_at is null and n.created_at>=greatest(x.created_at,x.preferences_at)
 and n.created_at>now()-interval '24 hours' and public.goxion_push_category(n.tipo)=any(x.categories);
 if not found then return; end if;
 if d.channel='official' and not public.goxion_push_reserve(d.cliente_id,'automatic',p_notice,d.category) then
  update public.goxion_push_deliveries l set state='suppressed' where l.device_id=p_device and l.notification_id=p_notice and l.attempts=p_attempt and l.state='claimed';
  return;
 end if;
 -- Budget reservation may wait for another device; recheck immediately after.
 if not public.goxion_push_notice_allowed(d.cliente_id,d.channel,p_notice,true) then return; end if;
 return query select x.endpoint,x.p256dh,x.auth_key from public.goxion_push_devices x
 join public.cliente_notificaciones n on n.id=p_notice and n.cliente_id=x.cliente_id
 join public.goxion_push_deliveries l on l.device_id=x.id and l.notification_id=n.id
 where x.id=p_device and x.cliente_id=d.cliente_id and x.channel=d.channel
 and l.state='claimed' and l.attempts=p_attempt
 and x.expires_at>now() and n.leida_at is null
 and n.created_at>=greatest(x.created_at,x.preferences_at)
 and n.created_at>now()-interval '24 hours' and public.goxion_push_category(n.tipo)=any(x.categories);
end;
$$;
