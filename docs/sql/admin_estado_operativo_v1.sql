-- Estado operativo independiente del calendario. Pagado sólo vía motor.
create table public.goxion_admin_estados_operativos_v1 (
 operation_id uuid primary key,
 cliente_id uuid not null references public.clientes(id),
 estado_anterior text not null,
 estado_nuevo text not null check(estado_nuevo in ('pendiente','suspendido')),
 periodo date not null,
 motivo text not null check(length(btrim(motivo)) between 3 and 240),
 creado_en timestamptz not null default now()
);
alter table public.goxion_admin_estados_operativos_v1 enable row level security;
revoke all on public.goxion_admin_estados_operativos_v1 from public,anon,authenticated;
grant select,insert on public.goxion_admin_estados_operativos_v1 to service_role;
create function public.goxion_admin_estado_operativo_v1(p_cliente_id uuid,p_estado text,p_periodo date,p_motivo text,p_operation_id uuid,p_confirmado boolean)
returns jsonb language plpgsql set search_path='' as $fn$
declare c record; previo record; q jsonb; motivo text:=btrim(coalesce(p_motivo,''));
begin
 if p_confirmado is distinct from true or p_cliente_id is null or p_operation_id is null or p_periodo is null or
 p_estado not in ('pendiente','suspendido') or length(motivo) not between 3 and 240 then raise exception 'FIN_ESTADO_DATOS_INVALIDOS';end if;
 select estado,periodo_pendiente,pago_en_revision,ciclo_cobro_manual into c from public.clientes where id=p_cliente_id for update;
 if not found then raise exception 'FIN_CLIENTE_NO_HABILITADO';end if;
 select * into previo from public.goxion_admin_estados_operativos_v1 where operation_id=p_operation_id;
 if found then
  if previo.cliente_id is distinct from p_cliente_id or previo.estado_nuevo is distinct from p_estado or previo.periodo is distinct from p_periodo or previo.motivo is distinct from motivo then raise exception 'FIN_CLAVE_REUTILIZADA';end if;
  return jsonb_build_object('ok',true,'repetida',true,'estado',previo.estado_nuevo);
 end if;
 if c.periodo_pendiente is distinct from p_periodo then raise exception 'FIN_SALDO_O_PERIODO_DESACTUALIZADO';end if;
 if c.pago_en_revision or exists(select 1 from public.goxion_b2_comprobantes where cliente_id=p_cliente_id and estado='reportado') then raise exception 'FIN_COMPROBANTE_EN_REVISION';end if;
 if p_estado='pendiente' then
   if (public.goxion_legal_estado_acceso(p_cliente_id)->>'bloquea_operaciones')::boolean is true then raise exception 'FIN_TERMINOS_RECHAZADOS';end if;
   -- La Edge valida la capacidad usando el propietario administrativo vigente.
   -- Esta comprobación sólo cambia estado, nunca obligaciones ni recibos.
   update public.clientes set estado='pendiente' where id=p_cliente_id;
   q:=goxion_motor.cotizar_obligaciones_v1(p_cliente_id,(now() at time zone 'America/Mexico_City')::date);
   if q->>'ok' is distinct from 'true' or (q->>'total_pendiente_centavos')::bigint<=0 then raise exception 'FIN_SIN_SALDO_COBRABLE';end if;
 else
   update public.clientes set estado='suspendido' where id=p_cliente_id;
 end if;
 insert into public.goxion_admin_estados_operativos_v1 values(p_operation_id,p_cliente_id,c.estado,p_estado,p_periodo,motivo,now());
 return jsonb_build_object('ok',true,'estado',p_estado,'ciclo_cobro_manual',c.ciclo_cobro_manual,'repetida',false);
end $fn$;
revoke all on function public.goxion_admin_estado_operativo_v1(uuid,text,date,text,uuid,boolean) from public,anon,authenticated;
grant execute on function public.goxion_admin_estado_operativo_v1(uuid,text,date,text,uuid,boolean) to service_role;
