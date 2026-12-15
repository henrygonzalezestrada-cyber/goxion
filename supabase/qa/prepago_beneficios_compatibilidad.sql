-- F2/F4, integración sobre main 15/12/2026; ejecutar después de
-- prepago_adquisicion_real_v1.sql, antes de activar adquisiciones.
-- Pendiente de verificación con el paquete completo. No modifica reglas
-- de acumulación, prioridad ni consumo de cupones: alinea su base mensual
-- con goxion_estado_cuenta_core_v1, que ya excluye contratos prepagados.
do $patch$
declare d text; a text; b text;
begin
  d:=pg_get_functiondef('public.goxion_consumir_beneficios_on_pago()'::regprocedure);
  a:='from public.cliente_servicios cs where cs.cliente_id=new.cliente_id and cs.activo=true;';
  b:='from public.cliente_servicios cs where cs.cliente_id=new.cliente_id and cs.activo=true and not goxion_motor.es_contrato_prepago_v1(cs.id);';
  if length(d)-length(replace(d,a,''))<>length(a) then raise exception 'PREPAGO_CONSUMO_BENEFICIOS_ANCLA'; end if;
  if position('goxion_beneficios_periodo' in d)=0 then raise exception 'PREPAGO_CONSUMO_BENEFICIOS_OWNER'; end if;
  execute replace(d,a,b);
end $patch$;
