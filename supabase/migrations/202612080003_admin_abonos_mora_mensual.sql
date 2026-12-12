-- A2a. Keep known monthly principal/late fee components on the existing partial
-- payment row. Null denotes legacy attribution not provable from the ledger.
-- No new cash writer, historical backfill, or change to effective approved receipts.
alter table public.pagos_parciales
 add column if not exists principal_restante_centavos bigint,
 add column if not exists mora_restante_centavos bigint,
 add column if not exists mora_generada_centavos bigint;
alter table public.pagos_parciales add constraint pagos_parciales_componentes_v1_check
 check (
  (principal_restante_centavos is null and mora_restante_centavos is null and mora_generada_centavos is null)
  or (principal_restante_centavos is not null and mora_restante_centavos is not null and mora_generada_centavos is not null
   and principal_restante_centavos>=0 and mora_restante_centavos>=0
   and mora_generada_centavos>=mora_restante_centavos
   and principal_restante_centavos+mora_restante_centavos=round(saldo_restante*100)::bigint)
 );

-- Guard each private implementation fingerprint. Existing historical rows and
-- unclassified legacy partials keep the prior calculation.
do $patch$
declare src text;
begin
 select string_agg(btrim(x),E'\n' order by ord) into src
 from regexp_split_to_table(rtrim(pg_get_functiondef('public.goxion_estado_cuenta_core_v1(uuid,date)'::regprocedure),E'\n'),E'\n') with ordinality t(x,ord);
 if md5(src)<>'9f36a7783f547fa079a9a72ad1a3177b' then raise exception 'FIN_CORE_MENSUAL_FUENTE_DISTINTA';end if;
 src:=replace(src,'v_partial_mora_days int := 0;',$new$v_partial_mora_days int := 0;
v_partial_principal_centavos bigint;
v_partial_mora_centavos bigint;
v_partial_generada_centavos bigint;$new$);
 src:=replace(src,$old$select pp.id,pp.fecha_pago,pp.monto_pagado,pp.saldo_restante
into v_partial_id,v_partial_date,v_partial_amount,v_partial_balance$old$,$new$select pp.id,pp.fecha_pago,pp.monto_pagado,pp.saldo_restante,
pp.principal_restante_centavos,pp.mora_restante_centavos,pp.mora_generada_centavos
into v_partial_id,v_partial_date,v_partial_amount,v_partial_balance,
v_partial_principal_centavos,v_partial_mora_centavos,v_partial_generada_centavos$new$);
 src:=replace(src,$old$v_mora_base:=v_faltante;
v_mora:=round(v_mora_base*v_mora_pct);$old$,$new$if v_partial_principal_centavos is not null then
-- On a classified partial, don't compound late fees on late fees or reset the 50% cap.
v_mora_base:=v_partial_principal_centavos::numeric/100;
v_mora:=least(round(v_mora_base*v_mora_pct),
greatest(0,round(v_subtotal*0.50)-v_partial_generada_centavos::numeric/100));
if v_mora_base=0 then v_mora_pct:=0;else v_mora_pct:=v_mora/v_mora_base;end if;
else
v_mora_base:=v_faltante;
v_mora:=round(v_mora_base*v_mora_pct);
end if;$new$);
 src:=replace(src,$old$'cargos',jsonb_build_object('mora',v_mora,$old$,$new$'cargos',jsonb_build_object('mora',v_mora,
'mora_pendiente_previa_centavos',v_partial_mora_centavos,
'mora_generada_previa_centavos',v_partial_generada_centavos,
'mora_componentes_conocidos',case when v_partial_id is not null then v_partial_principal_centavos is not null else not v_pago_incompleto end,$new$);
 if position('v_partial_principal_centavos::numeric/100' in src)=0 or position('mora_componentes_conocidos' in src)=0 then raise exception 'FIN_CORE_DELTA_INVALIDO';end if;
 execute src;
end $patch$;

do $patch$
declare src text;
begin
 select string_agg(btrim(x),E'\n' order by ord) into src
 from regexp_split_to_table(rtrim(pg_get_functiondef('goxion_motor.cotizar_obligaciones_periodo_v1(uuid,date,date)'::regprocedure),E'\n'),E'\n') with ordinality t(x,ord);
 if md5(src)<>'35b3d73522cc3160bb63c94c1ab5750e' then raise exception 'FIN_COTIZADOR_FUENTE_DISTINTA';end if;
 src:=replace(src,'v_mora bigint;',$new$v_mora bigint;
v_mora_generada bigint;
v_componentes_conocidos boolean;$new$);
 src:=replace(src,$old$v_saldo:=round((v_mensual->>'total_actual')::numeric*100)::bigint;$old$,$new$v_saldo:=round((v_mensual->>'total_actual')::numeric*100)::bigint;
v_componentes_conocidos:=coalesce((v_mensual->'cargos'->>'mora_componentes_conocidos')::boolean,false);
v_mora_generada:=v_mora+coalesce((v_mensual->'cargos'->>'mora_generada_previa_centavos')::bigint,0);
v_mora:=least(v_saldo,v_mora+coalesce((v_mensual->'cargos'->>'mora_pendiente_previa_centavos')::bigint,0));$new$);
 src:=replace(src,$old$'mora_centavos',v_mora,
'saldo_pendiente_centavos',v_saldo$old$,$new$'mora_centavos',v_mora,
'mora_generada_centavos',v_mora_generada,'mora_componentes_conocidos',v_componentes_conocidos,
'saldo_pendiente_centavos',v_saldo$new$);
 if position('mora_generada_previa_centavos' in src)=0 or position('v_componentes_conocidos' in src)=0 then raise exception 'FIN_COTIZADOR_DELTA_INVALIDO';end if;
 execute src;
end $patch$;

do $patch$
declare src text;
begin
 select string_agg(btrim(x),E'\n' order by ord) into src
 from regexp_split_to_table(rtrim(pg_get_functiondef('goxion_motor.aprobar_con_efectos_v1(uuid,date,text,uuid,uuid,bigint,bigint,date,boolean,text,text)'::regprocedure),E'\n'),E'\n') with ordinality t(x,ord);
 if md5(src)<>'7e87c30f99693d078b1f8b2d408cda94' then raise exception 'FIN_ESCRITOR_FUENTE_DISTINTA';end if;
 src:=replace(src,'v_saldo_restante bigint;',$new$v_saldo_restante bigint;
v_mora_mensual bigint;
v_mora_pago_mensual bigint;
v_mora_restante_mensual bigint;
v_principal_restante_mensual bigint;
v_mora_generada_mensual bigint;$new$);
 src:=replace(src,$old$v_saldo_restante:=v_saldo_pre-p_monto_centavos;
if v_es_final then$old$,$new$v_saldo_restante:=v_saldo_pre-p_monto_centavos;
if v_obligacion_cotizada->>'mora_componentes_conocidos'='true' then
v_mora_mensual:=(v_obligacion_cotizada->>'mora_centavos')::bigint;
v_mora_generada_mensual:=(v_obligacion_cotizada->>'mora_generada_centavos')::bigint;
v_mora_pago_mensual:=greatest(0,p_monto_centavos-(v_saldo_pre-v_mora_mensual));
v_mora_restante_mensual:=v_mora_mensual-v_mora_pago_mensual;
v_principal_restante_mensual:=greatest(0,v_saldo_pre-v_mora_mensual-p_monto_centavos);
end if;
if v_es_final then$new$);
 src:=replace(src,$old$monto_pagado,saldo_anterior,saldo_restante,notas,activo,estado,operation_id)
values(p_cliente_id,p_periodo,v_fecha,p_monto_centavos::numeric/100,
v_saldo_pre::numeric/100,v_saldo_restante::numeric/100,
v_nota_parcial,true,'pendiente',p_operation_id);$old$,$new$monto_pagado,saldo_anterior,saldo_restante,notas,activo,estado,operation_id,
principal_restante_centavos,mora_restante_centavos,mora_generada_centavos)
values(p_cliente_id,p_periodo,case when p_actor='admin:pago-externo-v1'
and coalesce(current_setting('goxion.pago_externo_atestacion',true),'')=p_cliente_id::text||'|'||p_periodo::text||'|'||p_fecha_snapshot::text
then p_fecha_snapshot else v_fecha end,p_monto_centavos::numeric/100,
v_saldo_pre::numeric/100,v_saldo_restante::numeric/100,
v_nota_parcial,true,'pendiente',p_operation_id,v_principal_restante_mensual,v_mora_restante_mensual,v_mora_generada_mensual);$new$);
 src:=replace(src,$old$raise exception 'MOTOR_V1_ABONO_MENSUAL_DESCUADRADO';
end if;
end if;
select count(*) into v_recibos$old$,$new$raise exception 'MOTOR_V1_ABONO_MENSUAL_DESCUADRADO';
end if;
end if;
v_origen:=v_origen||jsonb_build_object('mora_aplicada_centavos',v_mora_pago_mensual,
'principal_aplicado_centavos',case when v_mora_pago_mensual is null then null else p_monto_centavos-v_mora_pago_mensual end,
'mora_restante_centavos',v_mora_restante_mensual,'principal_restante_centavos',v_principal_restante_mensual);
select count(*) into v_recibos$new$);
 if position('v_mora_pago_mensual:=greatest' in src)=0 or position('v_nota_parcial,true,''pendiente'',p_operation_id,v_principal_restante_mensual' in src)=0
 or position('''mora_aplicada_centavos'',v_mora_pago_mensual' in src)=0 then raise exception 'FIN_ESCRITOR_DELTA_INVALIDO';end if;
 execute src;
end $patch$;

-- Expand the previous candidate's monthly partial capability only when the
-- components are known. Preserve the old full-payment fallback for legacy data.
do $patch$
declare src text; antes text; despues text;
begin
 select pg_get_functiondef('public.goxion_admin_cotizar_pago_externo_seleccion_v1(uuid,date,date)'::regprocedure) into src;
 antes:='item->>''origen_tipo''=''acceso'' or (item->>''mora_centavos'')::bigint=0';
 despues:=antes||' or item->>''mora_componentes_conocidos''=''true''';
 if (length(src)-length(replace(src,antes,'')))<>length(antes) then raise exception 'FIN_CAPACIDAD_FUENTE_DISTINTA';end if;
 execute replace(src,antes,despues);
 select pg_get_functiondef('public.goxion_admin_pago_externo_seleccion_v1(uuid,date,date,text,uuid,boolean,jsonb)'::regprocedure) into src;
 antes:='case when item->>''origen_tipo''=''acceso'' then (r->''acreditacion_original''->>''mora_aplicada_centavos'')::bigint';
 despues:='case when item->>''origen_tipo''=''acceso'' or item->>''mora_componentes_conocidos''=''true'' then (r->''acreditacion_original''->>''mora_aplicada_centavos'')::bigint';
 if (length(src)-length(replace(src,antes,'')))<>length(antes) then raise exception 'FIN_ACREDITACION_FUENTE_DISTINTA';end if;
 execute replace(src,antes,despues);
end $patch$;
