-- N2: additive K5 campaign. Requires push_k5_release_state and N1.
-- This migration never starts a campaign or opens the official gate.
alter table public.goxion_push_campaigns alter column discount_cap_mxn drop not null;
alter table public.goxion_push_campaign_rounds
 add column claimed_at timestamptz,
 add column benefit_id uuid unique references public.beneficios_programados(id);
create function public.goxion_push_official_tasks() returns text
language sql immutable set search_path='' as $$
 select E'Activa tus avisos [PUSH_OFICIAL_ACTIVAR]\nComparte tu experiencia [PUSH_OFICIAL_FEEDBACK]';
$$;

-- Deliberate release operation (N4), one 30-day window from the actual launch.
-- Never silently replace an unfinished round or lose its historic progress.
create function public.goxion_push_start_campaign() returns jsonb
language plpgsql security invoker set search_path='' as $$
declare v_id constant text:='notificaciones-nov2026'; v_start timestamptz:=statement_timestamp(); v_count integer;
begin
 lock table public.goxion_push_campaigns in share row exclusive mode;
 lock table public.gamificacion in share row exclusive mode;
 if not exists(select 1 from public.goxion_push_settings where singleton and official_enabled) then raise exception 'PUSH_GATE_CERRADO'; end if;
 if exists(select 1 from public.goxion_push_campaigns where id=v_id) then raise exception 'CAMPANA_YA_INICIADA'; end if;
 if exists(select 1 from public.clientes c left join public.gamificacion g on g.cliente_id=c.id
  where public.goxion_push_channel_eligible(c.id,'official') and
   (g.id is null or (g.misiones_activas=true and coalesce(g.cupon_reclamado_ciclo,0)<coalesce(g.cupon_ciclo,1))))
 then raise exception 'RONDAS_ANTERIORES_PENDIENTES'; end if;
 insert into public.goxion_push_campaigns(id,starts_at,ends_at,discount_pct,discount_cap_mxn)
 values(v_id,v_start,v_start+interval '30 days',10,null);
 with assigned as (
  update public.gamificacion g set misiones_activas=true,descuento=10,
   tareas=public.goxion_push_official_tasks(),misiones_version=greatest(1,g.misiones_version)+1,
   cupon_ciclo=greatest(1,g.cupon_ciclo)+1,cupon_reclamado=false,cupon_reclamado_at=null,updated_at=v_start
  where public.goxion_push_channel_eligible(g.cliente_id,'official')
  returning g.cliente_id,g.misiones_version,g.cupon_ciclo
 ) insert into public.goxion_push_campaign_rounds(campaign_id,cliente_id,mission_version,coupon_cycle)
 select v_id,cliente_id,misiones_version,cupon_ciclo from assigned;
 get diagnostics v_count=row_count;
 if v_count=0 then raise exception 'SIN_CLIENTES_ELEGIBLES'; end if;
 return jsonb_build_object('campaignId',v_id,'assigned',v_count,'startsAt',v_start,'endsAt',v_start+interval '30 days');
end $$;

-- Account and version scoped; an expired or historical round is not creditable.
create function public.goxion_push_campaign_state(p_cliente_id uuid) returns jsonb
language sql stable security invoker set search_path='' as $$
 select jsonb_build_object('campaignId',r.campaign_id,'version',r.mission_version,'cycle',r.coupon_cycle,
  'startsAt',c.starts_at,'endsAt',c.ends_at,'claimed',r.claimed_at is not null,
  'active',c.starts_at<=now() and now()<c.ends_at and r.claimed_at is null
   and c.discount_pct=10 and c.discount_cap_mxn is null and g.misiones_activas=true
   and g.descuento=10 and g.tareas=public.goxion_push_official_tasks()
   and g.cupon_reclamado_ciclo<g.cupon_ciclo and public.goxion_push_channel_eligible(p_cliente_id,'official'))
 from public.goxion_push_campaign_rounds r join public.goxion_push_campaigns c on c.id=r.campaign_id
 join public.gamificacion g on g.cliente_id=r.cliente_id and g.misiones_version=r.mission_version and g.cupon_ciclo=r.coupon_cycle
 where r.cliente_id=p_cliente_id;
