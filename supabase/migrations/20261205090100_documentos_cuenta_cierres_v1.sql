-- Capture future legacy closings without changing the owner of payment approval.
-- This projection writes only the private document archive. Its failure cannot block payment.
create table if not exists goxion_documentos.cierres_globales (
 cliente_id uuid not null, periodo date not null, pago_id uuid not null unique,
 fecha_pago date not null, monto_centavos bigint not null check(monto_centavos>=0),
 corte jsonb not null, capturado_en timestamptz not null default transaction_timestamp(),
 primary key(cliente_id,periodo)
);
alter table goxion_documentos.cierres_globales enable row level security;
revoke all on goxion_documentos.cierres_globales from public,anon,authenticated,service_role;
create or replace function goxion_documentos.corte(p_cliente uuid,p_periodo date)
returns jsonb language plpgsql stable set search_path='' as $$
declare f jsonb; d jsonb; c jsonb; b jsonb; n bigint; s bigint; ds bigint; mo bigint; rc bigint; balance bigint; items jsonb; archived jsonb;
begin
  if exists(select 1 from public.clientes where id=p_cliente and periodo_pendiente=p_periodo) then
    select public.goxion_hibrido_contrato_unico_v1(p_cliente,(now() at time zone 'America/Mexico_City')::date) into f;
  end if;
  if f->>'ok'='true' and f->>'publicable'='true' and f->>'requiere_revision'='false'
     and left(f->>'periodo',10)=p_periodo::text and f->>'cliente_id'=p_cliente::text
     and jsonb_typeof(f->'total_pendiente_centavos')='number'
     and (f->>'total_pendiente_centavos')::numeric>=0 then
    d:=f->'descuentos'; c:=f->'cargos';
    select coalesce(jsonb_agg(jsonb_build_object('concepto',x->>'concepto','centavos',round((x->>'monto')::numeric*100)::bigint,'tipo',x->>'tipo') order by ord),'[]'::jsonb)
      into items from jsonb_array_elements(case when jsonb_typeof(f->'desglose')='array' then f->'desglose' else '[]'::jsonb end) with ordinality a(x,ord)
      where jsonb_typeof(x->'monto')='number' and x->>'concepto' is not null;
    if f->>'fuente_saldo'='obligaciones_b2' then
      select coalesce(jsonb_agg(jsonb_build_object('concepto',coalesce(cs.nombre,'Servicio')||' · vence '||(o->>'vence'),'centavos',(o->>'total_centavos')::bigint,'tipo','saldo_servicio') order by o->>'vence',o->>'cargo_id'),'[]'::jsonb)
      into items from jsonb_array_elements(f->'obligaciones') o
      join public.goxion_b2_cargos bc on bc.id=(o->>'cargo_id')::uuid and bc.cliente_id=p_cliente
      left join public.cliente_servicios cs on cs.id=bc.cliente_servicio_id;
    else
      select coalesce(jsonb_agg(jsonb_build_object('concepto',x->>'nombre','centavos',round((x->>'monto')::numeric*100)::bigint,'tipo','servicio') order by ord),'[]'::jsonb)||items
      into items from jsonb_array_elements(case when jsonb_typeof(f->'servicios')='array' then f->'servicios' else '[]'::jsonb end) with ordinality a(x,ord)
      where jsonb_typeof(x->'monto')='number' and x->>'nombre' is not null;
    end if;
    return jsonb_build_object('alcance','corte_verificado','fecha',f->>'fecha_calculo','fuente',f->>'fuente_saldo',
      'subtotal',round((f->>'subtotal')::numeric*100)::bigint,
      'descuentos',round((d->>'total')::numeric*100)::bigint,'promociones',round((d->>'promociones')::numeric*100)::bigint,
      'mora',round((c->>'mora')::numeric*100)::bigint,'reactivacion',round((c->>'reactivacion')::numeric*100)::bigint,
      'saldo',(f->>'total_pendiente_centavos')::bigint,'desglose',items);
  end if;
  -- Global close captured from its verified contract immediately before the final payment write.
  select e.corte into archived from goxion_documentos.cierres_globales e
   join public.pagos p on p.id=e.pago_id and p.cliente_id=e.cliente_id
   where e.cliente_id=p_cliente and e.periodo=p_periodo and p.estado='pagado'
     and public.goxion_periodo_pago_canonico(p.periodo)=e.periodo
     and p.monto*100=e.monto_centavos and p.fecha=e.fecha_pago
     and not exists(select 1 from public.goxion_b2_ciclos ci where ci.cliente_id=p_cliente and ci.periodo=p_periodo)
     and not exists(select 1 from public.pagos z where z.cliente_id=p_cliente and z.id<>p.id and z.estado='pagado' and public.goxion_periodo_pago_canonico(z.periodo)=p_periodo);
  if archived is not null then return archived; end if;
  -- A closed B2 cycle has permanent per-charge amounts; reconcile against its accredited ledger.
  select count(*),sum(b.base_centavos),sum(b.descuento_vigente_centavos+b.descuento_comercial_centavos),
    sum(b.mora_generada_centavos),sum(b.principal_pendiente_centavos+b.mora_pendiente_centavos)
  into n,s,ds,mo,balance
  from public.goxion_b2_cargos b join public.goxion_b2_ciclos ci on ci.id=b.ciclo_id
  where b.cliente_id=p_cliente and b.periodo=p_periodo and ci.liquidado_en is not null
    and not exists(select 1 from public.goxion_b2_cargos x where x.ciclo_id=ci.id and (not x.liquidado or x.principal_pendiente_centavos<>0 or x.mora_pendiente_centavos<>0));
  if n>0 and balance=0 and s>=ds and ds>=0 and mo>=0 and
    (select coalesce(sum(m.centavos),0) from goxion_documentos.movimientos(p_cliente) m where m.periodo=p_periodo)=s-ds+mo then
    select coalesce(jsonb_agg(jsonb_build_object('concepto','Cargo registrado · '||coalesce(cs.nombre,'Servicio'),'centavos',b.base_centavos,'tipo','subtotal') order by b.fecha_vencimiento,b.id),'[]'::jsonb)
      into items from public.goxion_b2_cargos b left join public.cliente_servicios cs on cs.id=b.cliente_servicio_id
      where b.cliente_id=p_cliente and b.periodo=p_periodo;
    return jsonb_build_object('alcance','cierre_b2_conciliado','fuente','obligaciones_b2','subtotal',s,'descuentos',ds,'promociones',null,'mora',mo,'reactivacion',null,'saldo',0,'desglose',items);
  end if;
  return null;
