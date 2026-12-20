-- Ejecutar EXCLUSIVAMENTE en GOXION B2 F3 Aceptacion Aislada (nsvybyvvdpdgbgtvydfb).
-- Tres escenarios independientes; ejecutar cada bloque por separado. Fecha de fixture: 19/12/2026.
-- No ejecutar sobre producción. Todos los movimientos se revierten en una subtransacción.

-- ESCENARIO 1 (ejecutar por separado)
create temporary table gx_benef_qa_result (resultado jsonb) on commit drop;
do $qa$
declare
 cid uuid:=gen_random_uuid(); ca uuid:=gen_random_uuid(); cb uuid:=gen_random_uuid(); g uuid:=gen_random_uuid();
 a uuid; b uuid; benef uuid; p date:=date '2026-12-01'; hoy date:=(now() at time zone 'America/Merida')::date;
 f jsonb; z jsonb; r jsonb; op1 uuid:=gen_random_uuid(); op2 uuid:=gen_random_uuid();
 c1 record; c2 record; result jsonb; remain bigint; m numeric; n int; st text; check_total bigint;
begin
 if not exists(select 1 from public.servicios where id='73153fff-3c21-474a-8d77-5cd578128ae3' and nombre='B2-F3 TEST A (SIN CLIENTES)') or not exists(select 1 from public.servicios where id='5283c4de-dbb4-4062-a813-ed3b51cd094f' and nombre='B2-F3 TEST B (SIN CLIENTES)') then raise exception 'QA_ENTORNO_NO_IDENTIFICADO';end if;
 if hoy<>date '2026-12-19' then raise exception 'QA_FECHA_CAMBIO'; end if;
 begin
  insert into public.clientes(id,clave,folio,nombre,dia_pago,estado,pagos_puntuales,periodo_pendiente,promo_nuevo_elegible)
  values(cid,'QA-BENEF-B2-'||cid,'QA-BENEF-B2-'||cid,'QA-BENEF-B2-'||cid,25,'pendiente',10,p,false);
  insert into public.cliente_servicios(id,cliente_id,servicio_id,nombre,monto,activo)
   select ca,cid,id,nombre,precio,true from public.servicios where id='73153fff-3c21-474a-8d77-5cd578128ae3';
  insert into public.cliente_servicios(id,cliente_id,servicio_id,nombre,monto,activo)
   select cb,cid,id,nombre,precio,true from public.servicios where id='5283c4de-dbb4-4062-a813-ed3b51cd094f';
  select id into strict a from public.cliente_accesos where cliente_servicio_id=ca and activo;
  select id into strict b from public.cliente_accesos where cliente_servicio_id=cb and activo;
  insert into public.goxion_calendario_accesos(cliente_acceso_id,cliente_servicio_id,cliente_id,cobertura_hasta,dia_corte,precio_centavos,estado,verificado_en)
  values (a,ca,cid,p+3+18,22,4900,'verificado',now()),(b,cb,cid,p+26,27,4500,'verificado',now())
  on conflict(cliente_acceso_id) do update set cobertura_hasta=excluded.cobertura_hasta,dia_corte=excluded.dia_corte,precio_centavos=excluded.precio_centavos,estado='verificado',verificado_en=now();
  insert into public.gamificacion(id,cliente_id,descuento,cupon_reclamado,cupon_reclamado_ciclo,cupon_reclamado_at)
  values(g,cid,10,true,1,now()) on conflict(cliente_id) do update set descuento=10,cupon_reclamado=true,cupon_reclamado_ciclo=1,cupon_reclamado_at=now();
  select id into strict benef from public.beneficios_programados where cliente_id=cid and origen='misiones';
  f:=public.goxion_estado_financiero(cid,hoy);
  if (f->>'subtotal')::numeric<>94 or (f->'descuentos'->>'lealtad')::numeric<>6 or (f->'descuentos'->>'programados')::numeric<>9.4 or (f->>'total_actual')::numeric<>78.6 then raise exception 'QA_COTIZACION_INICIAL: %',jsonb_build_object('subtotal',f->'subtotal','descuentos',f->'descuentos','total',f->'total_actual','codigo',f->'codigo');end if;
  z:=public.goxion_b2_guardar_atribuciones(cid,p,jsonb_build_array(
  jsonb_build_object('fuente','programado','referencia_id',benef,'cliente_acceso_id',a,'monto_centavos',490,'justificacion','QA proporcional 10%'),
  jsonb_build_object('fuente','programado','referencia_id',benef,'cliente_acceso_id',b,'monto_centavos',450,'justificacion','QA proporcional 10%')),'QA beneficios aislados');
  r:=public.goxion_b2_activar_cliente(cid,p,true,'QA beneficios aislados');
  select * into strict c1 from public.goxion_b2_cargos where cliente_id=cid and periodo=p and cliente_acceso_id=a;
  select * into strict c2 from public.goxion_b2_cargos where cliente_id=cid and periodo=p and cliente_acceso_id=b;
  if c1.principal_pendiente_centavos+c2.principal_pendiente_centavos<>7860 or c1.descuento_comercial_centavos<>490 or c2.descuento_comercial_centavos<>450 or c1.descuento_original_centavos+c2.descuento_original_centavos<>600 then raise exception 'QA_REPARTO_INICIAL';end if;
  r:=public.goxion_b2_aprobar_abono(cid,c1.id,c1.principal_pendiente_centavos,c1.principal_pendiente_centavos,op1,'QA pago 1');
  if r->>'ok' is distinct from 'true' then raise exception 'QA_PRIMER_PAGO %',r;end if;
  if (select principal_pendiente_centavos from public.goxion_b2_cargos where id=c2.id)<>c2.principal_pendiente_centavos or (select descuento_comercial_centavos from public.goxion_b2_cargos where id=c2.id)<>450 or not (select activo from public.beneficios_programados where id=benef) or exists(select 1 from public.beneficio_aplicaciones where beneficio_id=benef and estado='consumido') then raise exception 'QA_BENEFICIO_CONSUMIDO_PREMATURO';end if;
  r:=public.goxion_b2_aprobar_abono(cid,c1.id,c1.principal_pendiente_centavos,c1.principal_pendiente_centavos,op1,'QA pago 1');
  if r->>'repetida' is distinct from 'true' then raise exception 'QA_REPLAY_1';end if;
  f:=public.goxion_hibrido_contrato_unico_v1(cid,hoy);
  remain:=(f->>'total_pendiente_centavos')::bigint;
  select coalesce(sum((x->>'total_centavos')::bigint),0) into check_total from jsonb_array_elements(public.goxion_b2_cotizar_ciclo(cid,p,hoy)->'cargos') x where x->>'pagado'='false';
  if remain is distinct from c2.principal_pendiente_centavos::bigint or check_total is distinct from remain then raise exception 'QA_PARIDAD % %',remain,check_total;end if;
  select (x->>'total_pendiente_centavos')::bigint into check_total from jsonb_array_elements(public.goxion_hibrido_admin_estados_v1(hoy)->'estados') x where x->>'cliente_id'=cid::text;
  if check_total is distinct from remain then raise exception 'QA_PARIDAD_ADMIN % %',check_total,remain;end if;
  r:=public.goxion_b2_aprobar_abono(cid,c2.id,c2.principal_pendiente_centavos,c2.principal_pendiente_centavos,op2,'QA pago 2');
  if r->>'ok' is distinct from 'true' then raise exception 'QA_SEGUNDO_PAGO %',r;end if;
  select count(*),sum(monto_aplicado) into n,m from public.beneficio_aplicaciones where beneficio_id=benef and periodo=p and estado='consumido';
  if n<>1 or m<>9.4 or (select activo from public.beneficios_programados where id=benef) or (select periodos_consumidos from public.beneficios_programados where id=benef)<>1 then raise exception 'QA_CONSUMO_FINAL % %',n,m;end if;
  r:=public.goxion_b2_aprobar_abono(cid,c2.id,c2.principal_pendiente_centavos,c2.principal_pendiente_centavos,op2,'QA pago 2');
  if r->>'repetida' is distinct from 'true' then raise exception 'QA_REPLAY_2';end if;
  select count(*),sum(monto) into n,m from public.pagos where cliente_id=cid and estado='pagado' and public.goxion_periodo_pago_canonico(periodo)=p;
  if n<>1 or m<>78.6 then raise exception 'QA_RECIBO % %',n,m;end if;
  if (select count(*) from public.beneficio_aplicaciones where beneficio_id=benef and estado='consumido')<>1 then raise exception 'QA_CUPON_DUPLICADO';end if;
  result:=jsonb_build_object('ok',true,'subtotal',94,'lealtad',6,'mision',9.4,'total',78.6,'primero',c1.principal_pendiente_centavos,'segundo',c2.principal_pendiente_centavos,'paridad',true,'recibo_unico',true,'reintentos',true,'consumo_unico',true);
  raise exception 'QA_ROLLBACK' using errcode='GX901';
 exception when sqlstate 'GX901' then if sqlerrm<>'QA_ROLLBACK' then raise;end if;
 end;
 if exists(select 1 from public.clientes where id=cid) or exists(select 1 from public.pagos where cliente_id=cid) or exists(select 1 from public.beneficio_aplicaciones where cliente_id=cid) then raise exception 'QA_NO_REVERTIDO';end if;
 insert into gx_benef_qa_result values(result||jsonb_build_object('rollback',true));
