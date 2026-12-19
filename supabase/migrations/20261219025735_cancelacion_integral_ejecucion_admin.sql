-- Ejecutar únicamente por el gateway autenticado de Admin. Una transacción.
create or replace function public.goxion_admin_ejecutar_baja_cuenta_v1(
 p_cliente_id uuid, p_operacion_id uuid, p_vista jsonb, p_actor text
) returns jsonb language plpgsql security invoker set search_path='' as $fn$
declare
 v_vista jsonb;
 v_despues jsonb;
 v_resultado jsonb;
 v_ciclos jsonb:='[]'::jsonb;
 v_cargos jsonb:='[]'::jsonb;
 v_ciclo uuid;
 v_periodo date;
 v_servicios integer;
 v_hoy date:=(statement_timestamp() at time zone 'America/Mexico_City')::date;
begin
 if p_cliente_id is null or p_operacion_id is null
   or jsonb_typeof(p_vista) is distinct from 'object'
   or length(btrim(coalesce(p_actor,''))) not between 3 and 120 then
   raise exception 'BAJA_CUENTA_DATOS_INVALIDOS';
 end if;

 perform 1 from public.clientes where id=p_cliente_id for update;
 if not found then raise exception 'BAJA_CUENTA_CLIENTE_NO_EXISTE'; end if;
 select a.despues->'resultado' into v_resultado
 from public.goxion_b2_auditoria a
 where a.cliente_id=p_cliente_id and a.entidad_id=p_operacion_id
   and a.despues->>'tipo'='baja_integral_admin_v1';
 if found then return v_resultado || jsonb_build_object('repetida',true); end if;

 perform 1 from public.cliente_servicios where cliente_id=p_cliente_id and activo order by id for update;
 perform 1 from public.cliente_accesos where cliente_id=p_cliente_id and activo order by id for update;
 perform 1 from public.goxion_b2_regimen_cliente where cliente_id=p_cliente_id for update;
 perform 1 from public.goxion_b2_ciclos where cliente_id=p_cliente_id and estado='pendiente' order by id for update;
 perform 1 from public.goxion_b2_cargos g join public.goxion_b2_ciclos c on c.id=g.ciclo_id
 where c.cliente_id=p_cliente_id and c.estado='pendiente' order by g.id for update of g;

 v_vista:=public.goxion_admin_prever_baja_cuenta_v1(p_cliente_id);
 if v_vista is distinct from p_vista then raise exception 'BAJA_CUENTA_VISTA_CAMBIO'; end if;
 if v_vista->'bloqueos' is distinct from '[]'::jsonb then raise exception 'BAJA_CUENTA_REQUIERE_REVISION'; end if;

 -- Misma regla que la baja individual: preservar todo ciclo con movimientos.
 -- Adicionalmente, solo son retirables vencimientos estrictamente futuros.
 for v_ciclo,v_periodo in select id,periodo from public.goxion_b2_ciclos
   where cliente_id=p_cliente_id and estado='pendiente'
 loop
   if exists(select 1 from public.goxion_b2_cargos g where g.ciclo_id=v_ciclo
       and (g.liquidado or g.fecha_vencimiento<=v_hoy or g.mora_generada_centavos>0
         or g.mora_pendiente_centavos>0 or g.descuento_comercial_centavos>0))
    or exists(select 1 from public.goxion_b2_abonos_aprobados a
       join public.goxion_b2_cargos g on g.id=a.cargo_id where g.ciclo_id=v_ciclo)
    or exists(select 1 from public.goxion_b2_comprobantes b where b.ciclo_id=v_ciclo)
    or exists(select 1 from public.goxion_b2_comprobante_aplicaciones a
       join public.goxion_b2_cargos g on g.id=a.cargo_id where g.ciclo_id=v_ciclo)
    or exists(select 1 from public.goxion_b2_prorrogas p where p.ciclo_id=v_ciclo)
    or exists(select 1 from public.goxion_b2_f4_eventos e where e.ciclo_id=v_ciclo)
    or exists(select 1 from public.goxion_b2_atribuciones_comerciales a
       where a.cliente_id=p_cliente_id and a.periodo=v_periodo)
    or exists(select 1 from public.pagos p where p.cliente_id=p_cliente_id and p.estado='pagado'
       and public.goxion_periodo_pago_canonico(p.periodo)=v_periodo)
    or exists(select 1 from public.pagos_parciales p where p.cliente_id=p_cliente_id and p.activo)
   then raise exception 'BAJA_CUENTA_CICLO_CON_MOVIMIENTOS'; end if;
   select v_ciclos||jsonb_build_array(to_jsonb(c)) into v_ciclos from public.goxion_b2_ciclos c where c.id=v_ciclo;
   select v_cargos||coalesce(jsonb_agg(to_jsonb(g) order by g.id),'[]'::jsonb)
     into v_cargos from public.goxion_b2_cargos g where g.ciclo_id=v_ciclo;
   delete from public.goxion_b2_cargos where ciclo_id=v_ciclo;
   delete from public.goxion_b2_ciclos where id=v_ciclo;
 end loop;

 -- Conservar la cuenta, sus accesos y contratos históricos: solo cambia su vigencia.
 update public.cliente_accesos set activo=false,updated_at=now() where cliente_id=p_cliente_id and activo;
 update public.cliente_servicios set activo=false,updated_at=now() where cliente_id=p_cliente_id and activo;
 get diagnostics v_servicios=row_count;
 if v_servicios<>jsonb_array_length(v_vista->'servicios')
   or exists(select 1 from public.cliente_servicios where cliente_id=p_cliente_id and activo)
   or exists(select 1 from public.cliente_accesos where cliente_id=p_cliente_id and activo) then
   raise exception 'BAJA_CUENTA_SERVICIOS_CAMBIARON';
 end if;
 v_despues:=public.goxion_b2_desactivar_cliente(p_cliente_id,true,p_actor,'baja integral de cuenta');
 if v_despues->>'regimen_activo' is distinct from 'false' then raise exception 'BAJA_CUENTA_B2_NO_CONCILIADO'; end if;

 -- Si la fuente canónica todavía calcula algún importe, revierte todo.
 v_despues:=public.goxion_hibrido_contrato_unico_v1(p_cliente_id,v_hoy);
 if v_despues->>'ok' is distinct from 'true' or v_despues->>'publicable' is distinct from 'true'
   or v_despues->>'total_pendiente_centavos' is distinct from '0'
   or coalesce(v_despues->>'total_prepago_pendiente_centavos','0')<>'0' then
   raise exception 'BAJA_CUENTA_SALDO_POSTERIOR_NO_CONCILIADO';
 end if;

 v_resultado:=jsonb_build_object('ok',true,'repetida',false,'cliente_id',p_cliente_id,
   'operacion_id',p_operacion_id,'fecha_efectiva',v_hoy,'servicios_desactivados',v_servicios,
   'renovaciones_tras_baja_centavos',0,'retiro_externo','pendiente_manual');
 insert into public.goxion_b2_auditoria(accion,antes,cliente_id,despues,entidad,entidad_id,ocurrido_en)
 values('actualizar',jsonb_build_object('vista',v_vista,'ciclos_proyectados',v_ciclos,'cargos_proyectados',v_cargos),
    p_cliente_id,jsonb_build_object('tipo','baja_integral_admin_v1','actor',p_actor,'resultado',v_resultado),
    'obligacion',p_operacion_id,now());
 return v_resultado;
end $fn$;

revoke all on function public.goxion_admin_ejecutar_baja_cuenta_v1(uuid,uuid,jsonb,text) from public,anon,authenticated;
grant execute on function public.goxion_admin_ejecutar_baja_cuenta_v1(uuid,uuid,jsonb,text) to service_role;
