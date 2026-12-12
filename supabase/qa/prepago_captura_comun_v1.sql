-- QA ONLY: compose package obligations into the SAME Admin selection quote
-- and evidence writer. No independent production payment entry point.
-- Prerequisites: A1-A3, acquisition, B2 isolation and prepago ledger modules.
create or replace function goxion_motor.cotizar_prepagos_admin_v1(p_cliente uuid,p_fecha date)
returns jsonb language plpgsql stable security invoker set search_path='' as $f$
declare a record; q jsonb; v jsonb:='[]'::jsonb; vence date; saldo bigint;
begin
 for a in select id,nombre_snapshot,periodos_totales,condiciones_snapshot
 from public.promocion_adquisiciones
 where cliente_id=p_cliente and estado='activa'
 and condiciones_snapshot->>'modelo_cobro'='prepago_v1'
 order by id loop
  if (a.condiciones_snapshot->>'fecha_contratacion')::date>p_fecha then continue;end if;
  q:=goxion_motor.cotizar_prepago_adquisicion_v1(p_cliente,a.id,p_fecha);
  vence:=(q->>'proximo_cobro')::date; saldo:=(q->>'exigible_hoy_centavos')::bigint;
  if vence is not null and saldo>0 then
   v:=v||jsonb_build_array(jsonb_build_object(
    'origen_tipo','prepago','origen_id',a.id,'periodo',date_trunc('month',vence::timestamp)::date,
    'nombre',a.nombre_snapshot||' · paquete de '||a.periodos_totales||' mes(es)',
    'vencimiento',vence,'base_centavos',(q->>'precio_paquete_centavos')::bigint,
    'saldo_pendiente_centavos',saldo,'mora_centavos',0,'descuento_centavos',0,'liquidado',false,
    'admite_abono',true,'admite_decision_mora',false,'cobertura_pagada_hasta',q->'cobertura_pagada_hasta'));
  end if;
 end loop;
 return v;
end $f$;
revoke all on function goxion_motor.cotizar_prepagos_admin_v1(uuid,date) from public,anon,authenticated;
grant execute on function goxion_motor.cotizar_prepagos_admin_v1(uuid,date) to service_role;