end $$;

create or replace function goxion_documentos.capturar_cierre_global()
returns trigger language plpgsql security definer set search_path='' as $$
declare p date; c jsonb;
begin
 if new.estado is distinct from 'pagado' or new.fecha is null or new.monto is null or new.monto<0 or new.monto<>round(new.monto,2) then return new; end if;
 if tg_op='UPDATE' then
   if old.estado='pagado' then return new; end if;
 end if;
 p:=public.goxion_periodo_pago_canonico(new.periodo);
 if p is null or not exists(select 1 from public.clientes where id=new.cliente_id and periodo_pendiente=p)
  or exists(select 1 from public.goxion_b2_ciclos ci where ci.cliente_id=new.cliente_id and ci.periodo=p) then return new; end if;
 c:=goxion_documentos.corte(new.cliente_id,p);
 if c->>'alcance' is distinct from 'corte_verificado' or c->>'fuente' is distinct from 'global_legacy'
    or (c->>'saldo')::numeric is distinct from new.monto*100 then return new; end if;
 -- The payment row and this capture commit or roll back together.
 insert into goxion_documentos.cierres_globales(cliente_id,periodo,pago_id,fecha_pago,monto_centavos,corte)
 values(new.cliente_id,p,new.id,new.fecha,(new.monto*100)::bigint,
   c||jsonb_build_object('alcance','cierre_global_conciliado','saldo_previo',c->'saldo','saldo',0,'fecha_pago',new.fecha))
 on conflict(cliente_id,periodo) do nothing;
 return new;
exception when others then
 raise warning 'GOXION: no se pudo capturar el cierre documental; se conserva el motor de pagos';
 return new;
end $$;
revoke all on function goxion_documentos.capturar_cierre_global() from public,anon,authenticated,service_role;
create trigger zz_goxion_documentos_capturar_cierre
before insert or update of estado,periodo,monto on public.pagos
for each row execute function goxion_documentos.capturar_cierre_global();
-- Add closed zero-balance periods to the selector even if no positive receipt exists.
create or replace function public.goxion_documentos_catalogo_v1(p_cliente uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare v_periodo date; v_rows jsonb; v_months jsonb;
begin
 select periodo_pendiente into v_periodo from public.clientes where id=p_cliente;
 if not found then raise exception 'CUENTA_NO_DISPONIBLE'; end if;
 select coalesce(jsonb_agg(to_jsonb(m) order by m.fecha desc,m.ref),'[]'::jsonb) into v_rows from goxion_documentos.movimientos(p_cliente) m;
 select coalesce(jsonb_agg(jsonb_build_object('periodo',periodo,'actual',periodo=v_periodo) order by periodo desc),'[]'::jsonb) into v_months
 from (select distinct m.periodo from goxion_documentos.movimientos(p_cliente) m union
       select v_periodo where goxion_documentos.corte(p_cliente,v_periodo) is not null union
       select e.periodo from goxion_documentos.emitidos e where e.cliente_id=p_cliente and e.tipo='statement' and e.pdf is not null union
       select e.periodo from goxion_documentos.cierres_globales e where e.cliente_id=p_cliente and goxion_documentos.corte(p_cliente,e.periodo)->>'alcance'='cierre_global_conciliado') q;
 return jsonb_build_object('recibos',v_rows,'periodos',v_months);
end $$;
revoke all on function public.goxion_documentos_catalogo_v1(uuid) from public,anon,authenticated,service_role;
grant execute on function public.goxion_documentos_catalogo_v1(uuid) to service_role;
