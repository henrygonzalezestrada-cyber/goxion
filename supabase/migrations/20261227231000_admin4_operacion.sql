-- Espejo. La referencia de un pedido no autoriza una operación.
alter table public.goxion_pedidos_v1
 add column preparacion jsonb,
 add column contratos uuid[],
 add column entregado_en timestamptz,
 add column vinculado_en timestamptz,
 add column version integer not null default 1;

create function public.goxion_pedido_admin_v2(ref text, accion text, datos jsonb)
returns jsonb language plpgsql set search_path='' as $$
declare
 p public.goxion_pedidos_v1%rowtype; c public.clientes%rowtype;
 x jsonb; lineas jsonb:='[]'; oferta record; art record; demanda jsonb:='{}';
 n int; cupo int; disp boolean:=true; ids uuid[]; snapshot jsonb;
begin
 select * into strict p from public.goxion_pedidos_v1 where referencia=ref for update;
 if accion='consultar' then return to_jsonb(p);end if;
 if p.entregado_en is not null or p.revision_en is null or p.version is distinct from (datos->>'version')::int then
   raise exception 'ACTUALIZAR_PEDIDO'; end if;
 if accion='vincular' then
   if p.cliente_id is not null or datos->>'verificado' is distinct from 'true' then raise exception 'VERIFICAR_IDENTIDAD';end if;
   select * into strict c from public.clientes where id=(datos->>'cliente')::uuid;
   update public.goxion_pedidos_v1 set cliente_id=c.id,vinculado_en=now(),version=version+1 where referencia=ref returning * into p;
   return to_jsonb(p);
 end if;
 select * into strict c from public.clientes where id=p.cliente_id for update;
 if c.estado='suspendido' or (public.goxion_legal_estado_acceso(c.id)->>'bloquea_operaciones')::boolean is distinct from false then raise exception 'CLIENTE_BLOQUEADO';end if;
 if accion in ('cotizar','preparar') then
  if jsonb_typeof(datos->'lineas') is distinct from 'array' or jsonb_array_length(datos->'lineas') not between 1 and 30 then raise exception 'LINEAS_INVALIDAS';end if;
  for x in select value from jsonb_array_elements(datos->'lineas') loop
    n:=(x->>'cantidad')::int;
    if n is null or n not between 1 and 30 then raise exception 'CANTIDAD_INVALIDA';end if;
    if x->>'tipo'='promo' then
     select id,nombre,revision,precio_promocional,duracion_periodos,mecanica,duracion_tipo into strict oferta from public.promociones_catalogo
      where id=(x->>'id')::uuid and activa and publicada and adquisicion_habilitada and now()>=inicio and now()<fin for share;
     if oferta.mecanica not in ('precio_fijo','combo') or oferta.duracion_tipo<>'periodos' then raise exception 'OFERTA_ESPECIAL'; end if;
     lineas:=lineas||jsonb_build_array(jsonb_build_object('tipo','promo','id',oferta.id,'nombre',oferta.nombre,'revision',oferta.revision,'meses',oferta.duracion_periodos,'importe',oferta.precio_promocional,'cantidad',n));
     for art in select servicio_id id from public.promocion_items where promocion_id=oferta.id loop
      demanda:=demanda||jsonb_build_object(art.id::text,coalesce((demanda->>art.id::text)::int,0)+n);
     end loop;
     if not found then raise exception 'OFERTA_ESPECIAL';end if;
    elsif x->>'tipo'='servicio' then
     select id,nombre,precio into strict oferta from public.servicios where id=(x->>'id')::uuid and activo for share;
     lineas:=lineas||jsonb_build_array(jsonb_build_object('tipo','servicio','id',oferta.id,'nombre',oferta.nombre,'importe',oferta.precio,'cantidad',n));
     demanda:=demanda||jsonb_build_object(oferta.id::text,coalesce((demanda->>oferta.id::text)::int,0)+n);
    else raise exception 'LINEAS_INVALIDAS';end if;
  end loop;
  snapshot:=jsonb_build_object('lineas',lineas,'unidades',demanda,'detalle','[]'::jsonb);
  for art in select key,value from jsonb_each_text(demanda) order by key loop
    select * into strict oferta from public.servicios where id=art.key::uuid and activo for share;
    select greatest(0,coalesce(oferta.stock_manual,oferta.cuentas*oferta.limite-count(*)::int,0)) into cupo
     from public.cliente_servicios cs join public.clientes cl on cs.cliente_id=cl.id where cs.servicio_id=oferta.id and cs.activo and cl.estado<>'suspendido';
    disp:=disp and cupo>=art.value::int;
    snapshot:=jsonb_set(snapshot,'{detalle}',(snapshot->'detalle')||jsonb_build_array(jsonb_build_object('nombre',oferta.nombre,'cupo',cupo,'solicitados',art.value::int,
    'existentes',(select count(*) from public.cliente_servicios where cliente_id=c.id and servicio_id=oferta.id and activo))));
  end loop;
  snapshot:=snapshot||jsonb_build_object('disponible',disp);
  if accion='cotizar' then return snapshot;end if;
  if not disp or snapshot is distinct from datos->'cotizacion' then raise exception 'RECOTIZAR';end if;
  update public.goxion_pedidos_v1 set preparacion=snapshot,version=version+1 where referencia=ref returning * into p;
 elsif accion='entregar' then
  if p.preparacion is null or datos->>'confirmado' is distinct from 'true' then raise exception 'CONFIRMAR_ENTREGA';end if;
  select array_agg(distinct value::uuid order by value::uuid) into ids from jsonb_array_elements_text(datos->'contratos');
  if ids is null then raise exception 'REVISAR_ACCESOS';end if;
  perform 1 from public.cliente_servicios where cliente_id=c.id and activo and id=any(ids) for update;
  select jsonb_object_agg(v.k,v.n) into demanda from (select servicio_id::text k,count(*) n from public.cliente_servicios where cliente_id=c.id and activo and id=any(ids) group by servicio_id) v;
  if demanda is distinct from p.preparacion->'unidades' or cardinality(ids)<>(select count(*) from public.cliente_servicios where cliente_id=c.id and activo and id=any(ids))
    or exists(select from public.goxion_pedidos_v1 where contratos && ids) then raise exception 'REVISAR_ACCESOS';end if;
  for art in select value->>'id' id,(value->>'revision')::int revision,sum((value->>'cantidad')::int) cant
  from jsonb_array_elements(p.preparacion->'lineas') where value->>'tipo'='promo' group by 1,2 loop
    if (select count(distinct a.id) from public.promocion_adquisiciones a join public.promocion_adquisicion_items i on i.adquisicion_id=a.id
    where a.cliente_id=c.id and a.promocion_id=art.id::uuid and a.promocion_revision_snapshot=art.revision and a.estado='activa' and i.activo and i.cliente_servicio_id=any(ids))<art.cant then raise exception 'VERIFICAR_PROMOCION';end if;
  end loop;
  update public.goxion_pedidos_v1 set entregado_en=now(),contratos=ids,version=version+1 where referencia=ref returning * into p;
 else raise exception 'ACCION_INVALIDA'; end if;
 return to_jsonb(p);
