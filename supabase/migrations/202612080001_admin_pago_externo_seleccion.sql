-- Extend the existing external-payment workflow. No new ledger or receipt writer.
-- Service-role only: the Admin Edge function remains the authentication boundary.
create or replace function public.goxion_admin_cotizar_pago_externo_seleccion_v1(
 p_cliente_id uuid,p_fecha_pago date)
returns jsonb language plpgsql set search_path='' as $f$
declare q jsonb; items jsonb;
begin
 q:=public.goxion_admin_cotizar_pago_externo_fecha_v1(p_cliente_id,p_fecha_pago);
 select coalesce(jsonb_agg(item||jsonb_build_object(
   'admite_abono',item->>'origen_tipo'='acceso' or (item->>'mora_centavos')::bigint=0,
   'nombre',case when item->>'origen_tipo'='mensual' then 'Ciclo mensual' else cs.nombre end,
   'ordinal',ca.ordinal)
   order by ord),'[]'::jsonb) into items
 from jsonb_array_elements(q->'obligaciones') with ordinality as t(item,ord)
 left join public.goxion_b2_cargos b on item->>'origen_tipo'='acceso' and b.id::text=item->>'origen_id' and b.cliente_id=p_cliente_id
 left join public.cliente_servicios cs on cs.id=b.cliente_servicio_id and cs.cliente_id=p_cliente_id
 left join public.cliente_accesos ca on ca.id=b.cliente_acceso_id and ca.cliente_id=p_cliente_id;
 return q||jsonb_build_object('modo_captura','seleccion_v1','obligaciones',items);
end $f$;
revoke all on function public.goxion_admin_cotizar_pago_externo_seleccion_v1(uuid,date) from public,anon,authenticated;
grant execute on function public.goxion_admin_cotizar_pago_externo_seleccion_v1(uuid,date) to service_role;

create or replace function public.goxion_admin_pago_externo_seleccion_v1(
 p_cliente_id uuid,p_periodo date,p_fecha_pago date,p_evidencia_nota text,
 p_operation_id uuid,p_confirmado boolean,p_asignaciones jsonb)
returns jsonb language plpgsql set search_path='' as $f$
declare
 hoy date:=(now() at time zone 'America/Mexico_City')::date;
 nota text:=btrim(coalesce(p_evidencia_nota,''));
 a jsonb; item jsonb; q jsonb; r jsonb; previo record;
 asignaciones jsonb; ops jsonb:='[]'; op uuid;
 monto bigint; saldo bigint; total bigint:=0; mora bigint:=0; aplicada bigint; n int;
