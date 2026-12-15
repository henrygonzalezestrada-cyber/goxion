-- F2/F4: conciliar la proyección y cartera de paquetes con el resumen
-- oficial; no alterar fecha de apertura, flujo registrado ni historia.
-- Ejecutar después de prepago_captura_comun_v1 y prepago_caja_canonica_v1.
do $patch$
declare d text; a text; b text;
begin
 d:=pg_get_functiondef('public.goxion_finanzas_resumen_v1(date)'::regprocedure);
 a:='where cs.activo and cl.estado<>''suspendido'' and not exists(select 1 from public.goxion_finanzas_exclusiones_v1 e where e.cliente_id=cl.id);';
 b:=replace(a,'where cs.activo','where cs.activo and not goxion_motor.es_contrato_prepago_v1(cs.id)')||$add$
 select previsto+coalesce(sum(a.total_promocional_snapshot/nullif(a.periodos_totales,0)),0)
 into previsto from public.promocion_adquisiciones a
 join public.clientes cl on cl.id=a.cliente_id
 where a.estado='activa' and a.condiciones_snapshot->>'modelo_cobro'='prepago_v1'
 and cl.estado<>'suspendido'
 and not exists(select 1 from public.goxion_finanzas_exclusiones_v1 e where e.cliente_id=cl.id);
$add$;
 if length(d)-length(replace(d,a,''))<>length(a) then raise exception 'PREPAGO_FINANZAS_PROYECCION_ANCLA';end if;
 d:=replace(d,a,b);
 a:=$a$   if q->>'ok' is distinct from 'true' then omit:=omit+1; continue;end if;
   for j in select value from jsonb_array_elements(q->'obligaciones') loop$a$;
 b:=$b$   if q->>'ok' is distinct from 'true' then omit:=omit+1;end if;
   for j in select value from jsonb_array_elements(
      case when q->>'ok'='true' then coalesce(q->'obligaciones','[]'::jsonb) else '[]'::jsonb end
      ||goxion_motor.cotizar_prepagos_admin_v1(c.id,hoy)) loop$b$;
 if length(d)-length(replace(d,a,''))<>length(a) then raise exception 'PREPAGO_FINANZAS_CARTERA_ANCLA';end if;
 execute replace(d,a,b);
end $patch$;
