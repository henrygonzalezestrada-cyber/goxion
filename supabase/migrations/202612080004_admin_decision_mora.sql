-- A2b. An explicit, audited Admin decision changes the late fee ONLY for
-- the selected obligation in the same canonical payment transaction.
-- Natural accrual remains unchanged without a decision.
create or replace function goxion_motor.mora_admin_objetivo_v1(
 p_cliente uuid,p_periodo date,p_fecha date,p_tipo text,p_origen uuid,p_natural bigint)
returns bigint language plpgsql stable set search_path='' as $f$
declare x jsonb;
begin
 if coalesce(current_setting('goxion.pago_externo_atestacion',true),'')
    <>p_cliente::text||'|'||p_periodo::text||'|'||p_fecha::text then return p_natural;end if;
 x:=nullif(current_setting('goxion.mora_admin',true),'')::jsonb;
 if x is null or x->>'origen_tipo' is distinct from p_tipo or x->>'origen_id' is distinct from p_origen::text
 then return p_natural;end if;
 if (x->>'mora_original_centavos')::bigint is distinct from p_natural
 or (x->>'mora_objetivo_centavos')::bigint<0 or x->>'mora_objetivo_centavos' is null
 then raise exception 'FIN_MORA_DESACTUALIZADA';end if;
 return (x->>'mora_objetivo_centavos')::bigint;
end $f$;
revoke all on function goxion_motor.mora_admin_objetivo_v1(uuid,date,date,text,uuid,bigint) from public,anon,authenticated;
grant execute on function goxion_motor.mora_admin_objetivo_v1(uuid,date,date,text,uuid,bigint) to service_role;

-- Quote and writer still share the canonical amount. The context is cleared
-- before a monthly partial is re-quoted; B2 materializes its own natural
-- accrual first, applies the adjustment, then records the real principal/fee.
do $patch$
declare src text;
begin
 select string_agg(btrim(x),E'\n' order by ord) into src
 from regexp_split_to_table(rtrim(pg_get_functiondef('goxion_motor.cotizar_obligaciones_periodo_v1(uuid,date,date)'::regprocedure),E'\n'),E'\n') with ordinality t(x,ord);
 if md5(src)<>'77c0eef13d64cf916dd1d9482e55704e' then raise exception 'FIN_COTIZADOR_MORA_FUENTE_DISTINTA';end if;
 src:=replace(src,'v_componentes_conocidos boolean;',$new$v_componentes_conocidos boolean;
v_mora_natural bigint;v_mora_objetivo bigint;v_mora_maxima bigint;$new$);
 src:=replace(src,$old$v_mora:=least(v_saldo,v_mora+coalesce((v_mensual->'cargos'->>'mora_pendiente_previa_centavos')::bigint,0));$old$,$new$v_mora:=least(v_saldo,v_mora+coalesce((v_mensual->'cargos'->>'mora_pendiente_previa_centavos')::bigint,0));
v_mora_natural:=v_mora;
v_mora_maxima:=v_mora+greatest(0,round(v_base*.50)::bigint-v_mora_generada);
v_mora_objetivo:=goxion_motor.mora_admin_objetivo_v1(p_cliente_id,v_cliente.periodo_pendiente,p_hoy,'mensual',p_cliente_id,v_mora);
if v_mora_objetivo is distinct from v_mora then
if not v_componentes_conocidos or v_mora_objetivo>v_mora_maxima then raise exception 'FIN_MORA_DECISION_INVALIDA';end if;
v_saldo:=v_saldo+v_mora_objetivo-v_mora;
v_mora_generada:=v_mora_generada+greatest(0,v_mora_objetivo-v_mora);
v_mora:=v_mora_objetivo;
end if;$new$);
 src:=replace(src,$old$'mora_generada_centavos',v_mora_generada,'mora_componentes_conocidos',v_componentes_conocidos,$old$,$new$'mora_generada_centavos',v_mora_generada,'mora_componentes_conocidos',v_componentes_conocidos,
'admite_decision_mora',v_componentes_conocidos,'mora_maxima_centavos',v_mora_maxima,$new$);
 src:=replace(src,$old$'mora_centavos',q.mora_efectiva,
'saldo_pendiente_centavos',
q.principal_efectivo+q.mora_efectiva,$old$,$new$'mora_centavos',m.objetivo,
'admite_decision_mora',not q.liquidado,
'mora_maxima_centavos',q.mora_efectiva+greatest(0,round(q.base_centavos*.50)::bigint-(q.mora_generada_centavos+q.mora_efectiva-q.mora_pendiente_centavos)),
'saldo_pendiente_centavos',
q.principal_efectivo+m.objetivo,$new$);
 src:=replace(src,$old$) q;
