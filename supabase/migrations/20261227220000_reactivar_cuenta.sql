do $guard$ begin
 if not exists (select 1 from pg_proc where pronamespace='public'::regnamespace and proname='goxion_admin_estado_operativo_v1' and md5(prosrc)='dbae078aec60b9d2941827e630555250') then raise exception 'Revisar versión de goxion_admin_estado_operativo_v1'; end if;
end $guard$;
-- Espejo de Admin. Aplicar antes del gateway y de la interfaz.
alter table public.goxion_admin_estados_operativos_v1
 drop constraint goxion_admin_estados_operativos_v1_estado_nuevo_check,
 add constraint goxion_admin_estados_operativos_v1_estado_nuevo_check check (estado_nuevo in ('pagado','pendiente','suspendido')),
 add column reactivacion boolean not null default false;
CREATE OR REPLACE FUNCTION public.goxion_admin_estado_operativo_v1(p_cliente_id uuid, p_estado text, p_periodo date, p_motivo text, p_operation_id uuid, p_confirmado boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare destino text:=p_estado; c record; previo record; q jsonb; motivo text:=btrim(coalesce(p_motivo,''));
begin
 if p_confirmado is distinct from true or p_cliente_id is null or p_operation_id is null or p_periodo is null or
 p_estado is null or p_estado not in ('pendiente','suspendido','reactivar') or motivo is null or length(motivo) not between 3 and 240 then raise exception 'FIN_ESTADO_DATOS_INVALIDOS';end if;
 select estado,periodo_pendiente,pago_en_revision,ciclo_cobro_manual into c from public.clientes where id=p_cliente_id for update;
 if not found then raise exception 'FIN_CLIENTE_NO_HABILITADO';end if;
 select * into previo from public.goxion_admin_estados_operativos_v1 where operation_id=p_operation_id;
 if found then
  if previo.cliente_id is distinct from p_cliente_id or (case when previo.reactivacion then 'reactivar' else previo.estado_nuevo end) is distinct from p_estado or previo.periodo is distinct from p_periodo or previo.motivo is distinct from motivo then raise exception 'FIN_CLAVE_REUTILIZADA';end if;
  return jsonb_build_object('ok',true,'repetida',true,'estado',previo.estado_nuevo);
 end if;
 if c.periodo_pendiente is distinct from p_periodo then raise exception 'FIN_SALDO_O_PERIODO_DESACTUALIZADO';end if;
 if c.pago_en_revision or exists(select 1 from public.goxion_b2_comprobantes where cliente_id=p_cliente_id and estado='reportado') then raise exception 'FIN_COMPROBANTE_EN_REVISION';end if;
 if p_estado='suspendido' and c.estado='suspendido' then raise exception 'FIN_SUSPENSION_NO_VERIFICADA'; end if;
 if p_estado='reactivar' then
   if (public.goxion_legal_estado_acceso(p_cliente_id)->>'bloquea_operaciones')::boolean is distinct from false then raise exception 'FIN_TERMINOS_RECHAZADOS';end if;
   select * into previo from public.goxion_admin_estados_operativos_v1
    where cliente_id=p_cliente_id order by creado_en desc limit 1;
   if not found or c.estado is distinct from 'suspendido' or previo.estado_nuevo<>'suspendido'
      or previo.periodo is distinct from p_periodo or coalesce(previo.estado_anterior,'') not in ('pagado','pendiente')
   then raise exception 'FIN_SUSPENSION_NO_VERIFICADA';end if;
   destino:=previo.estado_anterior;
   update public.clientes set estado=destino where id=p_cliente_id;
 elsif p_estado='pendiente' then
   if (public.goxion_legal_estado_acceso(p_cliente_id)->>'bloquea_operaciones')::boolean is true then raise exception 'FIN_TERMINOS_RECHAZADOS';end if;
   -- La Edge valida la capacidad usando el propietario administrativo vigente.
   -- Esta comprobación sólo cambia estado, nunca obligaciones ni recibos.
   update public.clientes set estado='pendiente' where id=p_cliente_id;
   q:=goxion_motor.cotizar_obligaciones_v1(p_cliente_id,(now() at time zone 'America/Mexico_City')::date);
   if q->>'ok' is distinct from 'true' or (q->>'total_pendiente_centavos')::bigint<=0 then raise exception 'FIN_SIN_SALDO_COBRABLE';end if;
 else
   update public.clientes set estado='suspendido' where id=p_cliente_id;
 end if;
 insert into public.goxion_admin_estados_operativos_v1 values(p_operation_id,p_cliente_id,c.estado,destino,p_periodo,motivo,clock_timestamp(),p_estado='reactivar');
 return jsonb_build_object('ok',true,'estado',destino,'ciclo_cobro_manual',c.ciclo_cobro_manual,'repetida',false);
end $function$
;
