-- Cobro por paquete desde el mismo flujo que usa Admin. El ejecutor revierte el fixture.
do $qa$
declare
  cliente uuid:=gen_random_uuid(); servicio_a uuid; servicio_b uuid; oferta uuid; alta uuid;
  clave uuid:=gen_random_uuid(); pago uuid:=gen_random_uuid(); r jsonb; q jsonb; partes jsonb;
  hoy date:=(now() at time zone 'America/Mexico_City')::date;
  inicio date:=(hoy-interval '6 months')::date;
  primer_pago date:=inicio+3;
  renueva date:=(inicio+interval '5 months')::date;
  mes date:=date_trunc('month',inicio)::date;
  dia date;
begin
  insert into public.servicios(nombre,precio,costo,cuentas,limite,tipo_producto,modo_acceso,activo)
  values('QA combo A '||cliente,58,0,4,4,'individual','invitacion',true) returning id into servicio_a;
  insert into public.servicios(nombre,precio,costo,cuentas,limite,tipo_producto,modo_acceso,activo)
  values('QA combo B '||cliente,39,0,4,4,'individual','invitacion',true) returning id into servicio_b;
  insert into public.clientes(id,clave,folio,nombre,dia_pago,estado,periodo_pendiente,pagos_puntuales)
  values(cliente,'QAC'||substr(cliente::text,1,8),'QAC'||substr(cliente::text,10,4),'QA combo',15,'pendiente',mes,0);
  insert into public.promociones_catalogo(servicio_id,nombre,precio_promocional,duracion_periodos,duracion_tipo,inicio,fin,activa,publicada,adquisicion_habilitada,mecanica,audiencia)
  values(servicio_a,'QA combo cinco meses',247.85,5,'periodos',inicio-interval '2 days',now()+interval '20 days',true,true,true,'combo','todos') returning id into oferta;
  insert into public.promocion_items(promocion_id,servicio_id,rol,orden)
  values(oferta,servicio_a,'incluido',0),(oferta,servicio_b,'incluido',1);

  begin
    perform public.goxion_adquirir_promocion(cliente,oferta,mes,gen_random_uuid(),'admin-servicios');
    raise exception 'QA un paquete llegó al cobro mensual';
  exception when raise_exception then
    if sqlerrm<>'PREPAGO_REQUIERE_ALTA_DE_PAQUETE' then raise;end if;
  end;
  r:=public.goxion_admin_adquirir_prepago_v1(cliente,oferta,inicio,clave,1);
  alta:=(r->>'adquisicion_id')::uuid;
  if alta is null or r->>'precio_paquete_centavos' is distinct from '24785' then raise exception 'QA precio del combo %',r;end if;
  q:=goxion_motor.cotizar_prepago_adquisicion_v1(cliente,alta,primer_pago-1);
  if q->>'exigible_hoy_centavos' is distinct from '24785' or q->>'cobertura_pagada_hasta' is not null
  or q->>'fecha_contratacion' is distinct from inicio::text or q->>'proximo_cobro' is distinct from inicio::text
  or exists(select 1 from public.goxion_admin_pagos_externos_v1 where cliente_id=cliente)
  then raise exception 'QA cobro inicial %',q;end if;

  partes:=jsonb_build_array(jsonb_build_object('origen_tipo','prepago','origen_id',alta,'monto_centavos',24785,'saldo_esperado_centavos',24785));
  perform public.goxion_admin_pago_externo_seleccion_v1(cliente,mes,primer_pago,'QA pago inicial del combo',pago,true,partes);
  perform public.goxion_admin_pago_externo_seleccion_v1(cliente,mes,primer_pago,'QA pago inicial del combo',pago,true,partes);
  if (select fecha_pago from public.goxion_admin_pagos_externos_v1 where operation_id=pago) is distinct from primer_pago
  then raise exception 'QA fecha real del pago inicial';end if;
  for dia in select generate_series(primer_pago,renueva-1,interval '1 day')::date loop
    q:=goxion_motor.cotizar_prepago_adquisicion_v1(cliente,alta,dia);
    if q->>'exigible_hoy_centavos' is distinct from '0' or q->>'proximo_cobro' is distinct from renueva::text
    or q->>'cobertura_pagada_hasta' is distinct from renueva::text
    then raise exception 'QA cobro intermedio del combo en %: %',dia,q;end if;
  end loop;
  q:=goxion_motor.cotizar_prepago_adquisicion_v1(cliente,alta,renueva);
  if q->>'exigible_hoy_centavos' is distinct from '24785' then raise exception 'QA cobro al renovar %',q;end if;
  perform public.goxion_admin_pago_externo_seleccion_v1(cliente,date_trunc('month',renueva)::date,renueva,'QA renovación del combo',gen_random_uuid(),true,partes);
  q:=goxion_motor.cotizar_prepago_adquisicion_v1(cliente,alta,renueva);
  if q->>'exigible_hoy_centavos' is distinct from '0' or q->>'proximo_cobro' is distinct from (inicio+interval '10 months')::date::text
  or (select count(*) from public.goxion_admin_pagos_externos_v1 where cliente_id=cliente)<>2
  or (select sum(monto_centavos) from public.goxion_admin_pagos_externos_v1 where cliente_id=cliente) is distinct from 49570::numeric
  or (select count(*) from public.promocion_adquisiciones where cliente_id=cliente)<>1
  then raise exception 'QA doble cobro o vencimiento del combo %',q;end if;
end $qa$;
