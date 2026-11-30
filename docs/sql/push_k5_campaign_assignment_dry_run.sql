-- Preview only, after N1, K5 release-state and N2 migrations.
-- No official launch or permanent assignments from this file.
begin;
update public.goxion_push_settings set official_enabled=true where singleton;
select public.goxion_push_start_campaign();
select public.goxion_push_campaign_admin() - 'customers';
rollback;
