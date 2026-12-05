-- GOXION: read-only projection of the existing financial owners. No payment writes.
create schema if not exists goxion_documentos;
revoke all on schema goxion_documentos from public, anon, authenticated, service_role;
create table if not exists goxion_documentos.claves (
  version integer primary key, secreto bytea not null check(octet_length(secreto)=32)
);
insert into goxion_documentos.claves(version,secreto) values (1,extensions.gen_random_bytes(32))
on conflict(version) do nothing;
create table if not exists goxion_documentos.emitidos (
  id uuid primary key default gen_random_uuid(),
  cliente_id uuid not null,
  tipo text not null check(tipo in ('receipt','statement')),
  periodo date not null,
  referencia text not null,
  huella_fuente text not null,
  payload jsonb not null,
  emitido_en timestamptz not null default transaction_timestamp(),
  clave_version integer not null references goxion_documentos.claves(version),
  sello text not null,
  pdf bytea, sha256 text, firma_archivo text,
  unique(cliente_id,tipo,referencia,huella_fuente),
  check ((pdf is null and sha256 is null and firma_archivo is null) or
         (pdf is not null and sha256 is not null and firma_archivo is not null))
);
create unique index if not exists documentos_pdf_sha_idx on goxion_documentos.emitidos(sha256) where sha256 is not null;
alter table goxion_documentos.claves enable row level security;
alter table goxion_documentos.emitidos enable row level security;
revoke all on all tables in schema goxion_documentos from public, anon, authenticated, service_role;

-- Global approved payment is the final balance, not the sum of historical partials.
-- For a B2 cycle its legacy monthly receipt is a mirror, never a second payment.
-- B2 approved proof groups all applications into one receipt; standalone abonos remain individual.
create or replace function goxion_documentos.movimientos(p_cliente uuid)
returns table(ref text,periodo date,fecha date,centavos bigint,concepto text,principal bigint,mora bigint)
language sql stable set search_path='' as $$
  select 'pago:'||p.id,public.goxion_periodo_pago_canonico(p.periodo),p.fecha,(p.monto*100)::bigint,
    'Pago registrado',null::bigint,null::bigint
  from public.pagos p
  where p.cliente_id=p_cliente and p.estado='pagado' and p.monto>0 and p.monto=round(p.monto,2)
    and p.fecha is not null and public.goxion_periodo_pago_canonico(p.periodo) is not null
    and not exists(select 1 from public.goxion_b2_ciclos c where c.cliente_id=p_cliente and c.periodo=public.goxion_periodo_pago_canonico(p.periodo))
    and not exists(select 1 from public.pagos z where z.cliente_id=p_cliente and z.id<>p.id and z.estado='pagado' and public.goxion_periodo_pago_canonico(z.periodo)=public.goxion_periodo_pago_canonico(p.periodo))
  union all
  select 'parcial:'||p.id,p.periodo,p.fecha_pago,(p.monto_pagado*100)::bigint,
    'Abono registrado',null::bigint,null::bigint
  from public.pagos_parciales p
  where p.cliente_id=p_cliente and p.operation_id is not null and p.estado in ('pendiente','liquidado')
    and p.monto_pagado>0 and p.monto_pagado=round(p.monto_pagado,2) and p.fecha_pago is not null
    and p.saldo_anterior-p.saldo_restante=p.monto_pagado
    and not exists(select 1 from public.goxion_b2_ciclos c where c.cliente_id=p_cliente and c.periodo=p.periodo)
  union all
  select 'b2-reporte:'||r.id,r.periodo,(r.aprobado_en at time zone 'America/Mexico_City')::date,
    sum(a.monto_centavos)::bigint,'Pago acreditado',sum(a.aplicado_principal_centavos)::bigint,sum(a.aplicado_mora_centavos)::bigint
  from public.goxion_b2_comprobantes r
  join public.goxion_b2_comprobante_aplicaciones x on x.reporte_id=r.id
  join public.goxion_b2_abonos_aprobados a on a.operation_id=x.operation_id and a.cargo_id=x.cargo_id and a.cliente_id=r.cliente_id and a.monto_centavos=x.monto_centavos
  join public.goxion_b2_cargos c on c.id=a.cargo_id and c.cliente_id=r.cliente_id and c.periodo=r.periodo
  where r.cliente_id=p_cliente and r.estado='aprobado' and r.aprobado_en is not null and jsonb_typeof(r.resultado->'monto_aprobado_centavos')='number'
    and a.monto_centavos>0 and a.aplicado_principal_centavos+a.aplicado_mora_centavos=a.monto_centavos
  group by r.id,r.periodo,r.aprobado_en,r.resultado
  having sum(a.monto_centavos) = (r.resultado->>'monto_aprobado_centavos')::bigint
    and count(*)=(select count(*) from public.goxion_b2_comprobante_aplicaciones z where z.reporte_id=r.id)
  union all
  select 'b2-abono:'||a.operation_id,c.periodo,a.fecha_aprobacion,a.monto_centavos::bigint,
    'Abono acreditado',a.aplicado_principal_centavos::bigint,a.aplicado_mora_centavos::bigint
  from public.goxion_b2_abonos_aprobados a join public.goxion_b2_cargos c on c.id=a.cargo_id and c.cliente_id=a.cliente_id
  where a.cliente_id=p_cliente and a.fecha_aprobacion is not null and a.monto_centavos>0
    and a.aplicado_principal_centavos+a.aplicado_mora_centavos=a.monto_centavos
    and not exists(select 1 from public.goxion_b2_comprobante_aplicaciones x where x.operation_id=a.operation_id)
