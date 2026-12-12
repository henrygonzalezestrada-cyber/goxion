-- Una captura mixta liquida el acceso B2 y el paquete. Un abono B2 anterior conserva su recibo.
do $qa$
declare
 cid uuid:=gen_random_uuid(); sid uuid; oferta uuid; alta uuid; contrato uuid; acceso uuid; ciclo uuid; cargo uuid;
 clave uuid:=gen_random_uuid(); hoy date:=(now() at time zone 'America/Mexico_City')::date;
 mes date:=date_trunc('month',hoy)::date; cat jsonb; doc jsonb; corte jsonb;
begin
 insert into public.clientes(id,clave,folio,nombre,dia_pago,estado,periodo_pendiente,pagos_puntuales)
 values(cid,'QAD'||substr(cid::text,1,8),'QAD'||substr(cid::text,10,4),'QA recibo B2 paquete',extract(day from hoy)::int,'pendiente',mes,0);
 insert into public.servicios(nombre,precio,costo,cuentas,limite,tipo_producto,modo_acceso,activo)
 values('QA recibo B2 '||cid,100,0,5,5,'individual','invitacion',true) returning id into sid;
 insert into public.cliente_servicios(cliente_id,servicio_id,nombre,monto,activo) values(cid,sid,'Acceso de prueba',100,true) returning id into contrato;
 select id into strict acceso from public.cliente_accesos where cliente_servicio_id=contrato and activo;
 insert into public.goxion_calendario_accesos(cliente_acceso_id,cliente_servicio_id,cliente_id,cobertura_hasta,dia_corte,precio_centavos,estado,verificado_en,actualizado_por,revision)
 values(acceso,contrato,cid,hoy,extract(day from hoy)::int,10000,'verificado',now(),'qa:fixture',1);
 insert into public.goxion_b2_regimen_cliente(cliente_id,activo,periodo_inicio,autorizado_por) values(cid,true,mes,'admin:qa');
 insert into public.goxion_b2_ciclos(cliente_id,periodo,nivel_lealtad,porcentaje_lealtad,racha_inicio,lealtad_perdida,fuentes_fecha_snapshot)
 values(cid,mes,0,0,0,false,mes) returning id into ciclo;
 insert into public.goxion_b2_cargos(ciclo_id,cliente_id,cliente_servicio_id,cliente_acceso_id,periodo,fecha_vencimiento,calendario_revision,base_centavos,descuento_original_centavos,descuento_vigente_centavos,principal_pendiente_centavos,mora_calculada_hasta,liquidado)
 values(ciclo,cid,contrato,acceso,mes,hoy,1,10000,0,0,10000,hoy,false) returning id into cargo;
 insert into public.promociones_catalogo(servicio_id,nombre,precio_promocional,duracion_periodos,inicio,fin,activa,publicada,adquisicion_habilitada,mecanica,audiencia)
 values(sid,'QA paquete documental',99,3,now()-interval '2 days',now()+interval '10 days',true,true,true,'precio_fijo','todos') returning id into oferta;
 insert into public.promocion_items(promocion_id,servicio_id,rol) values(oferta,sid,'principal');
 alta:=(public.goxion_admin_adquirir_prepago_v1(cid,oferta,hoy,gen_random_uuid(),1)->>'adquisicion_id')::uuid;
 perform public.goxion_admin_pago_externo_seleccion_v1(cid,mes,hoy,'QA abono independiente',gen_random_uuid(),true,
   jsonb_build_array(jsonb_build_object('origen_tipo','acceso','origen_id',cargo,'monto_centavos',1000,'saldo_esperado_centavos',10000)));
 perform public.goxion_admin_pago_externo_seleccion_v1(cid,mes,hoy,'QA liquidación B2 y paquete',clave,true,
   jsonb_build_array(jsonb_build_object('origen_tipo','acceso','origen_id',cargo,'monto_centavos',9000,'saldo_esperado_centavos',9000),
     jsonb_build_object('origen_tipo','prepago','origen_id',alta,'monto_centavos',9900,'saldo_esperado_centavos',9900)));
 cat:=public.goxion_documentos_catalogo_v1(cid);
 if jsonb_array_length(cat->'recibos')<>2 or not exists(select 1 from jsonb_array_elements(cat->'recibos') m where m->>'ref' like 'b2-abono:%' and m->>'centavos'='1000')
   or not (cat->'recibos') @> jsonb_build_array(jsonb_build_object('ref','captura:'||clave,'centavos',18900))
   then raise exception 'QA recibos B2 duplicados %',cat;end if;
 doc:=public.goxion_documentos_preparar_v1(cid,'receipt','captura:'||clave);
 if not (doc#>'{payload,movimiento,partidas}') @> '[{"tipo":"acceso","centavos":9000},{"tipo":"prepago","centavos":9900}]'
   then raise exception 'QA conceptos B2 %',doc;end if;
 corte:=goxion_documentos.corte(cid,mes);
 if corte->>'alcance' is distinct from 'cierre_b2_conciliado' or corte->>'saldo' is distinct from '0'
   then raise exception 'QA cierre ordinario B2 afectado %',corte;end if;
end $qa$;
