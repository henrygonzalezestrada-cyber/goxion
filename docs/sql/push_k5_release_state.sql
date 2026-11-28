-- K5: account/version-owned news completion and campaign activation metadata.
-- No campaign, grant, coupon, or notice is created by this migration.
create table public.goxion_release_seen (
 cliente_id uuid not null references public.clientes(id) on delete cascade,
 version text not null check (length(version) between 1 and 100),
 completed_at timestamptz not null default now(),
 primary key(cliente_id,version)
);
alter table public.goxion_release_seen enable row level security;
revoke all on public.goxion_release_seen from public,anon,authenticated;
grant select,insert on public.goxion_release_seen to service_role;
-- Campaign dates are independent of the long-term notification transport.
create table public.goxion_push_campaigns (
 id text primary key check(length(id) between 1 and 100),
 starts_at timestamptz not null,
 ends_at timestamptz not null check(ends_at>starts_at),
 discount_pct numeric not null check(discount_pct>0 and discount_pct<=100),
 discount_cap_mxn numeric not null check(discount_cap_mxn>0)
);
create table public.goxion_push_campaign_rounds (
 campaign_id text not null references public.goxion_push_campaigns(id),
 cliente_id uuid not null references public.clientes(id) on delete cascade,
 mission_version integer not null,
 coupon_cycle integer not null,
 primary key(campaign_id,cliente_id),
 unique(cliente_id,mission_version),
 unique(cliente_id,coupon_cycle)
);
alter table public.goxion_push_campaigns enable row level security;
alter table public.goxion_push_campaign_rounds enable row level security;
revoke all on public.goxion_push_campaigns,public.goxion_push_campaign_rounds from public,anon,authenticated;
grant select,insert,update on public.goxion_push_campaigns,public.goxion_push_campaign_rounds to service_role;