select count(*)::int,$old$,$new$) q
cross join lateral (select case when q.liquidado then q.mora_efectiva::bigint else
goxion_motor.mora_admin_objetivo_v1(p_cliente_id,v_ciclo.periodo,p_hoy,'acceso',q.id,q.mora_efectiva::bigint) end objetivo) m;
select count(*)::int,$new$);
 if position('cross join lateral (select case when q.liquidado' in src)=0
 or position('v_mora_objetivo:=goxion_motor.mora_admin_objetivo_v1' in src)=0
 or position('''admite_decision_mora'',not q.liquidado' in src)=0 then raise exception 'FIN_COTIZADOR_MORA_DELTA_INVALIDO';end if;
 execute src;
end $patch$;

do $patch$
declare src text;
begin
 select string_agg(btrim(x),E'\n' order by ord) into src
 from regexp_split_to_table(rtrim(pg_get_functiondef('goxion_motor.aprobar_con_efectos_v1(uuid,date,text,uuid,uuid,bigint,bigint,date,boolean,text,text)'::regprocedure),E'\n'),E'\n') with ordinality t(x,ord);
 if md5(src)<>'9ffb100a63f55a29ee4ce06bb4690d08' then raise exception 'FIN_ESCRITOR_MORA_FUENTE_DISTINTA';end if;
 src:=replace(src,$old$-- Recalcular el saldo tras parcial con la MISMA función nueva.
v_cotizacion:=goxion_motor.cotizar_obligaciones_periodo_v1($old$,$new$-- The selected adjustment has now been persisted in the partial components.
-- Do not apply it twice during the post-payment quote.
perform set_config('goxion.mora_admin','',true);
-- Recalcular el saldo tras parcial con la MISMA función nueva.
v_cotizacion:=goxion_motor.cotizar_obligaciones_periodo_v1($new$);
 src:=replace(src,'v_principal_pago int; v_mora_pago int; v_total int;','v_principal_pago int; v_mora_pago int; v_total int; v_mora_objetivo bigint;');
 src:=replace(src,$old$if v_cargo.liquidado then raise exception 'Cargo B2 ya liquidado';end if;
v_total=v_cargo.principal_pendiente_centavos+v_cargo.mora_pendiente_centavos;$old$,$new$if v_cargo.liquidado then raise exception 'Cargo B2 ya liquidado';end if;
v_mora_objetivo:=goxion_motor.mora_admin_objetivo_v1(p_cliente_id,v_ciclo.periodo,v_hoy,'acceso',p_cargo_id,v_cargo.mora_pendiente_centavos);
if v_mora_objetivo is distinct from v_cargo.mora_pendiente_centavos then
if v_mora_objetivo>v_cargo.mora_pendiente_centavos+greatest(0,round(v_cargo.base_centavos*.50)::bigint-v_cargo.mora_generada_centavos) then
raise exception 'FIN_MORA_DECISION_INVALIDA';end if;
update public.goxion_b2_cargos set
mora_generada_centavos=mora_generada_centavos+greatest(0,v_mora_objetivo-mora_pendiente_centavos),
mora_pendiente_centavos=v_mora_objetivo where id=p_cargo_id;
select * into v_cargo from public.goxion_b2_cargos where id=p_cargo_id for update;
end if;
v_total=v_cargo.principal_pendiente_centavos+v_cargo.mora_pendiente_centavos;$new$);
 if position('perform set_config(''goxion.mora_admin'','''',true)' in src)=0
 or position('v_mora_objetivo:=goxion_motor.mora_admin_objetivo_v1' in src)=0 then raise exception 'FIN_ESCRITOR_MORA_DELTA_INVALIDO';end if;
 execute src;
end $patch$;