$$;

-- Only the private Edge invokes this RPC, after verifying signed test receipt.
-- The row lock serializes progress and claim. Device ownership is checked again.
create function public.goxion_push_campaign_mark(p_cliente_id uuid,p_campaign text,p_version integer,p_cycle integer,p_index integer,p_origin text,p_device uuid default null)
returns boolean language plpgsql security invoker set search_path='' as $$
declare st jsonb; n integer; line text; tag text;
begin
 perform 1 from public.gamificacion where cliente_id=p_cliente_id for update;
 st:=public.goxion_push_campaign_state(p_cliente_id);
 if coalesce((st->>'active')::boolean,false) is not true or (st->>'campaignId') is distinct from p_campaign
  or (st->>'version')::int is distinct from p_version or (st->>'cycle')::int is distinct from p_cycle then return false; end if;
 if p_index=0 and p_origin='push_activacion' then tag:='PUSH_OFICIAL_ACTIVAR';
 elsif p_index=1 and p_origin in ('push_feedback_si','push_feedback_no') and p_device is not null then tag:='PUSH_OFICIAL_FEEDBACK';
 else return false; end if;
 if not exists(select 1 from public.goxion_push_devices d where d.cliente_id=p_cliente_id and d.channel='official'
   and d.expires_at>now() and (p_device is null or d.id=p_device)) then return false; end if;
 line:=split_part(public.goxion_push_official_tasks(),E'\n',p_index+1);
 insert into public.cliente_misiones_progreso(cliente_id,misiones_version,mision_index,mision_key,tipo,origen)
 values(p_cliente_id,p_version,p_index,line,tag,p_origin)
 on conflict(cliente_id,misiones_version,mision_index) do nothing;
 get diagnostics n=row_count; return n=1;
end $$;

-- Current coupon trigger remains the ONLY writer of programmed mission benefits.
-- Exact server evidence, one cycle, atomic claim; historical pilot never enters here.
create function public.goxion_push_campaign_claim(p_cliente_id uuid) returns jsonb
language plpgsql security invoker set search_path='' as $$
declare g public.gamificacion%rowtype; r public.goxion_push_campaign_rounds%rowtype; st jsonb; b uuid; t timestamptz:=statement_timestamp();
begin
 select * into g from public.gamificacion where cliente_id=p_cliente_id for update;
 select * into r from public.goxion_push_campaign_rounds where cliente_id=p_cliente_id and mission_version=g.misiones_version and coupon_cycle=g.cupon_ciclo for update;
 if r.campaign_id is null or g.tareas<>public.goxion_push_official_tasks() or g.descuento<>10 then return jsonb_build_object('ok',false,'error','Campaña no disponible'); end if;
 if r.claimed_at is not null and r.benefit_id is not null then
  return jsonb_build_object('ok',true,'ya_reclamado',true,'cupon_reclamado',true,'descuento',10,'ciclo',r.coupon_cycle,'reclamado_at',r.claimed_at);
 end if;
 st:=public.goxion_push_campaign_state(p_cliente_id);
 if coalesce((st->>'active')::boolean,false) is not true then return jsonb_build_object('ok',false,'error','La campaña ya no está disponible'); end if;
 if (select count(*) from public.cliente_misiones_progreso p where p.cliente_id=p_cliente_id and p.misiones_version=r.mission_version and
  ((p.mision_index=0 and p.tipo='PUSH_OFICIAL_ACTIVAR' and p.origen='push_activacion' and p.mision_key=split_part(public.goxion_push_official_tasks(),E'\n',1))
  or (p.mision_index=1 and p.tipo='PUSH_OFICIAL_FEEDBACK' and p.origen in ('push_feedback_si','push_feedback_no') and p.mision_key=split_part(public.goxion_push_official_tasks(),E'\n',2))))<>2
 then return jsonb_build_object('ok',false,'error','Aún faltan misiones por completar'); end if;
 perform set_config('goxion.push_campaign_claim',p_cliente_id::text||':'||r.coupon_cycle::text,true);
 update public.gamificacion set cupon_reclamado=true,cupon_reclamado_at=t,cupon_reclamado_ciclo=r.coupon_cycle where id=g.id;
 select id into b from public.beneficios_programados where cliente_id=p_cliente_id and origen='misiones'
  and origen_ref=g.id::text||':ciclo:'||r.coupon_cycle::text and tipo='porcentaje' and valor=10 and modo='una_vez_elegible';
 if b is null then raise exception 'BENEFICIO_CANONICO_NO_GENERADO'; end if;
 perform set_config('goxion.push_campaign_claim','',true);
 update public.goxion_push_campaign_rounds set claimed_at=t,benefit_id=b where campaign_id=r.campaign_id and cliente_id=p_cliente_id;
 return jsonb_build_object('ok',true,'cupon_reclamado',true,'descuento',10,'ciclo',r.coupon_cycle,'reclamado_at',t);