-- A package isn't postpaid credit: on a later collection date, don't invent
-- mora or coverage before receipt. Keep the contractual anchor and actual
-- punctuality; allow late/partial collection without a fake monthly receipt.
do $patch$
declare f text; old text; new text; pares text[][]; i integer;
begin
 f:=pg_get_functiondef('goxion_motor.aprobar_prepago_cartera_v1(uuid,date,uuid,uuid,bigint,bigint,date,boolean,text,text)'::regprocedure);
 pares:=array[
 array['or p_puntual is distinct from true','or p_puntual is null'],
 array[ $a$if vence is null or p_fecha_pago<>vence then raise exception 'PREPAGO_FECHA_REQUIERE_CONCILIACION';end if;$a$,
        $a$if vence is null or p_fecha_pago<vence or p_puntual is distinct from (p_fecha_pago<=vence) then raise exception 'PREPAGO_FECHA_REQUIERE_CONCILIACION';end if;$a$],
 array['saldo-p_monto_centavos,p_fecha_pago,true,p_nota,p_actor,r);','saldo-p_monto_centavos,p_fecha_pago,p_puntual,p_nota,p_actor,r);']
 ];
 for i in 1..array_length(pares,1) loop
  old:=pares[i][1];new:=pares[i][2];
  if length(f)-length(replace(f,old,''))<>length(old) then raise exception 'PREPAGO_PAGO_FECHA_ANCLA_%',i;end if;
  f:=replace(f,old,new);
 end loop;
 execute f;
 -- Extend the existing quote: preserve the previous ordinary path, allowing only
 -- absence-of-balance/period to fall back to a genuinely due package.
 f:=pg_get_functiondef('public.goxion_admin_cotizar_pago_externo_seleccion_v1(uuid,date,date)'::regprocedure);
 old:='declare q jsonb; items jsonb;';
 new:=old||' prepagos jsonb; extras jsonb; opciones jsonb; actual date; total_extra bigint; otro jsonb;';
 if length(f)-length(replace(f,old,''))<>length(old) then raise exception 'PREPAGO_COTIZADOR_DECL_ANCLA';end if;
 f:=replace(f,old,new);
 old:='q:=public.goxion_admin_periodos_pago_v1(p_cliente_id,p_fecha_pago,p_periodo);';
 new:=$a$if p_fecha_pago is null or p_fecha_pago>(now() at time zone 'America/Mexico_City')::date then raise exception 'FIN_FECHA_PAGO_INVALIDA';end if;
 prepagos:=goxion_motor.cotizar_prepagos_admin_v1(p_cliente_id,p_fecha_pago);
 begin
  q:=public.goxion_admin_periodos_pago_v1(p_cliente_id,p_fecha_pago,p_periodo);
 exception when others then
  if SQLERRM not in ('FIN_SIN_SALDO_COBRABLE','FIN_PERIODO_NO_DISPONIBLE') or jsonb_array_length(prepagos)=0 then raise;end if;
  actual:=p_periodo;
  if actual is null then select min((value->>'periodo')::date) into actual from jsonb_array_elements(prepagos);end if;
  if not exists(select 1 from jsonb_array_elements(prepagos) where (value->>'periodo')::date=actual) then raise;end if;
  q:=jsonb_build_object('ok',true,'cobrable',true,'cliente_id',p_cliente_id,'periodo',actual,'modo','prepago',
   'total_pendiente_centavos',0,'obligaciones','[]'::jsonb,'periodos_disponibles','[]'::jsonb,
   'fecha_pago',p_fecha_pago,'fecha_calculo',p_fecha_pago);
  -- When the package has a different due month, keep the ordinary period selectable.
  begin
   otro:=public.goxion_admin_periodos_pago_v1(p_cliente_id,p_fecha_pago,null);
   q:=q||jsonb_build_object('periodos_disponibles',otro->'periodos_disponibles');
  exception when others then
   if SQLERRM not in ('FIN_SIN_SALDO_COBRABLE','FIN_PERIODO_NO_DISPONIBLE','FIN_FECHA_ANTES_PERIODO','FIN_FECHA_REQUIERE_CONCILIACION') then raise;end if;
  end;
 end;$a$;
 if length(f)-length(replace(f,old,''))<>length(old) then raise exception 'PREPAGO_COTIZADOR_FUENTE_ANCLA';end if;
 f:=replace(f,old,new);
 old:=$a$return q||jsonb_build_object('modo_captura','seleccion_v1','obligaciones',items);$a$;
 new:=$a$actual:=(q->>'periodo')::date;
 select coalesce(jsonb_agg(value order by value->>'vencimiento',value->>'origen_id'),'[]'::jsonb),
 coalesce(sum((value->>'saldo_pendiente_centavos')::bigint),0) into extras,total_extra
 from jsonb_array_elements(prepagos) where (value->>'periodo')::date=actual;
 select coalesce(jsonb_agg(jsonb_build_object('periodo',p,'seleccionado',p=actual) order by p),'[]'::jsonb) into opciones
 from (select (value->>'periodo')::date p from jsonb_array_elements(q->'periodos_disponibles')
       union select (value->>'periodo')::date from jsonb_array_elements(prepagos)) z;
 return q||jsonb_build_object('modo_captura','seleccion_v1','obligaciones',items||extras,
  'periodos_disponibles',opciones,'total_pendiente_centavos',(q->>'total_pendiente_centavos')::bigint+total_extra);$a$;
 if length(f)-length(replace(f,old,''))<>length(old) then raise exception 'PREPAGO_COTIZADOR_RESULTADO_ANCLA';end if;
 execute replace(f,old,new);

 -- Extend the audited batch, not the QA wrapper or a separate cash writer.
 f:=pg_get_functiondef('public.goxion_admin_pago_externo_seleccion_v1(uuid,date,date,text,uuid,boolean,jsonb)'::regprocedure);
 pares:=array[
 array[$a$not in ('mensual','acceso')$a$,$a$not in ('mensual','acceso','prepago')$a$],
 array[$a$q->>'modo' not in ('mensual','multifecha')$a$,$a$q->>'modo' not in ('mensual','multifecha','prepago')$a$],
 array[$a$r:=goxion_motor.aprobar_con_efectos_v1(p_cliente_id,p_periodo,item->>'origen_tipo',(item->>'origen_id')::uuid,$a$,$a$if item->>'origen_tipo'='prepago' then
 perform set_config('goxion.prepago_atestacion',p_cliente_id::text||'|'||(item->>'origen_id')||'|'||op::text||'|'||p_fecha_pago::text,true);
end if;
r:=goxion_motor.aprobar_con_efectos_v1(p_cliente_id,p_periodo,item->>'origen_tipo',(item->>'origen_id')::uuid,$a$],
 array[$a$'Comprobante recibido por Admin: '||nota,'admin:pago-externo-v1');$a$,$a$case when item->>'origen_tipo'='prepago' then nota else 'Comprobante recibido por Admin: '||nota end,
case when item->>'origen_tipo'='prepago' then 'admin:prepago-v1' else 'admin:pago-externo-v1' end);
perform set_config('goxion.prepago_atestacion','',true);$a$],
 array[$a$aplicada:=case when item->>'origen_tipo'='acceso'$a$,$a$aplicada:=case when item->>'origen_tipo'='prepago' then 0 when item->>'origen_tipo'='acceso'$a$]
 ];
 for i in 1..array_length(pares,1) loop
  old:=pares[i][1];new:=pares[i][2];
  if length(f)-length(replace(f,old,''))<>length(old) then raise exception 'PREPAGO_CAPTURA_ANCLA_%',i;end if;
  f:=replace(f,old,new);
 end loop;
 execute f;
 -- Do not let the old full-payment endpoint replay a multi-assignment receipt.
 f:=pg_get_functiondef('public.goxion_admin_pago_externo_v1(uuid,date,bigint,date,text,uuid,boolean)'::regprocedure);
 old:=$a$if previo.resultado->>'origen_tipo'='prepago' or$a$;
 if length(f)-length(replace(f,old,''))<>length(old) then raise exception 'PREPAGO_REPLAY_ANCLA';end if;
 execute replace(f,old,old||$a$ previo.resultado ? 'asignaciones' or$a$);