begin
 if p_confirmado is distinct from true or p_cliente_id is null or p_operation_id is null
 or p_periodo is null or p_periodo<>date_trunc('month',p_periodo)::date
 or p_fecha_pago is null or p_fecha_pago>hoy or length(nota) not between 8 and 240
 or jsonb_typeof(p_asignaciones) is distinct from 'array' then
  raise exception 'FIN_PAGO_EXTERNO_DATOS_INVALIDOS';end if;
 n:=jsonb_array_length(p_asignaciones);
 if n not between 1 and 100 then raise exception 'FIN_ASIGNACIONES_INVALIDAS';end if;
 -- Strictly validate and normalize before taking locks or casting user input.
 for a in select value from jsonb_array_elements(p_asignaciones) loop
  if jsonb_typeof(a) is distinct from 'object'
  or coalesce(a->>'origen_tipo','') not in ('mensual','acceso')
  or coalesce(a->>'origen_id','') !~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
  or coalesce(a->>'monto_centavos','') !~ '^[1-9][0-9]{0,9}$'
  or coalesce(a->>'saldo_esperado_centavos','') !~ '^[1-9][0-9]{0,9}$' then
   raise exception 'FIN_ASIGNACIONES_INVALIDAS';end if;
  monto:=(a->>'monto_centavos')::bigint;saldo:=(a->>'saldo_esperado_centavos')::bigint;
  if monto>saldo or saldo>1000000000 then raise exception 'FIN_ASIGNACIONES_INVALIDAS';end if;
  total:=total+monto;
 end loop;
 if total>1000000000 or (select count(distinct (value->>'origen_tipo',value->>'origen_id')) from jsonb_array_elements(p_asignaciones))<>n
 then raise exception 'FIN_ASIGNACIONES_INVALIDAS';end if;
 select jsonb_agg(jsonb_build_object('origen_tipo',value->>'origen_tipo','origen_id',value->>'origen_id',
  'monto_centavos',(value->>'monto_centavos')::bigint,'saldo_esperado_centavos',(value->>'saldo_esperado_centavos')::bigint)
  order by value->>'origen_tipo',value->>'origen_id') into asignaciones
 from jsonb_array_elements(p_asignaciones);
 perform 1 from public.clientes where id=p_cliente_id for update;
 if not found then raise exception 'FIN_CLIENTE_NO_HABILITADO';end if;
 select * into previo from public.goxion_admin_pagos_externos_v1 where operation_id=p_operation_id;
 if found then
  if previo.cliente_id is distinct from p_cliente_id or previo.periodo is distinct from p_periodo
  or previo.monto_centavos is distinct from total or previo.fecha_pago is distinct from p_fecha_pago
  or previo.evidencia_nota is distinct from nota or previo.resultado->'asignaciones' is distinct from asignaciones
  then raise exception 'FIN_CLAVE_REUTILIZADA';end if;
  return previo.resultado||jsonb_build_object('repetida',true);
 end if;
 q:=public.goxion_admin_cotizar_pago_externo_seleccion_v1(p_cliente_id,p_fecha_pago);
 if (q->>'periodo')::date is distinct from p_periodo or q->>'modo' not in ('mensual','multifecha')
 then raise exception 'FIN_SALDO_O_PERIODO_DESACTUALIZADO';end if;
 -- Validate every selected obligation on the same snapshot before anything is applied.
 for a in select value from jsonb_array_elements(asignaciones) loop
  select value into item from jsonb_array_elements(q->'obligaciones')
   where value->>'origen_tipo'=a->>'origen_tipo' and value->>'origen_id'=a->>'origen_id';
  if item is null or item->>'liquidado' is distinct from 'false'
  or (item->>'saldo_pendiente_centavos')::bigint is distinct from (a->>'saldo_esperado_centavos')::bigint then
   raise exception 'FIN_SALDO_O_PERIODO_DESACTUALIZADO';end if;
  if (a->>'monto_centavos')::bigint<(a->>'saldo_esperado_centavos')::bigint
  and item->>'admite_abono' is distinct from 'true' then
   -- The monthly engine has no explicit allocation of a partial payment to
   -- accrued mora. Do not report an invented number to cash accounting.
   raise exception 'FIN_ABONO_MORA_REQUIERE_CONCILIACION';end if;
 end loop;
 perform set_config('goxion.pago_externo_atestacion',p_cliente_id::text||'|'||p_periodo::text||'|'||p_fecha_pago::text,true);
 for a,item in
  select x.value,y.value from jsonb_array_elements(asignaciones) x
  join jsonb_array_elements(q->'obligaciones') y on y.value->>'origen_tipo'=x.value->>'origen_tipo' and y.value->>'origen_id'=x.value->>'origen_id'
  order by (y.value->>'vencimiento')::date,y.value->>'origen_id'
 loop
  monto:=(a->>'monto_centavos')::bigint;saldo:=(a->>'saldo_esperado_centavos')::bigint;op:=gen_random_uuid();
  r:=goxion_motor.aprobar_con_efectos_v1(p_cliente_id,p_periodo,item->>'origen_tipo',(item->>'origen_id')::uuid,
    op,monto,saldo,p_fecha_pago,p_fecha_pago<=(item->>'vencimiento')::date,
    'Comprobante recibido por Admin: '||nota,'admin:pago-externo-v1');
  if r->>'ok' is distinct from 'true' or (r->>'saldo_restante_centavos')::bigint is distinct from saldo-monto then
   raise exception 'FIN_PAGO_NO_CONCILIADO';end if;
  aplicada:=case when item->>'origen_tipo'='acceso' then (r->'acreditacion_original'->>'mora_aplicada_centavos')::bigint
                when monto=saldo then (item->>'mora_centavos')::bigint else 0 end;
  if aplicada is null or aplicada<0 or aplicada>monto then raise exception 'FIN_PAGO_NO_CONCILIADO';end if;
  mora:=mora+aplicada;
  ops:=ops||jsonb_build_array(jsonb_build_object('operation_id',op,'origen_id',item->>'origen_id','monto_centavos',monto));
 end loop;
 perform set_config('goxion.pago_externo_atestacion','',true);
 if jsonb_array_length(ops)<>n then raise exception 'FIN_PAGO_NO_CONCILIADO';end if;
 r:=jsonb_build_object('ok',true,'operation_id',p_operation_id,'periodo_pagado',p_periodo,
   'monto_centavos',total,'mora_centavos',mora,'operaciones',ops,'asignaciones',asignaciones,'repetida',false);
 insert into public.goxion_admin_pagos_externos_v1(operation_id,cliente_id,periodo,monto_centavos,fecha_pago,evidencia_nota,resultado)
 values(p_operation_id,p_cliente_id,p_periodo,total,p_fecha_pago,nota,r);
 return r;
end $f$;
revoke all on function public.goxion_admin_pago_externo_seleccion_v1(uuid,date,date,text,uuid,boolean,jsonb) from public,anon,authenticated;
grant execute on function public.goxion_admin_pago_externo_seleccion_v1(uuid,date,date,text,uuid,boolean,jsonb) to service_role;
