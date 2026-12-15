-- Continúa con los dos clientes sintéticos de captura_comun en el mismo savepoint.
do $qa$
declare
 mixto uuid:='ffffffff-ffff-4fff-bfff-ffffffffffff'; puro uuid; clave uuid; referencia text;
 hoy date:=(now() at time zone 'America/Mexico_City')::date; mes date:=date_trunc('month',hoy)::date;
 cat jsonb; doc jsonb; estado jsonb; partidas jsonb; oferta uuid; alta uuid; servicio uuid;
begin
 select id into strict puro from public.clientes where nombre='QA prepago tardío';
 select operation_id into strict clave from public.goxion_admin_pagos_externos_v1 where cliente_id=mixto;
 referencia:='captura:'||clave;
 cat:=public.goxion_documentos_catalogo_v1(mixto);
 if jsonb_array_length(cat->'recibos')<>1 or cat->'recibos'->0->>'ref' is distinct from referencia
   or cat->'recibos'->0->>'centavos' is distinct from '18900' then raise exception 'QA recibo mixto o duplicado %',cat;end if;
 doc:=public.goxion_documentos_preparar_v1(mixto,'receipt',referencia);
 partidas:=doc#>'{payload,movimiento,partidas}';
 if jsonb_array_length(partidas)<>3 or not partidas @> '[{"tipo":"mensual","centavos":5000},{"tipo":"prepago","centavos":9900},{"tipo":"prepago","centavos":4000}]'
   or doc->>'id' is distinct from (public.goxion_documentos_preparar_v1(mixto,'receipt',referencia)->>'id')
   then raise exception 'QA conceptos o folio del pago mixto %',partidas;end if;
 begin
   perform public.goxion_documentos_preparar_v1(puro,'receipt',referencia);
   raise exception 'QA se expuso un recibo de otra cuenta';
 exception when raise_exception then if sqlerrm<>'DOCUMENTO_NO_DISPONIBLE' then raise;end if;end;
 estado:=public.goxion_documentos_preparar_v1(mixto,'statement',mes::text)->'payload';
 if jsonb_array_length(estado->'movimientos')<>1 or estado->'movimientos'->0->>'centavos' is distinct from '18900'
   or estado#>>'{corte,saldo}' is distinct from '5900' or estado#>>'{corte,saldo_paquetes}' is distinct from '5900'
   then raise exception 'QA estado de cuenta mixto %',estado;end if;

 cat:=public.goxion_documentos_catalogo_v1(puro);
 if jsonb_array_length(cat->'recibos')<>2 or not (cat->'recibos') @> jsonb_build_array(
   jsonb_build_object('centavos',4000,'fecha',hoy-1),jsonb_build_object('centavos',5900,'fecha',hoy))
   then raise exception 'QA dos pagos reales de un paquete %',cat;end if;
 for referencia in select value->>'ref' from jsonb_array_elements(cat->'recibos') loop
   doc:=public.goxion_documentos_preparar_v1(puro,'receipt',referencia);
   if doc#>>'{payload,movimiento,partidas,0,tipo}' is distinct from 'prepago'
     or doc#>>'{payload,movimiento,partidas,0,centavos}' is distinct from doc#>>'{payload,movimiento,centavos}'
     then raise exception 'QA recibo de paquete';end if;
 end loop;

 -- Un abono mensual parcial tiene su propio espejo aunque el servicio siga activo.
 select promocion_id into strict oferta from public.promocion_adquisiciones where cliente_id=puro;
 select id into strict servicio from public.servicios where nombre like 'QA captura mensual %';
 insert into public.cliente_servicios(cliente_id,servicio_id,nombre,monto,activo)
 values(puro,servicio,'Mensual para recibo',50,true);
 alta:=(public.goxion_admin_adquirir_prepago_v1(puro,oferta,hoy,gen_random_uuid(),1)->>'adquisicion_id')::uuid;
 clave:=gen_random_uuid();
 perform public.goxion_admin_pago_externo_seleccion_v1(puro,mes,hoy,'QA paquete y abono mensual',clave,true,
   jsonb_build_array(jsonb_build_object('origen_tipo','mensual','origen_id',puro,'monto_centavos',2000,'saldo_esperado_centavos',5000),
     jsonb_build_object('origen_tipo','prepago','origen_id',alta,'monto_centavos',9900,'saldo_esperado_centavos',9900)));
 cat:=public.goxion_documentos_catalogo_v1(puro);
 if jsonb_array_length(cat->'recibos')<>3 or not (cat->'recibos') @> jsonb_build_array(jsonb_build_object('ref','captura:'||clave,'centavos',11900))
   then raise exception 'QA recibo mensual parcial duplicado %',cat;end if;

 -- Un registro dañado no puede acreditar un paquete ni ocultar su abono ordinario comprobable.
 update public.goxion_admin_pagos_externos_v1 set resultado=jsonb_set(resultado,'{operaciones,0,monto_centavos}','1') where operation_id=clave;
 cat:=public.goxion_documentos_catalogo_v1(puro);
 if exists(select 1 from jsonb_array_elements(cat->'recibos') x where x->>'ref'='captura:'||clave)
   or not exists(select 1 from jsonb_array_elements(cat->'recibos') x where x->>'ref' like 'parcial:%' and x->>'centavos'='2000')
   then raise exception 'QA captura sin conciliar %',cat;end if;
end $qa$;
