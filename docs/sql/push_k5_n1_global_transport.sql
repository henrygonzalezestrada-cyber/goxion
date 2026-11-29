-- N1 / K5 additive transport. Apply in isolated QA first, then deploy the matching
-- Edge before enabling official_enabled. Default: pilot unchanged, official closed.
-- One dispatcher, one VAPID keyset, no additional notification writers or grants.
alter table public.goxion_push_settings
  add column official_enabled boolean not null default false,
  add column dispatch_enabled boolean not null default true;
alter table public.goxion_push_devices
  add column channel text not null default 'pilot' check(channel in ('pilot','official'));
create index goxion_push_devices_channel_owner on public.goxion_push_devices(cliente_id,channel,expires_at);

-- Persist reservations independently of devices/notices: removing and re-adding
-- a subscription cannot reset the customer-level anti-spam budget.
create table public.goxion_push_rate_events(
 cliente_id uuid not null references public.clientes(id) on delete cascade,
 kind text not null check(kind in ('automatic','test')),
 event_id uuid not null,
 category text not null check(category in ('cuenta','servicios','beneficios','importante','test')),
 reserved_at timestamptz not null default clock_timestamp(),
 primary key(cliente_id,kind,event_id)
);
create index goxion_push_rate_recent on public.goxion_push_rate_events(cliente_id,kind,reserved_at);
alter table public.goxion_push_rate_events enable row level security;
revoke all on public.goxion_push_rate_events from public,anon,authenticated;
grant select,insert,delete on public.goxion_push_rate_events to service_role;

create function public.goxion_push_dispatch_enabled() returns boolean
language sql stable security invoker set search_path='' as $$
 select coalesce((select dispatch_enabled from public.goxion_push_settings where singleton),false);
$$;

create function public.goxion_push_channel_eligible(p_cliente_id uuid,p_channel text) returns boolean
language sql stable security invoker set search_path='' as $$
 select case p_channel when 'pilot' then public.goxion_push_eligible(p_cliente_id)
 when 'official' then exists(
  select 1 from public.clientes c cross join public.goxion_push_settings s
  where c.id=p_cliente_id and s.singleton and s.official_enabled
    and lower(coalesce(c.estado,'')) in ('pagado','pendiente')
    and coalesce((public.goxion_legal_estado_acceso(c.id)->>'bloquea_operaciones')='false',false)
 ) else false end;
$$;

-- Separate device identities. An endpoint can never be inherited by another
-- account or channel. Serialize all mutations of the same customer's budget.
create function public.goxion_push_register_channel(p_cliente_id uuid,p_channel text,p_endpoint text,p_p256dh text,p_auth text,p_categories text[])
returns uuid language plpgsql security invoker set search_path='' as $$
declare d public.goxion_push_devices%rowtype; result uuid; expiration timestamptz;
begin
 perform pg_advisory_xact_lock(hashtextextended('goxion-push:'||p_cliente_id::text,0));
 if not public.goxion_push_channel_eligible(p_cliente_id,p_channel) then return null; end if;
 if p_categories is null or cardinality(p_categories) not between 1 and 4
    or not(p_categories <@ array['cuenta','servicios','beneficios','importante']::text[])
    or cardinality(p_categories)<>(select count(distinct x) from unnest(p_categories) x) then return null; end if;
 expiration:=now()+interval '90 days';
 if p_channel='pilot' then
  select least(g.expires_at,now()+interval '30 days') into expiration
  from public.goxion_push_grants g where cliente_id=p_cliente_id;
 end if;
 if expiration is null or expiration<=now() then return null; end if;
 delete from public.goxion_push_devices where cliente_id=p_cliente_id and expires_at<=now();
 select * into d from public.goxion_push_devices where endpoint=p_endpoint;
 if found then
  if d.cliente_id<>p_cliente_id or d.channel<>p_channel or d.p256dh<>p_p256dh or d.auth_key<>p_auth then return null; end if;
  update public.goxion_push_devices set categories=p_categories,preferences_at=now(),expires_at=expiration where id=d.id returning id into result;
  return result;
 end if;
 if (select count(*) from public.goxion_push_devices where cliente_id=p_cliente_id and channel=p_channel)>=2 then return null; end if;
 insert into public.goxion_push_devices(cliente_id,channel,endpoint,p256dh,auth_key,categories,expires_at)
 values(p_cliente_id,p_channel,p_endpoint,p_p256dh,p_auth,p_categories,expiration)
 on conflict(endpoint) do nothing returning id into result;
 return result;
