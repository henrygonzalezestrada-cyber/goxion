-- Un principal de Admin, separado de los perfiles de cliente.
alter table public.notificaciones_admin
 add column gx_prioridad smallint check(gx_prioridad between 1 and 3),
 add column gx_archivado boolean not null default false,
 add column gx_pospuesto timestamptz,
 add column gx_eliminado timestamptz;
create view public.gx_admin_avisos_v1 with(security_invoker=true) as
 select n.id,n.tipo,n.cliente_id,n.titulo,n.mensaje,n.referencia,n.created_at,n.leida,
 coalesce(n.gx_prioridad,case when n.tipo in ('legal_baja_pendiente','error','incidencia','alerta','falla') or n.titulo ilike '%por conciliar%' then 1 when n.tipo in ('pedidos','registro','pago_revision','soporte','cancelacion_solicitada','cancelacion','prorroga','activacion') then 2 else 3 end) prioridad,
 n.gx_archivado archivado,n.gx_pospuesto pospuesto,n.gx_eliminado eliminado,
 p.entregado_en,p.revision_en,
 case when n.tipo='pedidos' then p.entregado_en is not null when n.tipo='pago_revision' then coalesce(m.aprobado_en is not null or x.estado in ('aprobado','rechazado'),false) else false end resuelto
 from public.notificaciones_admin n left join public.goxion_pedidos_v1 p on p.aviso_id=n.id
 left join public.goxion_comprobantes_mensuales_envios_v1 m on n.tipo='pago_revision' and m.id::text=n.referencia and m.cliente_id=n.cliente_id
 left join public.goxion_b2_comprobantes x on n.tipo='pago_revision' and x.id::text=n.referencia and x.cliente_id=n.cliente_id;
revoke all on public.gx_admin_avisos_v1 from public,anon,authenticated;
grant select on public.gx_admin_avisos_v1 to service_role;

create table public.gx_admin_dispositivos_v1(
 id uuid primary key default gen_random_uuid(),endpoint text unique not null,
 claves jsonb not null, preferencias jsonb not null,vence timestamptz not null default now()+interval '30 days'
);
create table public.gx_admin_envios_v1(
 dispositivo uuid references public.gx_admin_dispositivos_v1 on delete cascade,
 aviso uuid references public.notificaciones_admin on delete cascade,
 siguiente timestamptz not null default now(),intento int not null default 0,
 primary key(dispositivo,aviso)
);
create index gx_admin_envios_turno on public.gx_admin_envios_v1(siguiente);
alter table public.gx_admin_dispositivos_v1 enable row level security;
alter table public.gx_admin_envios_v1 enable row level security;
revoke all on public.gx_admin_dispositivos_v1,public.gx_admin_envios_v1 from public,anon,authenticated;
grant select,insert,update,delete on public.gx_admin_dispositivos_v1,public.gx_admin_envios_v1 to service_role;
create function public.gx_admin_encolar_v1() returns trigger language plpgsql security definer set search_path='' as $$
begin
 if tg_op='INSERT' or new.gx_pospuesto is not null then
  insert into public.gx_admin_envios_v1(dispositivo,aviso,siguiente)
  select id,new.id,coalesce(new.gx_pospuesto,now()) from public.gx_admin_dispositivos_v1 where vence>now()
  on conflict(dispositivo,aviso) do update set siguiente=excluded.siguiente,intento=0;
 end if;
 return new;
end $$;
revoke all on function public.gx_admin_encolar_v1() from public,anon,authenticated;
create trigger gx_admin_encolar after insert or update of gx_pospuesto on public.notificaciones_admin for each row execute function public.gx_admin_encolar_v1();
create function public.gx_admin_turno_v1() returns table(dispositivo uuid,aviso uuid,intento int) language sql set search_path='' as $$
 with turno as (select t.dispositivo,t.aviso from public.gx_admin_envios_v1 t
 where t.siguiente<=now() order by t.siguiente limit 80 for update skip locked)
 update public.gx_admin_envios_v1 e set siguiente=now()+interval '5 minutes',intento=e.intento+1
 from turno where e.dispositivo=turno.dispositivo and e.aviso=turno.aviso returning e.dispositivo,e.aviso,e.intento
$$;
revoke all on function public.gx_admin_turno_v1() from public,anon,authenticated;
grant execute on function public.gx_admin_turno_v1() to service_role;

-- Sin URL ni secretos incrustados. No hay llamadas hasta configurar ambos valores de Vault.
create function public.gx_admin_despertar_v1() returns void language plpgsql security definer set search_path='' as $$
declare u text; k text;
begin
 if not exists(select from public.gx_admin_envios_v1 where siguiente<=now()) then return;end if;
 select decrypted_secret into u from vault.decrypted_secrets where name='gx_admin_dispatch_url';
 select decrypted_secret into k from vault.decrypted_secrets where name='gx_admin_dispatch_token';
 if length(k)>=32 and u ~ '^https://[a-z0-9]+[.]supabase[.]co/functions/v1/admin-operaciones$' then
 perform net.http_post(url:=u,headers:=jsonb_build_object('Content-Type','application/json','X-GX-Dispatch',k),body:='{}'::jsonb,timeout_milliseconds:=45000);
 end if;
end $$;
revoke all on function public.gx_admin_despertar_v1() from public,anon,authenticated;
select cron.schedule('gx-admin-avisos-v1','* * * * *','select public.gx_admin_despertar_v1()');