end $qa$;
select resultado from gx_benef_qa_result;

-- ESCENARIO 2 (ejecutar por separado)
create temporary table gx_benef_qa_result (resultado jsonb) on commit drop;
do $qa$
declare
 cid uuid:=gen_random_uuid(); ca uuid:=gen_random_uuid(); cb uuid:=gen_random_uuid(); g uuid:=gen_random_uuid();
 a uuid; b uuid; benef uuid; p date:=date '2026-12-01'; hoy date:=(now() at time zone 'America/Merida')::date;
 f jsonb; z jsonb; r jsonb; op1 uuid:=gen_random_uuid(); op2 uuid:=gen_random_uuid();
 c1 record; c2 record; result jsonb; remain bigint; m numeric; n int; st text; check_total bigint;
begin
 if not exists(select 1 from public.servicios where id='73153fff-3c21-474a-8d77-5cd578128ae3' and nombre='B2-F3 TEST A (SIN CLIENTES)') or not exists(select 1 from public.servicios where id='5283c4de-dbb4-4062-a813-ed3b51cd094f' and nombre='B2-F3 TEST B (SIN CLIENTES)') then raise exception 'QA_ENTORNO_NO_IDENTIFICADO';end if;
 if hoy<>date '2026-12-19' then raise exception 'QA_FECHA_CAMBIO'; end if;
 begin
  insert into public.clientes(id,clave,folio,nombre,dia_pago,estado,pagos_puntuales,periodo_pendiente,promo_nuevo_elegible)
  values(cid,'QA-BENEF-B2-'||cid,'QA-BENEF-B2-'||cid,'QA-BENEF-B2-'||cid,25,'pendiente',10,p,false);
  insert into public.cliente_servicios(id,cliente_id,servicio_id,nombre,monto,activo)
   select ca,cid,id,nombre,precio,true from public.servicios where id='73153fff-3c21-474a-8d77-5cd578128ae3';
  insert into public.cliente_servicios(id,cliente_id,servicio_id,nombre,monto,activo)
   select cb,cid,id,nombre,precio,true from public.servicios where id='5283c4de-dbb4-4062-a813-ed3b51cd094f';
  select id into strict a from public.cliente_accesos where cliente_servicio_id=ca and activo;
  select id into strict b from public.cliente_accesos where cliente_servicio_id=cb and activo;
  insert into public.goxion_calendario_accesos(cliente_acceso_id,cliente_servicio_id,cliente_id,cobertura_hasta,dia_corte,precio_centavos,estado,verificado_en)
  values (a,ca,cid,p+3+18,22,4900,'verificado',now()),(b,cb,cid,p+26,27,4500,'verificado',now())
  on conflict(cliente_acceso_id) do update set cobertura_hasta=excluded.cobertura_hasta,dia_corte=excluded.dia_corte,precio_centavos=excluded.precio_centavos,estado='verificado',verificado_en=now();
  r:=public.goxion_b2_activar_cliente(cid,p,true,'QA beneficios aislados');
  select * into strict c1 from public.goxion_b2_cargos where cliente_id=cid and periodo=p and cliente_acceso_id=a;
  select * into strict c2 from public.goxion_b2_cargos where cliente_id=cid and periodo=p and cliente_acceso_id=b;
  if c1.principal_pendiente_centavos+c2.principal_pendiente_centavos<>8800 then raise exception 'QA_BASE_SIN_CUPON';end if;
  insert into public.gamificacion(id,cliente_id,descuento,cupon_reclamado,cupon_reclamado_ciclo,cupon_reclamado_at)
  values(g,cid,10,true,1,now()) on conflict(cliente_id) do update set descuento=10,cupon_reclamado=true,cupon_reclamado_ciclo=1,cupon_reclamado_at=now();
  select id into strict benef from public.beneficios_programados where cliente_id=cid and origen='misiones';
  z:=public.goxion_b2_validar_atribuciones(cid,p);
  f:=public.goxion_hibrido_contrato_unico_v1(cid,hoy);
  result:=jsonb_build_object('cupon_periodo',(select periodo_inicio from public.beneficios_programados where id=benef),'atribucion_conciliada',z->'conciliado','estado_publicable',f->'publicable','estado_codigo',f->'codigo','saldo_cotizado',f->'total_pendiente_centavos','saldo_cargos',c1.principal_pendiente_centavos+c2.principal_pendiente_centavos);
  begin
   r:=public.goxion_b2_aprobar_abono(cid,c1.id,c1.principal_pendiente_centavos,c1.principal_pendiente_centavos,op1,'QA pago despues cupon');
   result:=result||jsonb_build_object('pago_aceptado',r->'ok');
  exception when others then result:=result||jsonb_build_object('pago_aceptado',false,'error_pago',sqlerrm);end;
  raise exception 'QA_ROLLBACK' using errcode='GX901';
 exception when sqlstate 'GX901' then if sqlerrm<>'QA_ROLLBACK' then raise;end if;
 end;
 if exists(select 1 from public.clientes where id=cid) or exists(select 1 from public.pagos where cliente_id=cid) or exists(select 1 from public.beneficio_aplicaciones where cliente_id=cid) then raise exception 'QA_NO_REVERTIDO';end if;
 insert into gx_benef_qa_result values(result||jsonb_build_object('rollback',true));
