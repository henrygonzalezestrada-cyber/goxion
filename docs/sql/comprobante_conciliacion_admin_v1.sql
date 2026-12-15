-- F0: conciliación de entrega, exclusivamente tras verificación externa
-- por el gateway autenticado de Admin. No acredita ni permite reenvío.
create function public.goxion_admin_confirmar_entrega_comprobante_v1(p_cliente uuid,p_reporte uuid,p_ref text)
returns jsonb language plpgsql security invoker set search_path='' as $f$
declare c public.clientes%rowtype; r public.goxion_comprobantes_mensuales_envios_v1%rowtype; res jsonb;
begin
 if p_cliente is null or p_reporte is null or coalesce(p_ref,'') !~ '^[0-9]{10,25}$' then raise exception 'COMPROBANTE_DATOS_INVALIDOS';end if;
 select * into c from public.clientes where id=p_cliente for update;
 if not found then raise exception 'COMPROBANTE_CLIENTE_INVALIDO';end if;
 select * into r from public.goxion_comprobantes_mensuales_envios_v1 where cliente_id=p_cliente and id=p_reporte for update;
 if not found then raise exception 'COMPROBANTE_ENVIO_INVALIDO';end if;
 if r.estado='confirmado' then
   if r.referencia_externa is distinct from p_ref then raise exception 'COMPROBANTE_CONFIRMACION_INVALIDA';end if;
   return jsonb_build_object('ok',true,'repetido',true,'id',r.id,'acreditado',false);
 end if;
 if r.estado not in ('incierto','enviando') or (r.estado='enviando' and r.actualizado_en>now()-interval '5 minutes') then raise exception 'COMPROBANTE_ENVIO_NO_CONCILIABLE';end if;
 if c.pago_en_revision and (c.periodo_pendiente=r.periodo and c.estado<>'suspendido') then raise exception 'COMPROBANTE_OTRA_REVISION_ACTIVA';end if;
 if exists(select 1 from public.goxion_b2_comprobantes where cliente_id=p_cliente and estado='reportado') then raise exception 'COMPROBANTE_OTRA_REVISION_ACTIVA';end if;
 if exists(select 1 from public.goxion_comprobantes_mensuales_envios_v1 where referencia_externa=p_ref and id<>r.id) then raise exception 'COMPROBANTE_CONFIRMACION_INVALIDA';end if;
 res:=public.goxion_comprobante_mensual_resolver_v1(p_cliente,p_reporte,'confirmado',p_ref,null);
 if res->>'ok' is distinct from 'true' then raise exception 'COMPROBANTE_NO_CONFIRMADO';end if;
 update public.notificaciones_admin set leida=true where cliente_id=p_cliente and referencia=r.id::text and titulo='Comprobante por conciliar';
 return res||jsonb_build_object('acreditado',false);
end $f$;
revoke all on function public.goxion_admin_confirmar_entrega_comprobante_v1(uuid,uuid,text) from public,anon,authenticated;
grant execute on function public.goxion_admin_confirmar_entrega_comprobante_v1(uuid,uuid,text) to service_role;