end $patch$;

-- Same ledger, distinct origin namespaces: ordinary snapshots must never
-- count prepayments as extra monthly obligations, irrespective of batch order.
do $patch$
declare f text; old text;
begin
 f:=pg_get_functiondef('goxion_motor.sincronizar_obligaciones_periodo_v1(uuid,date,date)'::regprocedure);
 old:='where cliente_id=p_cliente_id and periodo=v_periodo;';
 if length(f)-length(replace(f,old,''))<>length(old) then raise exception 'PREPAGO_SNAPSHOT_ANCLA';end if;
 execute replace(f,old,'where cliente_id=p_cliente_id and periodo=v_periodo and origen_tipo in (''mensual'',''acceso'');');
 f:=pg_get_functiondef('goxion_motor.aprobar_con_efectos_v1(uuid,date,text,uuid,uuid,bigint,bigint,date,boolean,text,text)'::regprocedure);
 old:='and o.fecha_snapshot=p_fecha_snapshot;';
 if length(f)-length(replace(f,old,''))<>length(old) then raise exception 'PREPAGO_ESCRITOR_SNAPSHOT_ANCLA';end if;
 execute replace(f,old,'and o.fecha_snapshot=p_fecha_snapshot and o.origen_tipo in (''mensual'',''acceso'');');
end $patch$;
