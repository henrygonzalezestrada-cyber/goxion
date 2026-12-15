-- F0: registrar la confirmación del comprobante mensual antes de poner
-- la cuenta en revisión. No acredita pagos, no altera saldos ni B2.
-- Un archivo por cliente se deduplica por SHA-256; una entrega incierta
-- requiere conciliación, nunca un reenvío automático a Discord.
create table public.goxion_comprobantes_mensuales_envios_v1 (
 id uuid primary key default gen_random_uuid(),
 cliente_id uuid not null references public.clientes(id) on delete cascade,
 periodo date not null,
 monto_esperado_centavos bigint not null check(monto_esperado_centavos>0),
 archivo_sha256 text not null check(archivo_sha256 ~ '^[0-9a-f]{64}$'),
 estado text not null check(estado in ('enviando','confirmado','rechazado','incierto')),
 referencia_externa text,
 codigo text,
 creado_en timestamptz not null default now(),
 actualizado_en timestamptz not null default now(),
 unique(cliente_id,archivo_sha256)
);
alter table public.goxion_comprobantes_mensuales_envios_v1 enable row level security;
revoke all on table public.goxion_comprobantes_mensuales_envios_v1 from public,anon,authenticated;
grant select,insert,update on table public.goxion_comprobantes_mensuales_envios_v1 to service_role;

create function public.goxion_comprobante_mensual_iniciar_v1(p_cliente uuid,p_hash text)
returns jsonb language plpgsql security invoker set search_path='' as $f$
declare c public.clientes%rowtype; r public.goxion_comprobantes_mensuales_envios_v1%rowtype; q jsonb; saldo bigint;
begin
 if p_cliente is null or p_hash is null or p_hash !~ '^[0-9a-f]{64}$' then raise exception 'COMPROBANTE_DATOS_INVALIDOS';end if;
 select * into c from public.clientes where id=p_cliente for update;
 if not found then raise exception 'COMPROBANTE_CLIENTE_INVALIDO';end if;
 select * into r from public.goxion_comprobantes_mensuales_envios_v1 where cliente_id=p_cliente and archivo_sha256=p_hash for update;
 if found then
   if r.estado='confirmado' then return jsonb_build_object('ok',true,'repetido',true,'estado',r.estado,'id',r.id);end if;
   if r.estado in ('enviando','incierto') then return jsonb_build_object('ok',false,'codigo','COMPROBANTE_ENTREGA_POR_CONCILIAR','id',r.id);end if;
   if r.periodo is distinct from c.periodo_pendiente then raise exception 'COMPROBANTE_PERIODO_CAMBIO';end if;
 end if;
 if c.periodo_pendiente is null or c.estado='suspendido' then raise exception 'COMPROBANTE_CLIENTE_INVALIDO';end if;
 if exists(select 1 from public.goxion_comprobantes_mensuales_envios_v1 e where e.cliente_id=p_cliente and e.periodo=c.periodo_pendiente and e.estado in ('enviando','incierto')) then
   return jsonb_build_object('ok',false,'codigo','COMPROBANTE_ENTREGA_POR_CONCILIAR');
 end if;
 if c.pago_en_revision and exists(select 1 from public.goxion_comprobantes_mensuales_envios_v1 e where e.cliente_id=p_cliente and e.periodo=c.periodo_pendiente and e.estado='confirmado') then
   return jsonb_build_object('ok',false,'codigo','COMPROBANTE_EN_REVISION');
 end if;
 q:=public.goxion_hibrido_contrato_unico_v1(p_cliente,(now() at time zone 'America/Mexico_City')::date);
 if q->>'ok' is distinct from 'true' or q->>'fuente_saldo' is distinct from 'global_legacy'
 or q->>'publicable' is distinct from 'true' or (q->>'periodo')::date is distinct from c.periodo_pendiente
 or coalesce((q->>'total_prepago_pendiente_centavos')::bigint,0)>0 then raise exception 'COMPROBANTE_SALDO_REQUIERE_CONCILIACION';end if;
 saldo:=(q->>'total_pendiente_centavos')::bigint;
 if saldo is null or saldo<=0 then raise exception 'COMPROBANTE_SALDO_NO_DISPONIBLE';end if;
 if r.id is null then
   insert into public.goxion_comprobantes_mensuales_envios_v1(cliente_id,periodo,monto_esperado_centavos,archivo_sha256,estado)
   values(p_cliente,c.periodo_pendiente,saldo,p_hash,'enviando') returning * into r;
 else
   update public.goxion_comprobantes_mensuales_envios_v1 set estado='enviando',monto_esperado_centavos=saldo,codigo=null,actualizado_en=now() where id=r.id returning * into r;
 end if;
 return jsonb_build_object('ok',true,'repetido',false,'id',r.id,'periodo',r.periodo,'monto_centavos',r.monto_esperado_centavos);
end $f$;

create function public.goxion_comprobante_mensual_resolver_v1(p_cliente uuid,p_id uuid,p_estado text,p_ref text,p_codigo text)
returns jsonb language plpgsql security invoker set search_path='' as $f$
declare c public.clientes%rowtype; r public.goxion_comprobantes_mensuales_envios_v1%rowtype; vigente boolean;
begin
 if p_estado is null or p_estado not in ('confirmado','rechazado','incierto') then raise exception 'COMPROBANTE_ESTADO_INVALIDO';end if;
 select * into c from public.clientes where id=p_cliente for update;
 if not found then raise exception 'COMPROBANTE_CLIENTE_INVALIDO';end if;
 select * into r from public.goxion_comprobantes_mensuales_envios_v1 where id=p_id and cliente_id=p_cliente for update;
 if not found then raise exception 'COMPROBANTE_ENVIO_INVALIDO';end if;
 if r.estado='confirmado' then return jsonb_build_object('ok',true,'repetido',true,'id',r.id);end if;
 if r.estado not in ('enviando','incierto') then raise exception 'COMPROBANTE_ENVIO_INVALIDO';end if;
 if p_estado='confirmado' and coalesce(p_ref,'') !~ '^[0-9]{10,25}$' then raise exception 'COMPROBANTE_CONFIRMACION_INVALIDA';end if;
 update public.goxion_comprobantes_mensuales_envios_v1 set estado=p_estado,referencia_externa=case when p_estado='confirmado' then p_ref else null end,codigo=left(p_codigo,100),actualizado_en=now() where id=r.id;
 if p_estado='confirmado' then
   vigente:=c.periodo_pendiente=r.periodo and c.estado<>'suspendido';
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
   values(c.id,c.nombre,'pago_revision','Comprobante recibido',
   'Comprobante del periodo '||r.periodo::text||', importe esperado $'||(r.monto_esperado_centavos::numeric/100)::text||' MXN.'||
   case when vigente then ' Requiere revisión.' else ' El periodo cambió durante el envío; requiere conciliación.' end,
   r.id::text,false);
 end if;
 return jsonb_build_object('ok',p_estado='confirmado','id',r.id,'estado',p_estado);
end $f$;
revoke all on function public.goxion_comprobante_mensual_iniciar_v1(uuid,text),public.goxion_comprobante_mensual_resolver_v1(uuid,uuid,text,text,text) from public,anon,authenticated;
grant execute on function public.goxion_comprobante_mensual_iniciar_v1(uuid,text),public.goxion_comprobante_mensual_resolver_v1(uuid,uuid,text,text,text) to service_role;
