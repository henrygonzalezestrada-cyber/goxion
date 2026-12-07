-- BORRADOR QA. El recibo mensual legacy se deduplica sólo contra una
-- acreditación mensual/B2 de ese periodo, nunca contra un paquete cerrado.
-- La operación prepago ya está incluida en la primera rama del flujo.
do $patch$
declare f text; old text:='and o.saldo_resultante_centavos=0)';
begin
 select pg_get_functiondef('public.goxion_finanzas_resumen_v1(date)'::regprocedure) into f;
 if length(f)-length(replace(f,old,''))<>length(old)
 then raise exception 'PREPAGO_CAJA_OWNER_DELTA_FAILED'; end if;
 execute replace(f,old,'and o.saldo_resultante_centavos=0 and o.origen_tipo in (''mensual'',''acceso''))');
end $patch$;
