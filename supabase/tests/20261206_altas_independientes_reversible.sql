-- Ejecutar junto a la migración dentro de BEGIN/ROLLBACK en GOXION QA.
-- Tres contratos (mismo servicio), tres accesos reales, dos fechas.
do $qa$
declare
  cid uuid:=gen_random_uuid(); sid uuid; other_sid uuid;
  original uuid; segundo uuid:=gen_random_uuid(); tercero uuid:=gen_random_uuid();
  cuarta uuid:=gen_random_uuid(); a_original uuid; a_segundo uuid; a_tercero uuid;
  v jsonb; error_code text; old_snapshot jsonb; date_snapshot jsonb;
  precio numeric:=79; can boolean;
begin
  insert into public.servicios(nombre,precio,costo,cuentas,limite,tipo_producto,modo_acceso,activo)
  values('QA ALTAS YOUTUBE',79,0,3,5,'individual','invitacion',true) returning id into sid;
  insert into public.servicios(nombre,precio,costo,cuentas,limite,tipo_producto,modo_acceso,activo)
  values('QA ALTAS OTRA',79,0,3,5,'individual','compartido',true) returning id into other_sid;
  insert into public.clientes(id,clave,folio,nombre,dia_pago,estado,periodo_pendiente,pagos_puntuales)
  values(cid,'QAA'||substr(cid::text,1,8),'QAA'||substr(cid::text,10,4),'QA ALTAS INDEPENDIENTES',15,'pendiente','2026-12-01',0);
  insert into public.cliente_servicios(cliente_id,servicio_id,nombre,monto,activo)
  values(cid,sid,'QA ALTAS YOUTUBE',precio,true) returning id into original;
  select id into a_original from public.cliente_accesos where cliente_servicio_id=original and activo;
  v=public.goxion_hibrido_guardar_calendario_confirmado_v1(original,jsonb_build_array(
     jsonb_build_object('acceso_id',a_original,'cobertura_hasta','2026-12-15','dia_corte',15,'precio_centavos',7900,'confirmado',true)),'admin:qa_altas');
  select to_jsonb(s) into old_snapshot from public.cliente_servicios s where id=original;
  select to_jsonb(cal) into date_snapshot from public.goxion_calendario_accesos cal where cliente_acceso_id=a_original;
  -- Una alta idéntica con otra clave es otro contrato.
  v=public.goxion_alta_servicio_admin_v1(segundo,cid,sid,precio);
  if v->>'ok'<>'true' or v->>'repetida'<>'false' or v->'servicio'->>'id'<>segundo::text then raise exception 'Alta fallida';end if;
  v=public.goxion_alta_servicio_admin_v1(segundo,cid,sid,precio);
  if v->>'repetida'<>'true' or v->'servicio'->>'id'<>segundo::text then raise exception 'Replay fallido';end if;
  select id into a_segundo from public.cliente_accesos where cliente_servicio_id=segundo and activo;
  v=public.goxion_hibrido_guardar_calendario_confirmado_v1(segundo,jsonb_build_array(
     jsonb_build_object('acceso_id',a_segundo,'cobertura_hasta','2026-12-15','dia_corte',15,'precio_centavos',7900,'confirmado',true)),'admin:qa_altas');
  if v->>'ok'<>'true' then raise exception 'Fecha igual no guardada';end if;
  if v->'sincronizacion'->>'codigo'<>'SIN_CAMBIOS_FECHA_UNICA'
    or (public.goxion_estado_financiero(cid,'2026-12-06')->>'subtotal')::numeric<>158
    or coalesce((select activo from public.goxion_b2_regimen_cliente where cliente_id=cid),false)
    then raise exception 'Fecha única no conservó régimen/subtotal';end if;
  v=public.goxion_alta_servicio_admin_v1(tercero,cid,sid,precio);
  select id into a_tercero from public.cliente_accesos where cliente_servicio_id=tercero and activo;
  v=public.goxion_hibrido_guardar_calendario_confirmado_v1(tercero,jsonb_build_array(
     jsonb_build_object('acceso_id',a_tercero,'cobertura_hasta','2026-12-20','dia_corte',20,'precio_centavos',7900,'confirmado',true)),'admin:qa_altas');
  if v->>'ok'<>'true' then raise exception 'Fecha diferente no guardada';end if;
  if v->'sincronizacion'->>'codigo'<>'ALTA_MULTIFECHA_PREPARADA'
    or (public.goxion_estado_financiero(cid,'2026-12-06')->>'subtotal')::numeric<>237
    or not coalesce((select activo from public.goxion_b2_regimen_cliente where cliente_id=cid),false)
    then raise exception 'Multifecha no activó régimen/subtotal oficial';end if;
  v=public.goxion_b2_cotizar_ciclo(cid,'2026-12-01','2026-12-06');
  if v->>'ok'<>'true' or (v->>'total_pendiente_centavos')::int<>23700
    or jsonb_array_length(v->'cargos')<>3
    or (select count(*) from jsonb_array_elements(v->'cargos') c where c->>'vence'='2026-12-15')<>2
    or (select count(*) from jsonb_array_elements(v->'cargos') c where c->>'vence'='2026-12-20')<>1
    then raise exception 'Cotización B2 no conserva tres cargos y dos fechas';end if;
  if (select count(*) from public.cliente_servicios where cliente_id=cid and activo)<>3
     or (select count(*) from public.cliente_accesos where cliente_id=cid and activo)<>3
     or (select count(distinct dia_corte) from public.goxion_calendario_accesos where cliente_id=cid)<>2
     or (select count(*) from public.goxion_calendario_accesos where cliente_id=cid and dia_corte=15)<>2
     or (select sum(precio_centavos) from public.goxion_calendario_accesos where cliente_id=cid)<>23700
    then raise exception 'No hay tres accesos/precios/fechas independientes';end if;
  if old_snapshot is distinct from (select to_jsonb(s) from public.cliente_servicios s where id=original)
     or date_snapshot is distinct from (select to_jsonb(cal) from public.goxion_calendario_accesos cal where cliente_acceso_id=a_original)
     then raise exception 'Se modificó la contratación original';end if;
  -- Un ID no puede identificar otra plataforma y la tarifa obsoleta rechaza el alta.
  begin
    perform public.goxion_alta_servicio_admin_v1(segundo,cid,other_sid,precio);
    raise exception 'Se permitió reutilizar una clave distinta';
  exception when others then
    if sqlerrm<>'ALTA_CLAVE_REUTILIZADA' then raise; end if;
  end;
  begin
    perform public.goxion_alta_servicio_admin_v1(cuarta,cid,sid,precio+1);
    raise exception 'Se permitió tarifa incorrecta';
  exception when others then
    if sqlerrm<>'ALTA_PRECIO_CAMBIO' then raise; end if;
  end;
  -- Se mantiene la protección de los escritores históricos.
  begin
    insert into public.cliente_servicios(cliente_id,servicio_id,nombre,monto,activo)
    values(cid,sid,'QA ALTAS YOUTUBE',precio,true);
    raise exception 'La ruta heredada permitió un duplicado';
  exception when unique_violation then null;end;
  if has_function_privilege('anon','public.goxion_alta_servicio_admin_v1(uuid,uuid,uuid,numeric)','EXECUTE')
    or has_function_privilege('authenticated','public.goxion_alta_servicio_admin_v1(uuid,uuid,uuid,numeric)','EXECUTE')
    or not has_function_privilege('service_role','public.goxion_alta_servicio_admin_v1(uuid,uuid,uuid,numeric)','EXECUTE')
    then raise exception 'Permisos incorrectos';end if;
  -- Cancelar solo el segundo, nunca el nombre completo ni los demás.
  v=public.goxion_cancelar_servicio_admin_v1(segundo,true,'admin:qa_altas');
  if (select activo from public.cliente_servicios where id=segundo) is distinct from false
     or (select count(*) from public.cliente_servicios where cliente_id=cid and activo)<>2
     or (select count(*) from public.cliente_accesos where cliente_id=cid and activo)<>2
     or (select count(*) from public.pagos where cliente_id=cid)<>0
    then raise exception 'Cancelación afectó otros accesos o generó pagos';end if;
end $qa$;
