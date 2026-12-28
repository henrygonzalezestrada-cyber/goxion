-- Solo QA aislada, después de las tres migraciones del espejo. Nunca producción.
begin;
do $$ begin
 if goxion_motor.prepago_habilitado_v1() then raise exception 'La prueba requiere la configuración de aceptación aislada';end if;
end $$;
do $test$
declare c uuid:=gen_random_uuid(); s uuid:=gen_random_uuid(); p uuid:=gen_random_uuid(); a uuid;
ref text:='cart:'||gen_random_uuid(); r jsonb; k uuid; n int;
begin
 insert into public.clientes(id,clave,folio,nombre,dia_pago,estado,periodo_pendiente) values(c,'QA'||left(c::text,6),'QA'||left(c::text,6),'QA Admin',27,'pagado','2026-09-01');
 perform public.goxion_admin_estado_operativo_v1(c,'suspendido','2026-09-01','QA pausa',gen_random_uuid(),true);
 perform public.goxion_admin_estado_operativo_v1(c,'reactivar','2026-09-01','QA reactivar',gen_random_uuid(),true);
 if (select estado from public.clientes where id=c)<>'pagado' then raise exception 'reactivacion';end if;
 if not public.goxion_recibir_pedido_v1(ref,c,'QA','QA','QA Pedido') then raise exception 'insercion';end if;
 update public.notificaciones_admin set leida=true where referencia=ref;
 if exists(select from public.cliente_notificaciones where cliente_id=c and tipo='pedido_revision') then raise exception 'lectura';end if;
 perform public.goxion_tomar_pedido_v1(ref);
 perform public.goxion_tomar_pedido_v1(ref);
 if (select count(*) from public.cliente_notificaciones where cliente_id=c and tipo='pedido_revision')<>1 then raise exception 'toma';end if;
 delete from public.notificaciones_admin where referencia=ref;
 if public.goxion_recibir_pedido_v1(ref,c,'QA','QA','QA Pedido') then raise exception 'duplicado';end if;
 for n in 2..12 loop
 r:=goxion_motor.ciclo_promocional_v2('2026-12-27',n,9900,4500,1,'2026-12-28',true);
 if (r->>'importe_proximo_centavos')::int is distinct from 4500 or (r->>'proximo_cobro')::date is distinct from ('2026-12-27'::date+make_interval(months=>n))::date or (r->>'exigible_hoy_centavos')::int<>0 then raise exception 'duracion';end if;
 end loop;
 if goxion_motor.ciclo_promocional_v2('2026-12-31',2,9900,4500,2,'2027-03-31',true)->>'proximo_cobro' is distinct from '2027-03-31' then raise exception 'fin mes';end if;
 if goxion_motor.ciclo_promocional_v2('2026-12-27',3,9900,null,1,'2027-03-27',true)->>'importe_proximo_centavos' is distinct from '9900' then raise exception 'historico';end if;
 if goxion_motor.ciclo_promocional_v2('2026-12-27',3,9900,4500,1,'2027-03-27',false)->>'proximo_cobro' is not null then raise exception 'cancelada';end if;
end $test$; select true ok;
-- QA aislada solamente, dentro de BEGIN / ROLLBACK.
create or replace function goxion_motor.prepago_habilitado_v1() returns boolean language sql stable set search_path='' as 'select true';
do $test$
declare hoy date:=(now() at time zone 'America/Mexico_City')::date;
 mes date:=date_trunc('month',hoy)::date;
 inicio date:=(hoy-interval '3 months')::date;
 c uuid:=gen_random_uuid(); s uuid:=gen_random_uuid(); p uuid:=gen_random_uuid(); a uuid;
ref text:='cart:'||gen_random_uuid(); r jsonb; k uuid; n int; srv uuid; contrato uuid; dia int;
begin
 insert into public.clientes(id,clave,folio,nombre,dia_pago,estado,periodo_pendiente) values(c,'QA'||left(c::text,6),'QA'||left(c::text,6),'QA Admin',extract(day from hoy)::int,'pagado',date_trunc('month',inicio)::date);
 insert into public.servicios(id,nombre,precio,cuentas,limite,activo) values(s,'Prueba '||left(s::text,6),45,1,5,true);
 insert into public.promociones_catalogo(id,servicio_id,nombre,precio_promocional,duracion_periodos,inicio,fin,activa,mecanica,publicada,adquisicion_habilitada,duracion_tipo)
 values(p,s,'QA tres',99,3,inicio-31,hoy+60,true,'precio_fijo',true,true,'periodos');
 insert into public.promocion_items(promocion_id,servicio_id) values(p,s);
 r:=public.goxion_admin_adquirir_prepago_v1(c,p,inicio,gen_random_uuid(),1);
 a:=(r->>'adquisicion_id')::uuid;
 if a is null then raise exception 'adquisicion';end if;
 for n in 0..1 loop
 if n=1 then
 update public.clientes set periodo_pendiente=mes,estado='pendiente' where id=c;
 foreach dia in array array[least(extract(day from hoy)::int,extract(day from (mes+interval '1 month - 1 day'))::int-1),least(extract(day from hoy)::int,extract(day from (mes+interval '1 month - 1 day'))::int-1)+1] loop
 insert into public.servicios(nombre,precio,cuentas,limite,activo) values('QA '||dia||left(c::text,6),60,1,5,true) returning id into srv;
 insert into public.cliente_servicios(cliente_id,servicio_id,nombre,monto,alta_independiente) values(c,srv,'QA '||dia,60,true) returning id into contrato;
 select public.goxion_hibrido_guardar_calendario_confirmado_v1(contrato,jsonb_agg(jsonb_build_object('acceso_id',id,'cobertura_hasta',mes+dia-1,'dia_corte',dia,'precio_centavos',6000,'confirmado',true)),'admin') into r from public.cliente_accesos where cliente_servicio_id=contrato and activo;
 end loop;
 r:=public.goxion_admin_cotizar_pago_externo_seleccion_v1(c,hoy);
 if r->>'total_pendiente_centavos' is distinct from '16500' or r->>'modo' is distinct from 'multifecha' then raise exception 'modo %',left(r::text,330);end if;
 end if;
 k:=gen_random_uuid();
 r:=public.goxion_admin_pago_externo_seleccion_v1(c,case when n=0 then date_trunc('month',inicio)::date::date else mes::date end,case when n=0 then inicio::date else hoy::date end,'Prueba QA sin efectos',k,true,jsonb_build_array(jsonb_build_object('origen_tipo','prepago','origen_id',a,'monto_centavos',9900-n*5400,'saldo_esperado_centavos',9900-n*5400)));
 end loop;
 r:=public.goxion_admin_cotizar_pago_externo_seleccion_v1(c,hoy);
 if r->>'total_pendiente_centavos' is distinct from '12000' or
 (select count(*) from jsonb_array_elements(r->'obligaciones') v where v->>'origen_tipo'='acceso' and v->>'saldo_pendiente_centavos'='6000' and (v->>'vencimiento')::date in (mes+least(extract(day from hoy)::int,extract(day from (mes+interval '1 month - 1 day'))::int-1)-1,mes+least(extract(day from hoy)::int,extract(day from (mes+interval '1 month - 1 day'))::int-1)))<>2 then raise exception 'afectacion de otros servicios %',left(r::text,330);end if;
 r:=goxion_motor.cotizar_prepago_adquisicion_v1(c,a,hoy);
 if (r->>'proximo_cobro')::date is distinct from (inicio+interval '4 months')::date or r->>'importe_proximo_centavos' is distinct from '4500' then raise exception 'siguiente mes %',r;end if;
end $test$;
select true ok;
rollback;
