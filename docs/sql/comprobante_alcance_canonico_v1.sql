-- F3/F4: contrato de lectura de un alcance exacto de comprobante.
-- Reutiliza la cotización de captura flexible; no crea obligaciones, no
-- modifica revisión, no acredita, no habilita prepago ni cambia el render.
-- p_seleccion NULL = todas las obligaciones cobrables del periodo, no una
-- autorización para pagar vencimientos futuros ni mezclar periodos.
create or replace function public.goxion_cotizar_alcance_comprobante_v1(
 p_cliente uuid,p_periodo date,p_seleccion jsonb default null
) returns jsonb language plpgsql security invoker set search_path='' as $f$
declare q jsonb; items jsonb; seleccion jsonb; total bigint; ordinario bigint; paquetes bigint;
 hoy date:=(now() at time zone 'America/Mexico_City')::date; n integer;
begin
 if p_cliente is null or p_periodo is null or not isfinite(p_periodo)
 or p_periodo<>date_trunc('month',p_periodo)::date then raise exception 'COMPROBANTE_ALCANCE_INVALIDO';end if;
 if p_seleccion is not null then
  if jsonb_typeof(p_seleccion) is distinct from 'array' then raise exception 'COMPROBANTE_ALCANCE_INVALIDO';end if;
  n:=jsonb_array_length(p_seleccion);
  if n not between 1 and 100 or exists(
   select 1 from jsonb_array_elements(p_seleccion) x where jsonb_typeof(x) is distinct from 'object'
   or coalesce(x->>'origen_tipo','') not in ('mensual','acceso','prepago')
   or coalesce(x->>'origen_id','') !~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
  ) or (select count(distinct (x->>'origen_tipo',x->>'origen_id')) from jsonb_array_elements(p_seleccion) x)<>n
  then raise exception 'COMPROBANTE_ALCANCE_INVALIDO';end if;
 end if;
 q:=public.goxion_admin_cotizar_pago_externo_seleccion_v1(p_cliente,hoy,p_periodo);
 if q->>'ok' is distinct from 'true' or q->>'cobrable' is distinct from 'true'
 or (q->>'periodo')::date is distinct from p_periodo or jsonb_typeof(q->'obligaciones') is distinct from 'array'
 then raise exception 'COMPROBANTE_ALCANCE_NO_CONCILIADO';end if;
 -- Same current quote as Admin. Monthly advance remains a permissible
 -- ordinary selection; B2 future dates are never included implicitly.
 select coalesce(jsonb_agg(x order by x->>'origen_tipo',x->>'origen_id'),'[]'::jsonb) into items
 from jsonb_array_elements(q->'obligaciones') x
 where x->>'liquidado'='false' and (x->>'saldo_pendiente_centavos')::bigint>0
 and x->>'origen_tipo' in ('mensual','acceso','prepago')
 and (p_seleccion is not null or x->>'origen_tipo'='mensual' or (x->>'vencimiento')::date<=hoy)
 and (p_seleccion is null or exists(select 1 from jsonb_array_elements(p_seleccion) s
 where s->>'origen_tipo'=x->>'origen_tipo' and s->>'origen_id'=x->>'origen_id'));
 if jsonb_array_length(items)=0 or (p_seleccion is not null and jsonb_array_length(items)<>n)
 then raise exception 'COMPROBANTE_ALCANCE_NO_DISPONIBLE';end if;
 if (select count(distinct (x->>'origen_tipo',x->>'origen_id')) from jsonb_array_elements(items) x)<>jsonb_array_length(items)
 then raise exception 'COMPROBANTE_ALCANCE_NO_CONCILIADO';end if;
 select jsonb_agg(jsonb_build_object('origen_tipo',x->>'origen_tipo','origen_id',x->>'origen_id',
   'saldo_esperado_centavos',(x->>'saldo_pendiente_centavos')::bigint,
   'monto_centavos',(x->>'saldo_pendiente_centavos')::bigint)
   order by x->>'origen_tipo',x->>'origen_id'),
   sum((x->>'saldo_pendiente_centavos')::bigint),
   coalesce(sum((x->>'saldo_pendiente_centavos')::bigint) filter(where x->>'origen_tipo'<>'prepago'),0),
   coalesce(sum((x->>'saldo_pendiente_centavos')::bigint) filter(where x->>'origen_tipo'='prepago'),0)
 into seleccion,total,ordinario,paquetes from jsonb_array_elements(items) x;
 if total is null or total<=0 or total>1000000000 or total<>ordinario+paquetes
 then raise exception 'COMPROBANTE_ALCANCE_NO_CONCILIADO';end if;
 return jsonb_build_object('ok',true,'cliente_id',p_cliente,'periodo',p_periodo,'fecha_cotizacion',hoy,
   'modo',q->>'modo','obligaciones',items,'asignaciones',seleccion,'monto_centavos',total,
   'ordinario_centavos',ordinario,'prepago_centavos',paquetes,
   'alcance_version','comprobante-alcance-v1','solo_cotizacion',true);
end $f$;
revoke all on function public.goxion_cotizar_alcance_comprobante_v1(uuid,date,jsonb) from public,anon,authenticated;
grant execute on function public.goxion_cotizar_alcance_comprobante_v1(uuid,date,jsonb) to service_role;
