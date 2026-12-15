-- Contrato puro de calendario: NO acredita pagos ni certifica el motor integrado.
-- Ejecutar exclusivamente en QA junto al bloque $prepago$ de la migración
-- pendiente 202612070003 (no aplicar el parche del escritor mensual).
do $prueba$
declare r jsonb; inicio date:=date '2026-12-07'; n int;
begin
 -- Antes de confirmar el pago inicial, jamás presentar cobertura pagada.
 r:=goxion_motor.cotizar_calendario_prepago_v1(inicio,3,9900,0,inicio,true);
 if r->>'estado'<>'pago_inicial_pendiente' or r->>'cobertura_pagada_hasta' is not null
 or (r->>'exigible_hoy_centavos')::int<>9900 or r->>'proximo_cobro'<>'2026-12-07'
 or r->>'fin_cobertura_al_liquidar_proximo'<>'2027-03-07' then raise exception 'PREPAGO_INICIAL %',r;end if;
 -- Un pago confirmado cubre el paquete entero. Ningún cargo mensual intermedio.
 for n in 0..89 loop
   r:=goxion_motor.cotizar_calendario_prepago_v1(inicio,3,9900,1,inicio+n,true);
   if r->>'estado'<>'vigente' or r->>'cobertura_pagada_hasta'<>'2027-03-07'
   or r->>'proximo_cobro'<>'2027-03-07' or (r->>'exigible_hoy_centavos')::int<>0
   or (r->>'importe_proximo_centavos')::int<>9900 then raise exception 'PREPAGO_DURANTE % %',n,r;end if;
 end loop;
 -- Sólo cuando termina la cobertura aparece el nuevo pago completo.
 r:=goxion_motor.cotizar_calendario_prepago_v1(inicio,3,9900,1,date '2027-03-07',true);
 if r->>'estado'<>'renovacion_pendiente' or (r->>'exigible_hoy_centavos')::int<>9900
 or r->>'fin_cobertura_al_liquidar_proximo'<>'2027-06-07' then raise exception 'PREPAGO_RENOVACION %',r;end if;
 r:=goxion_motor.cotizar_calendario_prepago_v1(inicio,3,9900,1,date '2027-03-08',true);
 if r->>'estado'<>'renovacion_vencida' or (r->>'exigible_hoy_centavos')::int<>9900 then raise exception 'PREPAGO_VENCIDA %',r;end if;
 r:=goxion_motor.cotizar_calendario_prepago_v1(inicio,3,9900,2,date '2027-03-07',true);
 if r->>'cobertura_pagada_hasta'<>'2027-06-07' or (r->>'exigible_hoy_centavos')::int<>0 then raise exception 'PREPAGO_RENOVADA %',r;end if;
 -- Paquetes de 2, 3, 4 y más meses, precio total sin dividir (incluye 2x1).
 for n in 2..12 loop
   r:=goxion_motor.cotizar_calendario_prepago_v1(date '2027-01-31',n,4500,1,date '2027-02-01',true);
   if (r->>'cobertura_pagada_hasta')::date<>(date '2027-01-31'+make_interval(months=>n))::date
   or (r->>'importe_proximo_centavos')::int<>4500 or (r->>'exigible_hoy_centavos')::int<>0 then raise exception 'PREPAGO_DURACION % %',n,r;end if;
 end loop;
 -- Ancla original, no arrastrar el día 28 de febrero o 30 del mes corto.
 r:=goxion_motor.cotizar_calendario_prepago_v1(date '2027-01-31',1,4500,2,date '2027-03-01',true);
 if r->>'proximo_cobro'<>'2027-03-31' then raise exception 'PREPAGO_ANCLA %',r;end if;
 -- Dos contrataciones pueden tener fechas distintas; no comparten cobertura.
 r:=goxion_motor.cotizar_calendario_prepago_v1(date '2026-12-09',3,9900,1,date '2027-03-07',true);
 if r->>'proximo_cobro'<>'2027-03-09' or (r->>'exigible_hoy_centavos')::int<>0 then raise exception 'PREPAGO_INDEPENDIENTE %',r;end if;
 r:=goxion_motor.cotizar_calendario_prepago_v1(inicio,3,9900,1,date '2027-03-07',false);
 if r->>'proximo_cobro' is not null or (r->>'exigible_hoy_centavos')::int<>0 then raise exception 'PREPAGO_SIN_RENOVACION %',r;end if;
 begin
   perform goxion_motor.cotizar_calendario_prepago_v1(inicio,0,9900,1,inicio,true);
   raise exception 'PREPAGO_ACEPTO_CERO';
 exception when others then if SQLERRM<>'PREPAGO_DATOS_INVALIDOS' then raise;end if;end;
end $prueba$;