$$;
-- Projection of the verified current contract; no historical recomputation using today's service prices.
create or replace function goxion_documentos.corte(p_cliente uuid,p_periodo date)
returns jsonb language plpgsql stable set search_path='' as $$
declare f jsonb; d jsonb; c jsonb; b jsonb; n bigint; s bigint; ds bigint; mo bigint; rc bigint; balance bigint; items jsonb;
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
-- Only explicitly applied amounts; do not label partial historical amounts as total savings.
create or replace function goxion_documentos.aplicaciones(p_cliente uuid,p_periodo date)
returns jsonb language sql stable set search_path='' as $$
 select jsonb_build_object(
   'promociones_registradas',(select sum(round(a.ahorro_aplicado*100)::bigint) from public.promocion_aplicaciones a where a.cliente_id=p_cliente and a.periodo=p_periodo and a.estado='consumido'),
   'promociones_adquisicion_registradas',(select sum(round(a.ahorro_aplicado*100)::bigint) from public.promocion_adquisicion_aplicaciones a where a.cliente_id=p_cliente and a.periodo=p_periodo and a.estado='consumido'),
   'beneficios_registrados',(select sum(round(a.monto_aplicado*100)::bigint) from public.beneficio_aplicaciones a where a.cliente_id=p_cliente and a.periodo=p_periodo and a.estado='consumido'))
$$;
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
       select e.periodo from goxion_documentos.emitidos e where e.cliente_id=p_cliente and e.tipo='statement' and e.pdf is not null) q;
 return jsonb_build_object('recibos',v_rows,'periodos',v_months);