end $$;
revoke all on function public.goxion_pedido_admin_v2(text,text,jsonb) from public,anon,authenticated;
grant execute on function public.goxion_pedido_admin_v2(text,text,jsonb) to service_role;

insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
 values('goxion-mensual-privado','goxion-mensual-privado',false,10485760,array['image/png','image/jpeg','image/webp','application/pdf']);
do $$ begin
 if not exists(select from pg_proc where pronamespace='public'::regnamespace and proname='goxion_comprobante_mensual_resolver_v1' and md5(prosrc)='aee0e2b240a4ad4671f7daf20fa4da73') then raise exception 'REVISAR_RESOLVER';end if;
end $$;
CREATE OR REPLACE FUNCTION public.goxion_comprobante_mensual_resolver_v1(p_cliente uuid, p_id uuid, p_estado text, p_ref text, p_codigo text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare c public.clientes%rowtype; r public.goxion_comprobantes_mensuales_envios_v1%rowtype; vigente boolean;
begin
 if p_estado is null or p_estado not in ('confirmado','rechazado','incierto') then raise exception 'COMPROBANTE_ESTADO_INVALIDO';end if;
 select * into c from public.clientes where id=p_cliente for update;
 if not found then raise exception 'COMPROBANTE_CLIENTE_INVALIDO';end if;
 select * into r from public.goxion_comprobantes_mensuales_envios_v1 where id=p_id and cliente_id=p_cliente for update;
 if not found then raise exception 'COMPROBANTE_ENVIO_INVALIDO';end if;
 if r.estado='confirmado' then return jsonb_build_object('ok',true,'repetido',true,'id',r.id);end if;
 if r.estado not in ('enviando','incierto') then raise exception 'COMPROBANTE_ENVIO_INVALIDO';end if;
 if p_estado='confirmado' and coalesce(p_ref,'') !~ '^[0-9]{10,25}$' and not (p_ref is not null and p_ref='privado:'||r.id::text and exists(
 select 1 from storage.objects o where o.bucket_id='goxion-mensual-privado' and o.name=r.cliente_id::text||'/'||r.id::text||'/'||r.archivo_sha256))
 then raise exception 'COMPROBANTE_CONFIRMACION_INVALIDA';end if;
 update public.goxion_comprobantes_mensuales_envios_v1 set estado=p_estado,referencia_externa=case when p_estado='confirmado' then p_ref else null end,codigo=left(p_codigo,100),actualizado_en=now() where id=r.id;
 if p_estado='confirmado' then
   vigente:=(c.periodo_pendiente=r.periodo or
       (coalesce((r.alcance_snapshot->>'ordinario_centavos')::bigint,0)=0 and coalesce((r.alcance_snapshot->>'prepago_centavos')::bigint,0)>0))
       and c.estado<>'suspendido';
   if vigente then
     update public.clientes set pago_en_revision=true,pago_revision_estado='revision',pago_revision_mensaje=null,pago_revision_monto_faltante=0,pago_revision_updated_at=now() where id=c.id;
     -- Misma indexación y normalización que registrarTipo PAGO de mi-espacio.
     insert into public.cliente_misiones_progreso(cliente_id,misiones_version,mision_index,tipo,mision_key,origen)
     select c.id,greatest(1,coalesce(g.misiones_version,1)),l.idx::integer-1,'PAGO',regexp_replace(l.linea,'\s+',' ','g'),'pago_reportado'
     from public.gamificacion g cross join lateral (
       select trim(linea) linea,row_number() over(order by ord) idx
       from regexp_split_to_table(coalesce(g.tareas,''),E'\n') with ordinality t(linea,ord) where trim(linea)<>''
     ) l where g.cliente_id=c.id and g.misiones_activas and upper(trim(substring(l.linea from '\[([^\]]+)\]\s*$')))='PAGO'
     on conflict(cliente_id,misiones_version,mision_index) do nothing;
   end if;
   insert into public.notificaciones_admin(cliente_id,cliente_nombre,tipo,titulo,mensaje,referencia,leida)
   values(c.id,c.nombre,'pago_revision',case when coalesce((r.alcance_snapshot->>'prepago_centavos')::bigint,0)>0 then 'Comprobante de paquete recibido' else 'Comprobante recibido' end,
   'Comprobante del periodo '||r.periodo::text||', importe esperado $'||(r.monto_esperado_centavos::numeric/100)::text||' MXN.'||
   case when vigente then ' Requiere revisión.' else ' El periodo cambió durante el envío; requiere conciliación.' end,
   r.id::text,false);
 end if;
 return jsonb_build_object('ok',p_estado='confirmado','id',r.id,'estado',p_estado);
end $function$
;
