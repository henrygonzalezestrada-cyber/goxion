-- BORRADOR NO DESPLEGABLE: contrato de prepago confirmado 7/dic/2026.
-- La fecha exacta de una promoción mensual NO equivale a cobertura prepagada.
-- La función pura siguiente calcula un calendario de paquetes utilizando
-- exclusivamente el número de ciclos COMPLETAMENTE liquidados por el dueño
-- contable. No crea cargos, no escribe pagos y no puede acreditar cobertura.
create or replace function goxion_motor.cotizar_calendario_prepago_v1(
 p_fecha_contratacion date,p_meses integer,p_importe_centavos bigint,
 p_ciclos_liquidados integer,p_hoy date,p_renovacion_activa boolean
) returns jsonb language plpgsql immutable security invoker set search_path='' as $prepago$
declare v_meses_pagados bigint;v_hasta date;v_proximo date;v_fin_proximo date;v_estado text;
begin
 if p_fecha_contratacion is null or not isfinite(p_fecha_contratacion)
 or p_hoy is null or not isfinite(p_hoy)
 or p_meses is null or p_meses<=0 or p_importe_centavos is null or p_importe_centavos<=0
 or p_ciclos_liquidados is null or p_ciclos_liquidados<0 or p_renovacion_activa is null
 then raise exception 'PREPAGO_DATOS_INVALIDOS';end if;
 v_meses_pagados:=p_meses::bigint*p_ciclos_liquidados::bigint;
 if v_meses_pagados+p_meses>2147483647 then raise exception 'PREPAGO_DURACION_INVALIDA';end if;
 -- Elegir las fechas desde la misma ancla inicial evita que un febrero corto
 -- desplace definitivamente un vencimiento el día 29, 30 o 31.
 v_proximo:=(p_fecha_contratacion+make_interval(months=>v_meses_pagados::integer))::date;
 v_fin_proximo:=(p_fecha_contratacion+make_interval(months=>(v_meses_pagados+p_meses)::integer))::date;
 if p_ciclos_liquidados>0 then v_hasta:=v_proximo;end if;
 v_estado:=case
   when not p_renovacion_activa then 'sin_renovacion'
   when p_hoy<p_fecha_contratacion then 'programada'
   when p_ciclos_liquidados=0 then 'pago_inicial_pendiente'
   when p_hoy<v_hasta then 'vigente'
   when p_hoy=v_hasta then 'renovacion_pendiente'
   else 'renovacion_vencida' end;
 return jsonb_build_object(
   'fecha_contratacion',p_fecha_contratacion,'meses_por_paquete',p_meses,
   'precio_paquete_centavos',p_importe_centavos,'ciclos_liquidados',p_ciclos_liquidados,
   'cobertura_pagada_hasta',v_hasta,'estado',v_estado,
   'proximo_cobro',case when p_renovacion_activa then v_proximo end,
   'importe_proximo_centavos',case when p_renovacion_activa then p_importe_centavos end,
   'fin_cobertura_al_liquidar_proximo',case when p_renovacion_activa then v_fin_proximo end,
   'exigible_hoy_centavos',case when p_renovacion_activa and p_hoy>=v_proximo then p_importe_centavos else 0 end);
end $prepago$;
revoke all on function goxion_motor.cotizar_calendario_prepago_v1(date,integer,bigint,integer,date,boolean) from public,anon,authenticated;
grant execute on function goxion_motor.cotizar_calendario_prepago_v1(date,integer,bigint,integer,date,boolean) to service_role;