end;
$$;
-- Compatibility for the already-deployed pilot handler; one enrollment owner.
create or replace function public.goxion_push_register(p_cliente_id uuid,p_endpoint text,p_p256dh text,p_auth text,p_categories text[])
returns uuid language sql security invoker set search_path='' as $$
 select public.goxion_push_register_channel(p_cliente_id,'pilot',p_endpoint,p_p256dh,p_auth,p_categories);
$$;

-- Opening the official app with the same browser subscription renews its lease,
-- not its preferences/cutoff. Expired consent requires manual activation again.
create function public.goxion_push_renew_official(p_cliente_id uuid,p_device uuid,p_endpoint text,p_p256dh text,p_auth text)
returns boolean language plpgsql security invoker set search_path='' as $$
declare renewed uuid;
begin
 if not public.goxion_push_channel_eligible(p_cliente_id,'official') then return false; end if;
 update public.goxion_push_devices d set expires_at=greatest(d.expires_at,now()+interval '90 days')
 where d.id=p_device and d.cliente_id=p_cliente_id and d.channel='official'
 and d.expires_at>now() and d.endpoint=p_endpoint and d.p256dh=p_p256dh and d.auth_key=p_auth
 returning d.id into renewed;
 return renewed is not null;
end;
$$;

-- When a confirmed official subscription exists, do not duplicate automatic
-- pushes into that customer's pilot installation. The pilot test stays available.
create function public.goxion_push_auto_allowed(p_cliente_id uuid,p_channel text) returns boolean
language sql stable security invoker set search_path='' as $$
 select public.goxion_push_dispatch_enabled()
 and public.goxion_push_channel_eligible(p_cliente_id,p_channel)
 and (p_channel='official' or not (
  public.goxion_push_channel_eligible(p_cliente_id,'official')
  and exists(select 1 from public.goxion_push_devices d where d.cliente_id=p_cliente_id and d.channel='official' and d.expires_at>now())
 ));
$$;

-- Customer-level rolling budget. One automatic notice can be delivered to both
-- subscribed devices without double-counting. Reserve before contacting provider,
-- even on unknown outcomes; retrying an already-reserved notice does not spend again.
create function public.goxion_push_reserve(p_cliente_id uuid,p_kind text,p_event_id uuid,p_category text)
returns boolean language plpgsql security invoker set search_path='' as $$
declare since timestamptz; gap interval; max_events integer;
begin
 if p_cliente_id is null or p_event_id is null or p_kind is null or p_category is null
 or (p_kind='test' and p_category<>'test')
 or (p_kind='automatic' and p_category not in ('cuenta','servicios','beneficios','importante'))
 or p_kind not in ('test','automatic') then return false; end if;
 perform pg_advisory_xact_lock(hashtextextended('goxion-push:'||p_cliente_id::text,0));
 since:=clock_timestamp();
 if exists(select 1 from public.goxion_push_rate_events r where r.cliente_id=p_cliente_id and r.kind=p_kind and r.event_id=p_event_id) then return p_kind='automatic'; end if;
 max_events:=3;
 gap:=case when p_kind='test' then interval '10 minutes'
 when p_category='beneficios' then interval '12 hours'
 when p_category='importante' then interval '1 hour' else interval '2 hours' end;
 if (select count(*) from public.goxion_push_rate_events r where r.cliente_id=p_cliente_id and r.kind=p_kind and r.reserved_at>since-interval '24 hours')>=max_events
 or exists(select 1 from public.goxion_push_rate_events r where r.cliente_id=p_cliente_id and r.kind=p_kind and r.category=p_category and r.reserved_at>since-gap)
 then return false; end if;
 insert into public.goxion_push_rate_events(cliente_id,kind,event_id,category,reserved_at)
 values(p_cliente_id,p_kind,p_event_id,p_category,since);
 return true;
end;
$$;

-- Manual test never targets another customer; preserve the approved pilot
-- per-device limit and add the persistent customer budget for official tests.
create function public.goxion_push_take_test(p_cliente_id uuid,p_channel text,p_device uuid)
returns table(id uuid,endpoint text,p256dh text,auth_key text)
language plpgsql security invoker set search_path='' as $$
declare d public.goxion_push_devices%rowtype;
begin
 if not public.goxion_push_dispatch_enabled() or not public.goxion_push_channel_eligible(p_cliente_id,p_channel) then return; end if;
 perform pg_advisory_xact_lock(hashtextextended('goxion-push:'||p_cliente_id::text,0));
 select * into d from public.goxion_push_devices x where x.id=p_device and x.cliente_id=p_cliente_id and x.channel=p_channel and x.expires_at>now()
 and (x.last_test_at is null or x.last_test_at<now()-interval '1 minute') for update;
 if not found then return; end if;
 if p_channel='official' and not public.goxion_push_reserve(p_cliente_id,'test',gen_random_uuid(),'test') then return; end if;
 return query update public.goxion_push_devices x set last_test_at=clock_timestamp() where x.id=d.id
 returning x.id,x.endpoint,x.p256dh,x.auth_key;