end $$;

-- Guard the assigned round against generic Admin reset or accidental edits.
create function public.goxion_push_campaign_guard() returns trigger
language plpgsql security invoker set search_path='' as $$
begin
 if exists(select 1 from public.goxion_push_campaign_rounds r
   where r.cliente_id=old.cliente_id and r.coupon_cycle=new.cupon_reclamado_ciclo)
   and new.cupon_reclamado is true
   and (new.cupon_reclamado,new.cupon_reclamado_ciclo,new.cupon_reclamado_at)
    is distinct from (old.cupon_reclamado,old.cupon_reclamado_ciclo,old.cupon_reclamado_at)
   and coalesce(current_setting('goxion.push_campaign_claim',true),'')<>old.cliente_id::text||':'||new.cupon_reclamado_ciclo::text
 then raise exception 'CANJE_PUSH_REQUIERE_RPC'; end if;
 if exists(select 1 from public.goxion_push_campaign_rounds r join public.goxion_push_campaigns c on c.id=r.campaign_id
  where r.cliente_id=old.cliente_id and r.mission_version=old.misiones_version and r.coupon_cycle=old.cupon_ciclo
   and r.claimed_at is null and c.ends_at>now())
  and (new.misiones_version,new.cupon_ciclo,new.misiones_activas,new.tareas,new.descuento)
   is distinct from (old.misiones_version,old.cupon_ciclo,old.misiones_activas,old.tareas,old.descuento)
 then raise exception 'CAMPANA_PUSH_EN_CURSO'; end if;
 return new;
end $$;
create trigger goxion_push_campaign_guard before update on public.gamificacion for each row execute function public.goxion_push_campaign_guard();

