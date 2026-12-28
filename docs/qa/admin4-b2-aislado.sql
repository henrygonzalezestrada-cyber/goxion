-- Solo en aceptación aislada con las migraciones de ambos bloques, sin persistir objetos.
begin;
do $b$
declare hoy date:=(now() at time zone 'America/Mexico_City')::date;
 mes date:=date_trunc('month',hoy)::date;
 inicio date:=(hoy-interval '3 months')::date;
 c uuid:=gen_random_uuid(); ref text:='cart:'||c; srv uuid; contrato uuid; r jsonb; q jsonb; rid uuid:=gen_random_uuid(); args jsonb;
begin
 insert into public.clientes(id,clave,folio,nombre,dia_pago,estado,periodo_pendiente) values(c,'QA'||left(c::text,6),'QA'||left(c::text,6),'QA Admin',extract(day from hoy)::int,'pagado',mes);
 insert into public.servicios(nombre,precio,cuentas,limite,activo) values('QA '||c,45,1,1,true) returning id into srv;
 perform public.goxion_recibir_pedido_v1(ref,null,null,'QA','Pedido invitado');
 perform public.goxion_tomar_pedido_v1(ref);
 r:=public.goxion_pedido_admin_v2(ref,'vincular',jsonb_build_object('cliente',c,'verificado',true,'version',1));
 args:=jsonb_build_object('lineas',jsonb_build_array(jsonb_build_object('tipo','servicio','cantidad',1,'id',srv)),'version',2);
 q:=public.goxion_pedido_admin_v2(ref,'cotizar',args);
 if q->>'disponible' is distinct from 'true' then raise exception 'cupo';end if;
 r:=public.goxion_pedido_admin_v2(ref,'preparar',args||jsonb_build_object('cotizacion',q));
 insert into public.cliente_servicios(cliente_id,servicio_id,nombre,monto) values(c,srv,'QA',45) returning id into contrato;
 args:=jsonb_build_object('contratos',jsonb_build_array(contrato),'version',3,'confirmado',true);
 r:=public.goxion_pedido_admin_v2(ref,'entregar',args);
 if r->>'entregado_en' is null or exists(select from public.pagos where cliente_id=c) then raise exception 'entrega';end if;
 begin
 perform public.goxion_pedido_admin_v2(ref,'entregar',args); raise exception 'doble';
 exception when others then if sqlerrm<>'ACTUALIZAR_PEDIDO' then raise; end if;end;
 insert into public.goxion_comprobantes_mensuales_envios_v1(id,cliente_id,periodo,monto_esperado_centavos,archivo_sha256,estado)
 values(rid,c,mes,4500,repeat('a',64),'enviando');
 begin
 perform public.goxion_comprobante_mensual_resolver_v1(c,rid,'confirmado','privado:'||rid,null);raise exception 'sin evidencia';
 exception when others then if sqlerrm<>'COMPROBANTE_CONFIRMACION_INVALIDA' then raise;end if;end;
 insert into storage.objects(bucket_id,name) values('goxion-mensual-privado',c::text||'/'||rid::text||'/'||repeat('a',64));
 r:=public.goxion_comprobante_mensual_resolver_v1(c,rid,'confirmado','privado:'||rid,null);
 if r->>'ok' is distinct from 'true' or not exists(select from public.clientes where id=c and pago_en_revision) then raise exception 'comprobante';end if;
 r:=public.goxion_admin_revision_mensual_v1(c,hoy,rid,null,null,null,false,null);
 if r->>'ok' is distinct from 'true' then raise exception 'cotizacion'; end if;
 args:=jsonb_build_array(jsonb_build_object('origen_tipo','mensual','origen_id',c,'monto_centavos',4500,'saldo_esperado_centavos',4500));
 r:=public.goxion_admin_revision_mensual_v1(c,hoy,rid,gen_random_uuid(),4500,'Prueba de conciliación QA',true,args);
 if r->>'saldo_periodo_centavos' is distinct from '0' then raise exception 'saldo';end if;
end $b$;select true ok;
-- QA aislada solamente, dentro de BEGIN / ROLLBACK.
create or replace function goxion_motor.prepago_habilitado_v1() returns boolean language sql stable set search_path='' as 'select true';
do $test$
declare hoy date:=(now() at time zone 'America/Mexico_City')::date;
 mes date:=date_trunc('month',hoy)::date;
 inicio date:=(hoy-interval '3 months')::date;
 c uuid:=gen_random_uuid(); s uuid:=gen_random_uuid(); p uuid:=gen_random_uuid(); a uuid;
ref text:='cart:'||gen_random_uuid(); r jsonb; k uuid; n int;
begin
 insert into public.clientes(id,clave,folio,nombre,dia_pago,estado,periodo_pendiente) values(c,'QA'||left(c::text,6),'QA'||left(c::text,6),'QA Admin',extract(day from hoy)::int,'pagado',date_trunc('month',inicio)::date);
 insert into public.servicios(id,nombre,precio,cuentas,limite,activo) values(s,'Prueba '||left(s::text,6),45,1,5,true);
 insert into public.promociones_catalogo(id,servicio_id,nombre,precio_promocional,duracion_periodos,inicio,fin,activa,mecanica,publicada,adquisicion_habilitada,duracion_tipo)
 values(p,s,'QA tres',99,3,inicio-31,hoy+60,true,'precio_fijo',true,true,'periodos');
 insert into public.promocion_items(promocion_id,servicio_id) values(p,s);
 perform public.goxion_recibir_pedido_v1(ref,c,'QA','QA','Prueba');
 perform public.goxion_tomar_pedido_v1(ref);
 r:=public.goxion_pedido_admin_v2(ref,'cotizar',jsonb_build_object('lineas',jsonb_build_array(jsonb_build_object('tipo','promo','cantidad',1,'id',p)),'version',1));
 if r->'lineas'->0->>'meses' is distinct from '3' or (r->'lineas'->0->>'importe')::numeric is distinct from 99 then raise exception 'oferta';end if;
 perform public.goxion_pedido_admin_v2(ref,'preparar',jsonb_build_object('lineas',r->'lineas','cotizacion',r,'version',1));
 r:=public.goxion_admin_adquirir_prepago_v1(c,p,inicio,gen_random_uuid(),1);
 a:=(r->>'adquisicion_id')::uuid;
 perform public.goxion_pedido_admin_v2(ref,'entregar',jsonb_build_object('version',2,'contratos',(select jsonb_agg(cliente_servicio_id) from public.promocion_adquisicion_items where adquisicion_id=a),'confirmado',true));
end $test$; select true ok;
rollback;
