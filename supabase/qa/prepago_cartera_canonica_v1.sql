-- BORRADOR QA SOLAMENTE. No ejecutar en producción ni como migración.
-- Extensión del MISMO ledger, no un segundo escritor de dinero.
-- Identidad del cargo: (cliente, mes de vencimiento, 'prepago', adquisición).
-- Una misma adquisición puede renovarse como máximo una vez por mes.
-- El escritor canónico aún NO admite prepago; esta fase sólo verifica lectura.
alter table goxion_motor.obligaciones_v1
  drop constraint obligaciones_v1_origen_tipo_check,
  add constraint obligaciones_v1_origen_tipo_check
    check (origen_tipo in ('mensual','acceso','prepago'));
alter table goxion_motor.operaciones_contables_v1
  drop constraint operaciones_contables_v1_origen_tipo_check,
  add constraint operaciones_contables_v1_origen_tipo_check
    check (origen_tipo in ('mensual','acceso','prepago'));

create or replace function goxion_motor.cotizar_prepago_adquisicion_v1(
 p_cliente_id uuid,p_adquisicion_id uuid,p_hoy date
) returns jsonb language plpgsql stable security invoker set search_path='' as $f$
declare
 a public.promocion_adquisiciones%rowtype;
 b goxion_motor.obligaciones_v1%rowtype;
 op goxion_motor.operaciones_contables_v1%rowtype;
 inicio date; vence date; mes date; precio bigint; meses integer;
 pagados integer:=0; saldo bigint; pendiente bigint:=null; n integer; k integer;
 r jsonb; activo boolean;
begin
 if p_cliente_id is null or p_adquisicion_id is null or p_hoy is null
 or not isfinite(p_hoy) then raise exception 'PREPAGO_DATOS_INVALIDOS';end if;
 select * into a from public.promocion_adquisiciones
 where id=p_adquisicion_id and cliente_id=p_cliente_id;
 if not found or a.condiciones_snapshot->>'modelo_cobro' is distinct from 'prepago_v1'
 or a.mecanica_snapshot not in ('precio_fijo','combo')
 or a.condiciones_snapshot->>'fecha_contratacion' is null
 then raise exception 'PREPAGO_ADQUISICION_NO_CONCILIADA';end if;
 inicio:=(a.condiciones_snapshot->>'fecha_contratacion')::date;
 meses:=a.periodos_totales;
 precio:=(a.total_promocional_snapshot*100)::bigint;
 if not isfinite(inicio) or meses not between 1 and 24 or precio<=0
 or a.total_promocional_snapshot*100<>precio
 then raise exception 'PREPAGO_DATOS_INVALIDOS';end if;
 activo:=a.estado='activa';
 -- No confiar en periodos_consumidos, una fecha guardada ni el indicador
 -- liquidado por sí solos. Conciliar cada cargo con operaciones aprobadas.
 -- Cargos consecutivos, máximo uno abierto. Cualquier brecha o excedente
 -- se remite a conciliación; nunca se cobra el siguiente por inferencia.
 for b in select * from goxion_motor.obligaciones_v1
  where cliente_id=p_cliente_id and origen_tipo='prepago' and origen_id=a.id
  order by periodo
 loop
  vence:=(inicio+make_interval(months=>pagados*meses))::date;
  mes:=date_trunc('month',vence::timestamp)::date;
  if pendiente is not null or b.periodo<>mes or b.fecha_vencimiento<>vence
     or b.base_centavos<>precio or b.descuento_centavos<>0 or b.mora_centavos<>0
  then raise exception 'PREPAGO_CARTERA_REQUIERE_CONCILIACION';end if;
  saldo:=precio;
  select count(*) into n from goxion_motor.operaciones_contables_v1
   where cliente_id=p_cliente_id and periodo=b.periodo
    and origen_tipo='prepago' and origen_id=a.id;
  -- Orden inequívoco por saldo anterior, no por fecha de captura o UUID.
  -- Si existe una bifurcación, operación posterior o resultado inconsistente,
  -- no se declara cobertura. Cada operación debe reducir saldo.
  for op in select * from goxion_motor.operaciones_contables_v1
    where cliente_id=p_cliente_id and periodo=b.periodo
     and origen_tipo='prepago' and origen_id=a.id
    order by saldo_esperado_centavos desc, operation_id
  loop
   if op.fecha_snapshot<inicio or op.fecha_snapshot>p_hoy
    or op.saldo_esperado_centavos<>saldo
    or op.monto_centavos<=0 or op.monto_centavos>saldo
    or op.saldo_resultante_centavos<>saldo-op.monto_centavos
    or op.respuesta->>'ok' is distinct from 'true'
    or op.respuesta->>'contabilidad_real_actualizada' is distinct from 'true'
    or op.respuesta->>'solo_qa' is distinct from 'false'
   then raise exception 'PREPAGO_OPERACIONES_REQUIEREN_CONCILIACION';end if;
   saldo:=op.saldo_resultante_centavos;
  end loop;
  if b.saldo_pendiente_centavos<>saldo or b.liquidado is distinct from (saldo=0)
   or (saldo=0 and n=0)
  then raise exception 'PREPAGO_CARTERA_REQUIERE_CONCILIACION';end if;
  if saldo=0 then pagados:=pagados+1; else pendiente:=saldo;end if;
 end loop;
 r:=goxion_motor.cotizar_calendario_prepago_v1(inicio,meses,precio,pagados,p_hoy,activo);
 -- Una cancelación no borra cobertura confirmada. Un cargo previo abierto
 -- exige conciliación antes de cancelar su deuda; no lo ocultamos como $0.
 if not activo and pendiente is not null then
  raise exception 'PREPAGO_CANCELACION_SALDO_PENDIENTE';end if;
 return r||jsonb_build_object(
 'adquisicion_id',a.id,'cliente_id',p_cliente_id,
 'saldo_cargo_centavos',pendiente,
 'exigible_hoy_centavos',case when activo and p_hoy>=(r->>'proximo_cobro')::date
  then coalesce(pendiente,precio) else 0 end,
 'fuente','operaciones_contables_v1',
 'listo_para_acreditar',false); -- el escritor aún no está integrado
end $f$;
revoke all on function goxion_motor.cotizar_prepago_adquisicion_v1(uuid,uuid,date) from public,anon,authenticated;
grant execute on function goxion_motor.cotizar_prepago_adquisicion_v1(uuid,uuid,date) to service_role;