-- Admin counts accounts (not devices). No subscription endpoint, key or receipt.
create function public.goxion_push_campaign_admin() returns jsonb
language sql stable security invoker set search_path='' as $$
 with clients as (
  select c.id,c.nombre,c.folio,public.goxion_push_channel_eligible(c.id,'official') as eligible,
   exists(select 1 from public.goxion_push_devices d where d.cliente_id=c.id and d.channel='official' and d.expires_at>now()) as enrolled,
   exists(select 1 from public.goxion_push_devices d where d.cliente_id=c.id and d.channel='pilot' and d.expires_at>now() and public.goxion_push_eligible(c.id)) as pilot
  from public.clientes c
 ), rounds as (
  select r.*, (select count(*)=2 from public.cliente_misiones_progreso p
    where p.cliente_id=r.cliente_id and p.misiones_version=r.mission_version
      and ((p.mision_index=0 and p.tipo='PUSH_OFICIAL_ACTIVAR' and p.origen='push_activacion')
        or (p.mision_index=1 and p.tipo='PUSH_OFICIAL_FEEDBACK' and p.origen in ('push_feedback_si','push_feedback_no')))) as completed
  from public.goxion_push_campaign_rounds r where r.campaign_id='notificaciones-nov2026'
 )
 select jsonb_build_object(
  'officialEnabled',coalesce((select official_enabled from public.goxion_push_settings where singleton),false),
  'dispatchEnabled',public.goxion_push_dispatch_enabled(),
  'eligible',(select count(*) from clients where eligible),
  'activeCustomers',(select count(*) from clients where eligible and enrolled),
  'pilotCustomers',(select count(*) from clients where pilot),
  'campaign',(select jsonb_build_object('startsAt',starts_at,'endsAt',ends_at,'discount',discount_pct) from public.goxion_push_campaigns where id='notificaciones-nov2026'),
  'assigned',(select count(*) from rounds),'completed',(select count(*) from rounds where completed),
  'claimed',(select count(*) from rounds where claimed_at is not null),
  'customers',coalesce((select jsonb_agg(jsonb_build_object('name',c.nombre,'folio',c.folio,'active',c.eligible and c.enrolled,'pilot',c.pilot,'assigned',r.cliente_id is not null,'completed',coalesce(r.completed,false),'claimed',r.claimed_at is not null) order by c.nombre,c.folio)
   from clients c left join rounds r on r.cliente_id=c.id where c.eligible or c.enrolled or c.pilot or r.cliente_id is not null),'[]'::jsonb));
$$;

revoke all on function public.goxion_push_official_tasks(),public.goxion_push_start_campaign(),public.goxion_push_campaign_state(uuid),public.goxion_push_campaign_mark(uuid,text,integer,integer,integer,text,uuid),public.goxion_push_campaign_claim(uuid),public.goxion_push_campaign_guard(),public.goxion_push_campaign_admin() from public,anon,authenticated;
grant execute on function public.goxion_push_official_tasks(),public.goxion_push_start_campaign(),public.goxion_push_campaign_state(uuid),public.goxion_push_campaign_mark(uuid,text,integer,integer,integer,text,uuid),public.goxion_push_campaign_claim(uuid),public.goxion_push_campaign_guard(),public.goxion_push_campaign_admin() to service_role;

-- Canonical function, existing production definition with one campaign-specific
-- exclusion only. The B2 source also reads goxion_estado_financiero -> this owner.
CREATE OR REPLACE FUNCTION public.goxion_beneficios_periodo(p_cliente_id uuid, p_periodo date, p_subtotal numeric, p_disponible numeric)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare
  b record;
  v_restante numeric := greatest(0,coalesce(p_disponible,0));
  v_total numeric := 0;
  v_calc numeric := 0;
  v_efectivo numeric := 0;
  v_indice integer := 0;
  v_detalles jsonb := '[]'::jsonb;
  v_promos jsonb := '{}'::jsonb;
  v_block_programmed numeric := 0;
  v_block_welcome numeric := 0;
  v_block numeric := 0;
  v_preexisting numeric := 0;
  v_base_eligible numeric := 0;
  v_available_eligible numeric := 0;
  v_welcome_service_base numeric := 0;
