-- Isolated synthetic QA. No customer money.
do $test$
declare
 h date:=(now() at time zone 'America/Mexico_City')::date;
 p date; vence date; cid uuid; sid uuid; q jsonb; r jsonb; a jsonb; op uuid; rechazado boolean;
 s1 uuid; s2 uuid; a1 uuid; a2 uuid; ciclo uuid; item jsonb;
begin
 insert into public.servicios(nombre,precio,costo,cuentas,limite,tipo_producto,modo_acceso,activo)
 values('QA decision mora '||gen_random_uuid(),100,0,6,6,'individual','invitacion',true) returning id into sid;
 for caso in 1..2 loop
  vence:=case when caso=1 then h else h-1 end;p:=date_trunc('month',vence)::date;cid:=gen_random_uuid();
  insert into public.clientes(id,clave,folio,nombre,dia_pago,estado,periodo_pendiente,pagos_puntuales)
  values(cid,'QAD'||substr(cid::text,1,8),'QAD'||substr(cid::text,10,4),'QA DECISION MORA',extract(day from vence)::int,'pendiente',p,0);
  insert into public.cliente_servicios(cliente_id,servicio_id,nombre,monto,activo,created_at,updated_at)
  values(cid,sid,'QA mensual',100,true,(h-4)::timestamp,(h-4)::timestamp);
  q:=public.goxion_admin_cotizar_pago_externo_seleccion_v1(cid,h,p);
  if q->'obligaciones'->0->>'admite_decision_mora'<>'true' or (q->'obligaciones'->0->>'mora_maxima_centavos')::bigint<500 then raise exception 'Missing decision capability %',q;end if;
  a:=jsonb_build_array(jsonb_build_object('origen_tipo','mensual','origen_id',cid,
   'monto_centavos',case when caso=1 then 10500 else 4000 end,
   'saldo_esperado_centavos',(q->>'total_pendiente_centavos')::bigint,
   'mora_original_centavos',case when caso=1 then 0 else 500 end,'mora_objetivo_centavos',case when caso=1 then 500 else 0 end,
   'motivo_mora','QA decisión explícita ficticia'));
  rechazado:=false;
  begin
   perform public.goxion_admin_pago_externo_seleccion_v1(cid,p,h,'QA exceso mora',gen_random_uuid(),true,jsonb_set(a,'{0,mora_objetivo_centavos}','5001'));
  exception when others then if SQLERRM like '%FIN_MORA_DECISION_INVALIDA%' then rechazado:=true;else raise;end if;end;
  if not rechazado then raise exception 'Excessive fee accepted';end if;
  rechazado:=false;
  begin
   perform public.goxion_admin_pago_externo_seleccion_v1(cid,p,h,'QA mora desactualizada',gen_random_uuid(),true,jsonb_set(a,'{0,mora_original_centavos}','1'));
  exception when others then if SQLERRM like '%FIN_MORA_DESACTUALIZADA%' then rechazado:=true;else raise;end if;end;
  if not rechazado then raise exception 'Stale fee decision accepted';end if;
  op:=gen_random_uuid();
  r:=public.goxion_admin_pago_externo_seleccion_v1(cid,p,h,'QA comprobante decisión mora',op,true,a);
  if r->>'ok'<>'true' or (r->>'mora_centavos')::bigint<>(case when caso=1 then 500 else 0 end)
   or r->'asignaciones'->0->>'motivo_mora'<>'QA decisión explícita ficticia' then raise exception 'Decision not audited %',r;end if;
  if caso=1 then
   if (select count(*) from public.pagos where cliente_id=cid and estado='pagado')<>1
   or not (select puntual from public.pagos where cliente_id=cid and estado='pagado') then raise exception 'Manual fee changed effective punctuality';end if;
  else
   if not exists(select 1 from public.pagos_parciales where cliente_id=cid and activo and principal_restante_centavos=6000 and mora_restante_centavos=0 and mora_generada_centavos=500) then raise exception 'Waived monthly fee not persisted %',r;end if;
   q:=public.goxion_admin_cotizar_pago_externo_seleccion_v1(cid,h,p);
   if (q->>'total_pendiente_centavos')::bigint<>6000 or (q->'obligaciones'->0->>'mora_centavos')::bigint<>0 then raise exception 'Waived fee came back %',q;end if;
  end if;
  r:=public.goxion_admin_pago_externo_seleccion_v1(cid,p,h,'QA comprobante decisión mora',op,true,a);
  if r->>'repetida'<>'true' then raise exception 'Decision replay failed';end if;
 end loop;

 -- B2: selected access waiver must not change another access's late fee.
 vence:=h-1;p:=date_trunc('month',vence)::date;cid:=gen_random_uuid();
 insert into public.clientes(id,clave,folio,nombre,dia_pago,estado,periodo_pendiente,pagos_puntuales)
 values(cid,'QAD'||substr(cid::text,1,8),'QAD'||substr(cid::text,10,4),'QA B2 DECISION',extract(day from vence)::int,'pendiente',p,0);
 insert into public.cliente_servicios(cliente_id,servicio_id,nombre,monto,activo,created_at,updated_at)
 values(cid,sid,'QA A',100,true,(h-4)::timestamp,(h-4)::timestamp) returning id into s1;
 insert into public.cliente_servicios(cliente_id,servicio_id,nombre,monto,activo,created_at,updated_at)
 values(cid,sid,'QA B',100,true,(h-4)::timestamp,(h-4)::timestamp) returning id into s2;
 select id into a1 from public.cliente_accesos where cliente_servicio_id=s1 and activo;
 select id into a2 from public.cliente_accesos where cliente_servicio_id=s2 and activo;
 insert into public.goxion_calendario_accesos(cliente_acceso_id,cliente_servicio_id,cliente_id,cobertura_hasta,dia_corte,precio_centavos,estado,verificado_en,actualizado_por,revision)
 values(a1,s1,cid,vence,extract(day from vence)::int,10000,'verificado',now(),'qa:fixture',1),
 (a2,s2,cid,h,extract(day from h)::int,10000,'verificado',now(),'qa:fixture',1);
 insert into public.goxion_b2_regimen_cliente(cliente_id,activo,periodo_inicio,autorizado_por)
 values(cid,true,p,'admin:qa');
 insert into public.goxion_b2_ciclos(cliente_id,periodo,nivel_lealtad,porcentaje_lealtad,racha_inicio,lealtad_perdida,fuentes_fecha_snapshot)
 values(cid,p,0,0,0,false,p) returning id into ciclo;
 insert into public.goxion_b2_cargos(ciclo_id,cliente_id,cliente_servicio_id,cliente_acceso_id,periodo,fecha_vencimiento,calendario_revision,base_centavos,descuento_original_centavos,descuento_vigente_centavos,principal_pendiente_centavos,mora_calculada_hasta,liquidado)
 values(ciclo,cid,s1,a1,p,vence,1,10000,0,0,10000,vence,false),
 (ciclo,cid,s2,a2,p,h,1,10000,0,0,10000,h,false);
 q:=public.goxion_admin_cotizar_pago_externo_seleccion_v1(cid,h,p);
 select value into item from jsonb_array_elements(q->'obligaciones') where value->>'acceso_id'=a1::text;
 a:=jsonb_build_array(jsonb_build_object('origen_tipo','acceso','origen_id',item->>'origen_id','monto_centavos',4000,
 'saldo_esperado_centavos',10500,'mora_original_centavos',500,'mora_objetivo_centavos',0,'motivo_mora','QA condonación B2'));
 r:=public.goxion_admin_pago_externo_seleccion_v1(cid,p,h,'QA comprobante condonación',gen_random_uuid(),true,a);
 if r->>'mora_centavos'<>'0' or not exists(select 1 from public.goxion_b2_cargos where ciclo_id=ciclo and cliente_acceso_id=a1 and principal_pendiente_centavos=6000 and mora_pendiente_centavos=0 and mora_generada_centavos=500)
 or not exists(select 1 from public.goxion_b2_cargos where ciclo_id=ciclo and cliente_acceso_id=a2 and principal_pendiente_centavos=10000 and mora_pendiente_centavos=0)
 then raise exception 'B2 waiver incorrect %',r;end if;
 q:=public.goxion_admin_cotizar_pago_externo_seleccion_v1(cid,h,p);
 select value into item from jsonb_array_elements(q->'obligaciones') where value->>'acceso_id'=a2::text;
 a:=jsonb_build_array(jsonb_build_object('origen_tipo','acceso','origen_id',item->>'origen_id','monto_centavos',10300,
 'saldo_esperado_centavos',10000,'mora_original_centavos',0,'mora_objetivo_centavos',300,'motivo_mora','QA aplicar mora B2'));
 r:=public.goxion_admin_pago_externo_seleccion_v1(cid,p,h,'QA comprobante mora manual',gen_random_uuid(),true,a);
 if r->>'mora_centavos'<>'300' or not exists(select 1 from public.goxion_b2_cargos where ciclo_id=ciclo and cliente_acceso_id=a2 and liquidado and mora_generada_centavos=300)
 or (select sum(aplicado_mora_centavos) from public.goxion_b2_abonos_aprobados where cliente_id=cid)<>300
 or exists(select 1 from public.pagos where cliente_id=cid and estado='pagado') then raise exception 'B2 fee attribution failed %',r;end if;
end $test$;