end $qa$;
select resultado from gx_benef_qa_result;

-- ESCENARIO 3 (ejecutar por separado)
create temporary table gx_benef_qa_result (resultado jsonb) on commit drop;
do $qa$
declare
 cid uuid:=gen_random_uuid(); ca uuid:=gen_random_uuid(); cb uuid:=gen_random_uuid(); g uuid:=gen_random_uuid();
 a uuid; b uuid; benef uuid; p date:=date '2026-12-01'; hoy date:=(now() at time zone 'America/Merida')::date;
 f jsonb; z jsonb; r jsonb; op1 uuid:=gen_random_uuid(); op2 uuid:=gen_random_uuid();
 c1 record; c2 record; result jsonb; remain bigint; m numeric; n int; st text; check_total bigint;
begin
 if not exists(select 1 from public.servicios where id='73153fff-3c21-474a-8d77-5cd578128ae3' and nombre='B2-F3 TEST A (SIN CLIENTES)') or not exists(select 1 from public.servicios where id='5283c4de-dbb4-4062-a813-ed3b51cd094f' and nombre='B2-F3 TEST B (SIN CLIENTES)') then raise exception 'QA_ENTORNO_NO_IDENTIFICADO';end if;
 if hoy<>date '2026-12-19' then raise exception 'QA_FECHA_CAMBIO'; end if;
 begin
  insert into public.clientes(id,clave,folio,nombre,dia_pago,estado,pagos_puntuales,periodo_pendiente,promo_nuevo_elegible)
  values(cid,'QA-BENEF-B2-'||cid,'QA-BENEF-B2-'||cid,'QA-BENEF-B2-'||cid,25,'pendiente',10,p,false);
  insert into public.cliente_servicios(id,cliente_id,servicio_id,nombre,monto,activo)
   select ca,cid,id,nombre,precio,true from public.servicios where id='73153fff-3c21-474a-8d77-5cd578128ae3';
  insert into public.cliente_servicios(id,cliente_id,servicio_id,nombre,monto,activo)
   select cb,cid,id,nombre,precio,true from public.servicios where id='5283c4de-dbb4-4062-a813-ed3b51cd094f';
  select id into strict a from public.cliente_accesos where cliente_servicio_id=ca and activo;
  select id into strict b from public.cliente_accesos where cliente_servicio_id=cb and activo;
  insert into public.goxion_calendario_accesos(cliente_acceso_id,cliente_servicio_id,cliente_id,cobertura_hasta,dia_corte,precio_centavos,estado,verificado_en)
  values (a,ca,cid,p+3+18,22,4900,'verificado',now()),(b,cb,cid,p+26,27,4500,'verificado',now())
  on conflict(cliente_acceso_id) do update set cobertura_hasta=excluded.cobertura_hasta,dia_corte=excluded.dia_corte,precio_centavos=excluded.precio_centavos,estado='verificado',verificado_en=now();
  r:=public.goxion_b2_activar_cliente(cid,p,true,'QA beneficios aislados');
  select * into strict c1 from public.goxion_b2_cargos where cliente_id=cid and periodo=p and cliente_acceso_id=a;
  select * into strict c2 from public.goxion_b2_cargos where cliente_id=cid and periodo=p and cliente_acceso_id=b;
  if c1.principal_pendiente_centavos+c2.principal_pendiente_centavos<>8800 then raise exception 'QA_BASE_SIN_CUPON';end if;
  r:=public.goxion_b2_aprobar_abono(cid,c1.id,c1.principal_pendiente_centavos,c1.principal_pendiente_centavos,op1,'QA primer pago sin cupon');
  if r->>'ok' is distinct from 'true' then raise exception 'QA_PRIMER_PAGO';end if;
  insert into public.gamificacion(id,cliente_id,descuento,cupon_reclamado,cupon_reclamado_ciclo,cupon_reclamado_at)
  values(g,cid,10,true,1,now()) on conflict(cliente_id) do update set descuento=10,cupon_reclamado=true,cupon_reclamado_ciclo=1,cupon_reclamado_at=now();
  select id into strict benef from public.beneficios_programados where cliente_id=cid and origen='misiones';
  z:=public.goxion_b2_validar_atribuciones(cid,p);
  f:=public.goxion_hibrido_contrato_unico_v1(cid,hoy);
  result:=jsonb_build_object('cupon_periodo',(select periodo_inicio from public.beneficios_programados where id=benef),'atribucion_conciliada',z->'conciliado','estado_publicable',f->'publicable','estado_codigo',f->'codigo','saldo_cotizado',f->'total_pendiente_centavos','saldo_cargos',(select sum(principal_pendiente_centavos) from public.goxion_b2_cargos where cliente_id=cid and periodo=p));
  begin
   r:=public.goxion_b2_aprobar_abono(cid,c2.id,c2.principal_pendiente_centavos,c2.principal_pendiente_centavos,op2,'QA segundo pago despues cupon');
   result:=result||jsonb_build_object('pago_aceptado',r->'ok');
  exception when others then result:=result||jsonb_build_object('pago_aceptado',false,'error_pago',sqlerrm);end;
  raise exception 'QA_ROLLBACK' using errcode='GX901';
 exception when sqlstate 'GX901' then if sqlerrm<>'QA_ROLLBACK' then raise;end if;
 end;
 if exists(select 1 from public.clientes where id=cid) or exists(select 1 from public.pagos where cliente_id=cid) or exists(select 1 from public.beneficio_aplicaciones where cliente_id=cid) then raise exception 'QA_NO_REVERTIDO';end if;
 insert into gx_benef_qa_result values(result||jsonb_build_object('rollback',true));
end $qa$;
select resultado from gx_benef_qa_result;