-- The external-payment wrapper is owned by this candidate. Extend its
-- assignment contract in-place; the original RPC signature and replay
-- payload remain compatible when no adjustment is requested.
do $patch$
declare src text;
begin
 select string_agg(btrim(x),E'\n' order by ord) into src
 from regexp_split_to_table(rtrim(pg_get_functiondef('public.goxion_admin_pago_externo_seleccion_v1(uuid,date,date,text,uuid,boolean,jsonb)'::regprocedure),E'\n'),E'\n') with ordinality t(x,ord);
 if md5(src)<>'61d4e37f75ac0ae5c07ca0d75baaacc4' then raise exception 'FIN_SELECCION_MORA_FUENTE_DISTINTA';end if;
 src:=replace(src,'monto bigint; saldo bigint; total bigint:=0; mora bigint:=0; aplicada bigint; n int;','monto bigint; saldo bigint; total bigint:=0; mora bigint:=0; aplicada bigint; n int; objetivo bigint; v_natural bigint;');
 src:=replace(src,$old$if monto>saldo or saldo>1000000000 then raise exception 'FIN_ASIGNACIONES_INVALIDAS';end if;$old$,$new$if saldo>1000000000 then raise exception 'FIN_ASIGNACIONES_INVALIDAS';end if;
if a ? 'mora_objetivo_centavos' or a ? 'mora_original_centavos' or a ? 'motivo_mora' then
if coalesce(a->>'mora_objetivo_centavos','') !~ '^(0|[1-9][0-9]{0,9})$'
or coalesce(a->>'mora_original_centavos','') !~ '^(0|[1-9][0-9]{0,9})$'
or length(btrim(coalesce(a->>'motivo_mora',''))) not between 3 and 160
or (a->>'mora_objetivo_centavos')::bigint>1000000000
or (a->>'mora_original_centavos')::bigint>saldo
then raise exception 'FIN_MORA_DECISION_INVALIDA';end if;
elsif monto>saldo then raise exception 'FIN_ASIGNACIONES_INVALIDAS';end if;$new$);
 src:=replace(src,$old$'monto_centavos',(value->>'monto_centavos')::bigint,'saldo_esperado_centavos',(value->>'saldo_esperado_centavos')::bigint)
order by value->>'origen_tipo',value->>'origen_id') into asignaciones$old$,$new$'monto_centavos',(value->>'monto_centavos')::bigint,'saldo_esperado_centavos',(value->>'saldo_esperado_centavos')::bigint)
||case when value ? 'mora_objetivo_centavos' then jsonb_build_object('mora_objetivo_centavos',(value->>'mora_objetivo_centavos')::bigint,
'mora_original_centavos',(value->>'mora_original_centavos')::bigint,'motivo_mora',btrim(value->>'motivo_mora')) else '{}'::jsonb end
order by value->>'origen_tipo',value->>'origen_id') into asignaciones$new$);
 src:=replace(src,$old$if (a->>'monto_centavos')::bigint<(a->>'saldo_esperado_centavos')::bigint
and item->>'admite_abono' is distinct from 'true' then$old$,$new$saldo:=(a->>'saldo_esperado_centavos')::bigint;
if a ? 'mora_objetivo_centavos' then
v_natural:=(a->>'mora_original_centavos')::bigint;objetivo:=(a->>'mora_objetivo_centavos')::bigint;
if (item->>'mora_centavos')::bigint is distinct from v_natural then raise exception 'FIN_MORA_DESACTUALIZADA';end if;
if item->>'admite_decision_mora' is distinct from 'true' or objetivo>(item->>'mora_maxima_centavos')::bigint then raise exception 'FIN_MORA_DECISION_INVALIDA';end if;
saldo:=saldo+objetivo-v_natural;
end if;
if saldo<=0 or saldo>1000000000 or (a->>'monto_centavos')::bigint>saldo then raise exception 'FIN_ASIGNACIONES_INVALIDAS';end if;
if (a->>'monto_centavos')::bigint<saldo
and item->>'admite_abono' is distinct from 'true' then$new$);
 src:=replace(src,$old$monto:=(a->>'monto_centavos')::bigint;saldo:=(a->>'saldo_esperado_centavos')::bigint;op:=gen_random_uuid();
r:=goxion_motor.aprobar_con_efectos_v1($old$,$new$monto:=(a->>'monto_centavos')::bigint;saldo:=(a->>'saldo_esperado_centavos')::bigint;op:=gen_random_uuid();
if a ? 'mora_objetivo_centavos' then
saldo:=saldo+(a->>'mora_objetivo_centavos')::bigint-(a->>'mora_original_centavos')::bigint;
perform set_config('goxion.mora_admin',a::text,true);
else perform set_config('goxion.mora_admin','',true);end if;
r:=goxion_motor.aprobar_con_efectos_v1($new$);
 src:=replace(src,$old$if r->>'ok' is distinct from 'true' or (r->>'saldo_restante_centavos')::bigint is distinct from saldo-monto then$old$,$new$perform set_config('goxion.mora_admin','',true);
if r->>'ok' is distinct from 'true' or (r->>'saldo_restante_centavos')::bigint is distinct from saldo-monto then$new$);
 if position('FIN_MORA_DESACTUALIZADA' in src)=0 or position('perform set_config(''goxion.mora_admin'',a::text,true)' in src)=0
 or position('||case when value ? ''mora_objetivo_centavos''' in src)=0 or position('objetivo bigint; v_natural bigint;' in src)=0 then raise exception 'FIN_SELECCION_MORA_DELTA_INVALIDO';end if;
 execute src;
end $patch$;
