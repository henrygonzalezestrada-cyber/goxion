-- Solo QA aislada. Aplicar la migración de advertencia de saldo mensual dentro de la MISMA
-- transacción antes de este bloque; el ejecutor debe finalizar con ROLLBACK.
do $qa$
declare
 c uuid; s uuid; v jsonb; r jsonb; fid uuid; o2 uuid:=gen_random_uuid(); o uuid:=gen_random_uuid();
 p date := (now() at time zone 'America/Mexico_City')::date;
 period date := date_trunc('month',p)::date;
 label text := 'QA-'||left(o::text,8);
begin
 insert into public.servicios(nombre) values(label) returning id into s;
 insert into public.clientes(clave,folio,nombre,dia_pago,estado,periodo_pendiente)
 values(label,label,label,extract(day from p),'pagado',period) returning id into c;
 insert into public.cliente_servicios(cliente_id,servicio_id,nombre,monto,activo)
 values(c,s,label,49,true) returning id into fid;
 v:=public.goxion_admin_prever_baja_cuenta_v1(c);
 if v->'bloqueos' is distinct from '[]'::jsonb or not (v->'advertencias' @> '["SALDO_MENSUAL_A_REVISAR"]'::jsonb) then
   raise exception 'QA adeudo no detectado: %',v;
 end if;
 -- Confirmar directamente con saldo aun estando suspendida: no reactivar ni acreditar.
 update public.clientes set estado='suspendido' where id=c;
 v:=public.goxion_admin_prever_baja_cuenta_v1(c);
 if v->>'estado_cuenta' is distinct from 'suspendido' or v->'bloqueos' is distinct from '[]'::jsonb
   or (v->>'saldo_ordinario_actual_centavos')::numeric<=0 then raise exception 'QA suspensión: %',v; end if;
 r:=public.goxion_admin_ejecutar_baja_cuenta_v1(c,o2,v,'admin:qa');
 if r->>'ok' is distinct from 'true' or r->'saldo_registrado_al_cierre_centavos' is distinct from v->'saldo_ordinario_actual_centavos'
   or exists(select 1 from public.cliente_servicios where id=fid and activo)
   or exists(select 1 from public.pagos where cliente_id=c)
   or not exists(select 1 from public.goxion_b2_auditoria where cliente_id=c and entidad_id=o2 and antes->'vista'=v)
   then raise exception 'QA no preservó saldo sin acreditar: %',r; end if;
 -- Segundo cliente: cuenta mensual liquidada e histórico intacto.
 insert into public.clientes(clave,folio,nombre,dia_pago,estado,periodo_pendiente)
 values(label||'-2',label||'-2',label,extract(day from p),'pagado',period) returning id into c;
 insert into public.cliente_servicios(cliente_id,servicio_id,nombre,monto,activo)
 values(c,s,label,49,true) returning id into fid;
 insert into public.pagos(cliente_id,fecha,periodo,monto,estado,notas)
 values(c,p,period::text,49,'pagado',label);
 v:=public.goxion_admin_prever_baja_cuenta_v1(c);
 if v->'bloqueos' is distinct from '[]'::jsonb then raise exception 'QA pago mensual no reconocido: %',v; end if;
 r:=public.goxion_admin_ejecutar_baja_cuenta_v1(c,o,v,'admin:qa');
 if r->>'ok' is distinct from 'true' or r->>'servicios_desactivados' is distinct from '1' then
   raise exception 'QA resultado mensual incorrecto: %',r;
 end if;
 if exists(select 1 from public.cliente_servicios where id=fid and activo)
   or exists(select 1 from public.cliente_accesos where cliente_id=c and activo)
   or not exists(select 1 from public.cliente_servicios where id=fid and not activo)
   or (select count(*) from public.pagos where cliente_id=c and monto=49 and estado='pagado')<>1 then
   raise exception 'QA no preservó el histórico';
 end if;
 r:=public.goxion_admin_ejecutar_baja_cuenta_v1(c,o,v,'admin:qa');
 if r->>'repetida' is distinct from 'true' then raise exception 'QA reintento no idempotente'; end if;
end $qa$;