end $$;
create or replace function public.goxion_documentos_preparar_v1(p_cliente uuid,p_tipo text,p_ref text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare v_cliente record; v_mov record; v_periodo date; v_payload jsonb; v_corte jsonb; v_movs jsonb; v_fingerprint text; v_doc goxion_documentos.emitidos%rowtype; v_id uuid; v_time timestamptz; v_key bytea; v_seal text; v_old jsonb;
begin
 select id,nombre,folio into v_cliente from public.clientes where id=p_cliente;
 if not found or p_ref is null or length(p_ref)>100 then raise exception 'DOCUMENTO_NO_DISPONIBLE'; end if;
 if p_tipo='receipt' then
   select * into v_mov from goxion_documentos.movimientos(p_cliente) where ref=p_ref;
   if not found then raise exception 'DOCUMENTO_NO_DISPONIBLE'; end if;
   v_periodo:=v_mov.periodo;
   v_payload:=jsonb_build_object('movimiento',to_jsonb(v_mov));
 elsif p_tipo='statement' then
   if p_ref !~ '^\d{4}-(0[1-9]|1[0-2])-01$' then raise exception 'PERIODO_INVALIDO'; end if;
   v_periodo:=p_ref::date;
   select coalesce(jsonb_agg(to_jsonb(m) order by m.fecha,m.ref),'[]'::jsonb) into v_movs from goxion_documentos.movimientos(p_cliente) m where m.periodo=v_periodo;
   v_corte:=goxion_documentos.corte(p_cliente,v_periodo);
   if v_corte is null then
     select e.payload->'corte' into v_old from goxion_documentos.emitidos e
       where e.cliente_id=p_cliente and e.tipo='statement' and e.periodo=v_periodo and e.pdf is not null and e.payload->'corte'->>'alcance'='corte_verificado'
       order by e.emitido_en desc limit 1;
   end if;
   if v_corte is null and v_old is null and jsonb_array_length(v_movs)=0 then raise exception 'DOCUMENTO_NO_DISPONIBLE'; end if;
   v_payload:=jsonb_build_object('alcance',coalesce(v_corte->>'alcance','historial_parcial'),'movimientos',v_movs,'corte',v_corte,
     'corte_previo',v_old,'aplicaciones',goxion_documentos.aplicaciones(p_cliente,v_periodo));
 else raise exception 'TIPO_INVALIDO'; end if;
 v_payload:=v_payload||jsonb_build_object('version',1,'tipo',p_tipo,'periodo',v_periodo,'cuenta',v_cliente.nombre,'folio_cuenta',v_cliente.folio);
 v_fingerprint:=encode(extensions.digest(v_payload::text,'sha256'),'hex');
 perform pg_advisory_xact_lock(hashtextextended(p_cliente::text||':'||p_tipo||':'||p_ref,0));
 select * into v_doc from goxion_documentos.emitidos where cliente_id=p_cliente and tipo=p_tipo and referencia=p_ref and huella_fuente=v_fingerprint;
 if not found then
   v_id:=gen_random_uuid();v_time:=transaction_timestamp();
   select secreto into strict v_key from goxion_documentos.claves where version=1;
   v_seal:=encode(extensions.hmac(convert_to(jsonb_build_object('id',v_id,'emitido_epoch',extract(epoch from v_time),'payload',v_payload)::text,'UTF8'),v_key,'sha256'),'hex');
   insert into goxion_documentos.emitidos(id,cliente_id,tipo,periodo,referencia,huella_fuente,payload,emitido_en,clave_version,sello)
    values(v_id,p_cliente,p_tipo,v_periodo,p_ref,v_fingerprint,v_payload,v_time,1,v_seal) returning * into v_doc;
 end if;
 return jsonb_build_object('id',v_doc.id,'emitido_en',v_doc.emitido_en,'sello',v_doc.sello,'payload',v_doc.payload,'pdf_base64',encode(v_doc.pdf,'base64'));
end $$;
create or replace function public.goxion_documentos_finalizar_v1(p_cliente uuid,p_id uuid,p_pdf_base64 text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare v_doc goxion_documentos.emitidos%rowtype; v_pdf bytea; v_sha text; v_key bytea; v_sig text;
begin
 select * into v_doc from goxion_documentos.emitidos where id=p_id and cliente_id=p_cliente for update;
 if not found then raise exception 'DOCUMENTO_NO_DISPONIBLE'; end if;
 if v_doc.pdf is not null then return jsonb_build_object('id',v_doc.id,'pdf_base64',encode(v_doc.pdf,'base64'),'sha256',v_doc.sha256); end if;
 if p_pdf_base64 is null or length(p_pdf_base64)>1500000 then raise exception 'PDF_INVALIDO'; end if;
 v_pdf:=decode(p_pdf_base64,'base64');
 if octet_length(v_pdf)<100 or octet_length(v_pdf)>1000000 or substring(v_pdf from 1 for 5)<>convert_to('%PDF-','UTF8') then raise exception 'PDF_INVALIDO'; end if;
 v_sha:=encode(extensions.digest(v_pdf,'sha256'),'hex');
 select secreto into strict v_key from goxion_documentos.claves where version=v_doc.clave_version;
 v_sig:=encode(extensions.hmac(convert_to(v_doc.sello||':'||v_sha,'UTF8'),v_key,'sha256'),'hex');
 update goxion_documentos.emitidos set pdf=v_pdf,sha256=v_sha,firma_archivo=v_sig where id=p_id;
 return jsonb_build_object('id',p_id,'pdf_base64',encode(v_pdf,'base64'),'sha256',v_sha);
end $$;
create or replace function public.goxion_documentos_verificar_v1(p_sha256 text)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare v_doc goxion_documentos.emitidos%rowtype; v_key bytea; v_valid boolean;
begin
 if p_sha256 is null or p_sha256 !~ '^[0-9a-f]{64}$' then return jsonb_build_object('valido',false); end if;
 select * into v_doc from goxion_documentos.emitidos where sha256=p_sha256 and pdf is not null;
 if not found then return jsonb_build_object('valido',false); end if;
 select secreto into strict v_key from goxion_documentos.claves where version=v_doc.clave_version;
 v_valid:=v_doc.sello=encode(extensions.hmac(convert_to(jsonb_build_object('id',v_doc.id,'emitido_epoch',extract(epoch from v_doc.emitido_en),'payload',v_doc.payload)::text,'UTF8'),v_key,'sha256'),'hex')
   and v_doc.firma_archivo=encode(extensions.hmac(convert_to(v_doc.sello||':'||v_doc.sha256,'UTF8'),v_key,'sha256'),'hex')
   and v_doc.sha256=encode(extensions.digest(v_doc.pdf,'sha256'),'hex');
 if not v_valid then return jsonb_build_object('valido',false); end if;
 return jsonb_build_object('valido',true,'id',v_doc.id,'tipo',v_doc.tipo,'periodo',v_doc.periodo,'emitido_en',v_doc.emitido_en,'folio_cuenta',v_doc.payload->>'folio_cuenta','alcance',v_doc.payload->>'alcance');
end $$;
revoke all on all functions in schema goxion_documentos from public, anon, authenticated, service_role;
revoke all on function public.goxion_documentos_catalogo_v1(uuid),public.goxion_documentos_preparar_v1(uuid,text,text),public.goxion_documentos_finalizar_v1(uuid,uuid,text),public.goxion_documentos_verificar_v1(text) from public,anon,authenticated,service_role;
grant execute on function public.goxion_documentos_catalogo_v1(uuid),public.goxion_documentos_preparar_v1(uuid,text,text),public.goxion_documentos_finalizar_v1(uuid,uuid,text),public.goxion_documentos_verificar_v1(text) to service_role;