begin
  if p_cliente_id is null or p_periodo is null or v_restante<=0 then
    return jsonb_build_object('total',0,'detalles','[]'::jsonb,'restante',v_restante);
  end if;

  v_promos := public.goxion_promociones_periodo(p_cliente_id,p_periodo);
  v_block_programmed := greatest(0,coalesce((v_promos->'stacking'->>'base_bloqueada_programados')::numeric,0));
  v_block_welcome := greatest(0,coalesce((v_promos->'stacking'->>'base_bloqueada_bienvenida')::numeric,0));
  v_preexisting := greatest(0,greatest(0,coalesce(p_subtotal,0))-v_restante);

  select coalesce(sum(cs.monto),0) into v_welcome_service_base
  from public.cliente_servicios cs
  join public.servicios s on s.id=cs.servicio_id
  where cs.cliente_id=p_cliente_id and cs.activo=true and coalesce(s.bienvenida_elegible,true)=true;

  for b in
    select bp.*
    from public.beneficios_programados bp
    where bp.cliente_id=p_cliente_id
      and bp.activo=true
      and bp.estado not in ('consumido','finalizado','cancelado')
      and p_periodo>=bp.periodo_inicio
      and (
        (bp.modo='periodos_fijos' and p_periodo<(bp.periodo_inicio+make_interval(months=>bp.periodos_total))::date)
        or
        (bp.modo='una_vez_elegible' and not exists(
          select 1 from public.beneficio_aplicaciones ba
          where ba.beneficio_id=bp.id and ba.estado='consumido'
        ))
      )
    order by bp.prioridad,bp.created_at,bp.id
  loop
    exit when v_restante<=0;

    -- N2: a notification campaign coupon is deferred, never stacked or discarded.
    if exists(select 1 from public.goxion_push_campaign_rounds r where r.benefit_id=b.id) then
      if v_preexisting>0 or v_total>0 or coalesce((v_promos->>'total_ahorro')::numeric,0)>0
         or exists(
          select 1 from public.beneficios_programados other
          where other.cliente_id=p_cliente_id and other.id<>b.id and other.activo=true
            and other.estado not in ('consumido','finalizado','cancelado')
            and p_periodo>=other.periodo_inicio
            and ((other.modo='periodos_fijos' and p_periodo<(other.periodo_inicio+make_interval(months=>other.periodos_total))::date)
              or (other.modo='una_vez_elegible' and not exists(
                select 1 from public.beneficio_aplicaciones ba where ba.beneficio_id=other.id and ba.estado='consumido'
              )))
         ) then continue; end if;
    end if;

    v_block := case when lower(coalesce(b.origen,''))='bienvenida' then v_block_welcome else v_block_programmed end;
    v_base_eligible := case when lower(coalesce(b.origen,''))='bienvenida'
      then greatest(0,least(greatest(0,coalesce(p_subtotal,0)),v_welcome_service_base)-v_block)
      else greatest(0,greatest(0,coalesce(p_subtotal,0))-v_block) end;
    v_available_eligible := greatest(0,v_base_eligible-v_preexisting-v_total);
    if v_available_eligible<=0 then continue; end if;

    if b.tipo='porcentaje' then
      v_calc := round(v_base_eligible*(b.valor/100.0),2);
    else
      v_calc := round(b.valor,2);
    end if;

    v_efectivo := least(v_calc,v_restante,v_available_eligible);
    if v_efectivo<=0 then continue; end if;

    if b.modo='periodos_fijos' then
      v_indice := ((extract(year from age(p_periodo,b.periodo_inicio))::int*12)
                   +extract(month from age(p_periodo,b.periodo_inicio))::int)+1;
    else
      v_indice := 1;
    end if;

    v_detalles := v_detalles||jsonb_build_array(jsonb_build_object(
      'id',b.id,'origen',b.origen,'concepto',b.concepto,'tipo',b.tipo,'valor',b.valor,
      'modo',b.modo,'monto',v_efectivo,'monto_teorico',v_calc,
      'base_elegible',round(v_base_eligible,2),'base_bloqueada_promocion',round(v_block,2),
      'periodo_inicio',b.periodo_inicio,'periodo_indice',v_indice,'periodos_total',b.periodos_total
    ));
    v_total := v_total+v_efectivo;
    v_restante := greatest(0,v_restante-v_efectivo);
  end loop;

  return jsonb_build_object(
    'total',round(v_total,2),
    'detalles',v_detalles,
    'restante',round(v_restante,2),
    'stacking',jsonb_build_object(
      'base_bloqueada_programados',round(v_block_programmed,2),
      'base_bloqueada_bienvenida',round(v_block_welcome,2)
    )
  );
end;
$function$;