end;
$$;

-- Keep the current batch sizes and retry behavior. The existing cron and
-- single-use ticket remain the only dispatch path. Kill switch is fail closed.
create or replace function public.goxion_push_claim()
returns table(device_id uuid,notification_id uuid,attempt smallint)
language plpgsql security invoker set search_path='' as $$
begin
 if not public.goxion_push_dispatch_enabled() then return; end if;
 delete from public.goxion_push_devices d where d.expires_at<=now();
 delete from public.goxion_push_deliveries l where l.created_at<now()-interval '7 days';
 delete from public.goxion_push_rate_events r where r.reserved_at<now()-interval '7 days';
 update public.goxion_push_deliveries l set state='failed' where l.state='claimed' and l.claimed_at<now()-interval '5 minutes';
 insert into public.goxion_push_deliveries(device_id,notification_id)
 select d.id,n.id from public.goxion_push_devices d join public.cliente_notificaciones n on n.cliente_id=d.cliente_id
 where d.expires_at>now() and public.goxion_push_auto_allowed(d.cliente_id,d.channel)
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

-- Re-evaluate consent and rate limits immediately before contacting provider.
-- Rate-rejected notices remain in the in-app bell, without a delayed push.
alter table public.goxion_push_deliveries drop constraint goxion_push_deliveries_state_check;
alter table public.goxion_push_deliveries add constraint goxion_push_deliveries_state_check
 check(state in ('pending','claimed','retry','accepted','failed','suppressed'));
create or replace function public.goxion_push_send_current(p_device uuid,p_notice uuid,p_attempt smallint)
returns table(endpoint text,p256dh text,auth_key text)
language plpgsql security invoker set search_path='' as $$
declare d record;
begin
 select x.cliente_id,x.channel,x.endpoint,x.p256dh,x.auth_key,public.goxion_push_category(n.tipo) as category into d
 from public.goxion_push_deliveries l join public.goxion_push_devices x on x.id=l.device_id
 join public.cliente_notificaciones n on n.id=l.notification_id and n.cliente_id=x.cliente_id
 where l.device_id=p_device and l.notification_id=p_notice and l.attempts=p_attempt and l.state='claimed'
 and x.expires_at>now() and public.goxion_push_auto_allowed(x.cliente_id,x.channel)
 and n.leida_at is null and n.created_at>=greatest(x.created_at,x.preferences_at)
 and n.created_at>now()-interval '24 hours' and public.goxion_push_category(n.tipo)=any(x.categories);
 if not found then return; end if;
 if d.channel='official' and not public.goxion_push_reserve(d.cliente_id,'automatic',p_notice,d.category) then
  update public.goxion_push_deliveries l set state='suppressed' where l.device_id=p_device and l.notification_id=p_notice and l.attempts=p_attempt and l.state='claimed';
  return;
 end if;
 -- Budget reservation may wait for another device; recheck immediately after.
 if not public.goxion_push_auto_allowed(d.cliente_id,d.channel) then return; end if;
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

revoke all on function public.goxion_push_dispatch_enabled(),public.goxion_push_channel_eligible(uuid,text),
 public.goxion_push_register_channel(uuid,text,text,text,text,text[]),public.goxion_push_renew_official(uuid,uuid,text,text,text),
 public.goxion_push_auto_allowed(uuid,text),public.goxion_push_reserve(uuid,text,uuid,text),public.goxion_push_take_test(uuid,text,uuid)
 from public,anon,authenticated;
grant execute on function public.goxion_push_dispatch_enabled(),public.goxion_push_channel_eligible(uuid,text),
 public.goxion_push_register_channel(uuid,text,text,text,text,text[]),public.goxion_push_renew_official(uuid,uuid,text,text,text),
 public.goxion_push_auto_allowed(uuid,text),public.goxion_push_reserve(uuid,text,uuid,text),public.goxion_push_take_test(uuid,text,uuid)
 to service_role;
-- Emergency stop, after authorized release only:
-- update public.goxion_push_settings set dispatch_enabled=false where singleton;
-- Do NOT set official_enabled=true in this migration.
