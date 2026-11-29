-- QA únicamente; fixtures sintéticos y rollback, no cambiar fecha de apertura.
begin;
set local role service_role;
do $$
declare
  ini date:=public.goxion_finanzas_fecha_apertura_v1();
  mes date:=date_trunc('month',ini)::date;
  cid uuid; previo jsonb; despues jsonb; anterior jsonb;
  op uuid:=gen_random_uuid(); rechazado boolean:=false;
begin
  if ini<>date '2026-12-15' then raise exception 'TEST_FECHA';end if;
  if has_function_privilege('anon','public.goxion_finanzas_fecha_apertura_v1()','EXECUTE')
    or has_function_privilege('authenticated','public.goxion_finanzas_resumen_v1(date)','EXECUTE') then raise exception 'TEST_ACL';end if;
  select c.id into strict cid from public.clientes c
    where not exists(select 1 from public.goxion_finanzas_exclusiones_v1 e where e.cliente_id=c.id) limit 1;
  previo:=public.goxion_finanzas_resumen_divisas_v1(mes);
  anterior:=public.goxion_finanzas_resumen_divisas_v1((mes-interval '1 month')::date);
  if anterior->>'estado_caja'<>'fuera_del_historial' or (anterior->>'ingresos_registrados_centavos')::bigint<>0
    or (anterior->>'egresos_registrados_centavos')::bigint<>0 or jsonb_array_length(anterior->'movimientos')<>0 then raise exception 'TEST_HISTORIAL';end if;
  -- Simular dos fechas efectivas de recibos de un periodo anterior. No tocar motor.
  insert into public.pagos(id,cliente_id,fecha,periodo,monto,estado)
  values(gen_random_uuid(),cid,ini-1,'2000-01',10.01,'pagado'),
        (gen_random_uuid(),cid,ini,'2000-02',20.02,'pagado');
  insert into public.goxion_finanzas_movimientos_v1(operation_id,tipo,fecha,monto_centavos,concepto)
  values(gen_random_uuid(),'egreso',ini-1,3003,'QA anterior a apertura'),
        (gen_random_uuid(),'egreso',ini,4004,'QA exactamente apertura');
  despues:=public.goxion_finanzas_resumen_divisas_v1(mes);
  if (despues->>'ingresos_registrados_centavos')::bigint-(previo->>'ingresos_registrados_centavos')::bigint<>2002
    or (despues->>'egresos_registrados_centavos')::bigint-(previo->>'egresos_registrados_centavos')::bigint<>4004
    or (despues->>'egresos_registrados_count')::int-(previo->>'egresos_registrados_count')::int<>1
    or (despues->>'flujo_registrado_centavos')::bigint-(previo->>'flujo_registrado_centavos')::bigint<>-2002
    or (despues->>'inicio_caja')::date<>ini
    or exists(select 1 from jsonb_array_elements(despues->'movimientos') m where (m->>'fecha')::date<ini)
    or despues->'costo_mensual_proyectado_mxn'<>previo->'costo_mensual_proyectado_mxn'
    then raise exception 'TEST_FRONTERA';end if;
  begin
    perform public.goxion_finanzas_registrar_movimiento_v1(op,'egreso',least(ini-1,(now() at time zone 'America/Mexico_City')::date),null,null,101,'QA fecha fuera de apertura',true);
  exception when others then if sqlerrm='FIN_FECHA_ANTERIOR_APERTURA' then rechazado:=true;else raise;end if;end;
  if not rechazado then raise exception 'TEST_RECHAZO';end if;
end $$;
rollback;
