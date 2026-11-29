-- GOXION · Finanzas administrativas (candidato K6).
-- No contiene importes, fechas, identificadores ni credenciales de clientes reales.
-- Solo service_role; la Edge acciones-financieras autentica al administrador.
create table public.goxion_finanzas_costos_v1 (
 servicio_id uuid primary key references public.servicios(id),
 moneda text not null check(moneda in ('MXN','TRY','INR')),
 importe_original numeric(14,2) not null check(importe_original>=0),
 periodicidad_meses integer not null check(periodicidad_meses in (1,12)),
 tipo_cambio_mxn numeric(18,8) not null check(tipo_cambio_mxn>0),
 tipo_cambio_fecha date not null,
 vencimiento date,
 vencimiento_confirmado boolean not null default false,
 mercado_mensual_mxn numeric(14,2) check(mercado_mensual_mxn>=0),
 mercado_plan text,
 mercado_fuente text,
 mercado_revisado date,
 actualizado_en timestamptz not null default now()
);
create table public.goxion_finanzas_exclusiones_v1 (
 cliente_id uuid primary key references public.clientes(id),
 motivo text not null check(length(btrim(motivo)) between 3 and 200)
);
create table public.goxion_finanzas_movimientos_v1 (
 operation_id uuid primary key,
 tipo text not null check(tipo in ('egreso','incobrable')),
 fecha date not null,
 servicio_id uuid references public.servicios(id),
 cliente_id uuid references public.clientes(id),
 monto_centavos bigint not null check(monto_centavos>0 and monto_centavos<=1000000000),
 concepto text not null check(length(btrim(concepto)) between 3 and 240),
 creado_en timestamptz not null default now(),
 check((tipo='egreso' and cliente_id is null) or (tipo='incobrable' and cliente_id is not null and servicio_id is null))
);
create index goxion_finanzas_movimientos_fecha_idx on public.goxion_finanzas_movimientos_v1(fecha,tipo);
create table public.goxion_admin_pagos_externos_v1 (
 operation_id uuid primary key,
 cliente_id uuid not null references public.clientes(id),
 periodo date not null check(periodo=date_trunc('month',periodo)::date),
 monto_centavos bigint not null check(monto_centavos>0),
 fecha_pago date not null,
 evidencia_nota text not null check(length(btrim(evidencia_nota)) between 8 and 240),
 resultado jsonb not null,
 creado_en timestamptz not null default now()
);
create index goxion_admin_pago_externo_cliente_periodo_idx on public.goxion_admin_pagos_externos_v1(cliente_id,periodo);
alter table public.goxion_finanzas_costos_v1 enable row level security;
alter table public.goxion_finanzas_exclusiones_v1 enable row level security;
alter table public.goxion_finanzas_movimientos_v1 enable row level security;
alter table public.goxion_admin_pagos_externos_v1 enable row level security;
revoke all on public.goxion_finanzas_costos_v1,public.goxion_finanzas_exclusiones_v1,public.goxion_finanzas_movimientos_v1,public.goxion_admin_pagos_externos_v1 from public,anon,authenticated;
grant select,insert,update on public.goxion_finanzas_costos_v1,public.goxion_finanzas_exclusiones_v1 to service_role;
grant select,insert on public.goxion_finanzas_movimientos_v1,public.goxion_admin_pagos_externos_v1 to service_role;

create function public.goxion_admin_cotizar_pago_externo_v1(p_cliente_id uuid)
returns jsonb language plpgsql set search_path='' as $fn$
declare q jsonb; c record; hoy date:=(now() at time zone 'America/Mexico_City')::date;
begin
 select estado,pago_en_revision into c from public.clientes where id=p_cliente_id;
 if not found or c.estado='suspendido' then raise exception 'FIN_CLIENTE_NO_HABILITADO'; end if;
 if c.pago_en_revision or exists(select 1 from public.goxion_b2_comprobantes where cliente_id=p_cliente_id and estado='reportado') then raise exception 'FIN_COMPROBANTE_EN_REVISION'; end if;
 if (public.goxion_legal_estado_acceso(p_cliente_id)->>'bloquea_operaciones')::boolean is true then raise exception 'FIN_TERMINOS_RECHAZADOS'; end if;
 q:=goxion_motor.cotizar_obligaciones_v1(p_cliente_id,hoy);
 if q->>'ok' is distinct from 'true' or q->>'cobrable' is distinct from 'true' or (q->>'total_pendiente_centavos')::bigint<=0 then raise exception 'FIN_SIN_SALDO_COBRABLE'; end if;
 return q;
end $fn$;

-- No crea comprobantes falsos. La evidencia revisada fuera de Mi Espacio se
-- atestigua explícitamente por Admin. Se conserva en su auditoría privada.
-- Todas las aplicaciones usan el escritor contable ÚNICO, en una transacción.
create function public.goxion_admin_pago_externo_v1(
 p_cliente_id uuid,p_periodo date,p_monto_centavos bigint,p_fecha_pago date,
 p_evidencia_nota text,p_operation_id uuid,p_confirmado boolean
) returns jsonb language plpgsql set search_path='' as $fn$
declare q jsonb; r jsonb; item jsonb; previo record; ops jsonb:='[]';
 hoy date:=(now() at time zone 'America/Mexico_City')::date; op uuid;
 v_mora bigint:=0; v_aplicado bigint:=0; v_saldo bigint; v_nota text:=btrim(coalesce(p_evidencia_nota,''));
begin
 if p_confirmado is distinct from true or p_cliente_id is null or p_operation_id is null or p_periodo is null
   or p_periodo<>date_trunc('month',p_periodo)::date or p_monto_centavos is null or p_monto_centavos<=0
   or p_monto_centavos>1000000000 or p_fecha_pago is null or p_fecha_pago>hoy
   or length(v_nota) not between 8 and 240 then raise exception 'FIN_PAGO_EXTERNO_DATOS_INVALIDOS'; end if;
 perform 1 from public.clientes where id=p_cliente_id for update;
 if not found then raise exception 'FIN_CLIENTE_NO_HABILITADO'; end if;
 select * into previo from public.goxion_admin_pagos_externos_v1 where operation_id=p_operation_id;
 if found then
  if previo.cliente_id is distinct from p_cliente_id or previo.periodo is distinct from p_periodo or previo.monto_centavos is distinct from p_monto_centavos or previo.fecha_pago is distinct from p_fecha_pago or previo.evidencia_nota is distinct from v_nota then raise exception 'FIN_CLAVE_REUTILIZADA'; end if;
  return previo.resultado||jsonb_build_object('repetida',true);
 end if;
 q:=public.goxion_admin_cotizar_pago_externo_v1(p_cliente_id);
 if (q->>'periodo')::date is distinct from p_periodo or (q->>'total_pendiente_centavos')::bigint is distinct from p_monto_centavos then raise exception 'FIN_SALDO_O_PERIODO_DESACTUALIZADO'; end if;
 if q->>'modo' not in ('mensual','multifecha') then raise exception 'FIN_REGIMEN_NO_CONCILIADO';end if;
 for item in select value from jsonb_array_elements(q->'obligaciones')
 where (value->>'saldo_pendiente_centavos')::bigint>0 and (value->>'liquidado')::boolean=false
 order by (value->>'vencimiento')::date, value->>'origen_id'
 loop
   v_saldo:=(item->>'saldo_pendiente_centavos')::bigint;
   op:=gen_random_uuid();
   r:=goxion_motor.aprobar_con_efectos_v1(p_cliente_id,p_periodo,item->>'origen_tipo',(item->>'origen_id')::uuid,op,
       v_saldo,v_saldo,hoy,p_fecha_pago<=((item->>'vencimiento')::date),
       'Comprobante recibido por Admin: '||v_nota,'admin:pago-externo-v1');
   if r->>'ok' is distinct from 'true' or (r->>'saldo_restante_centavos')::bigint is distinct from 0 then raise exception 'FIN_PAGO_NO_CONCILIADO';end if;
   ops:=ops||jsonb_build_array(jsonb_build_object('operation_id',op,'origen_id',item->>'origen_id','monto_centavos',v_saldo));
   v_aplicado:=v_aplicado+v_saldo; v_mora:=v_mora+least(v_saldo,greatest(0,(item->>'mora_centavos')::bigint));
 end loop;
 if v_aplicado<>p_monto_centavos or jsonb_array_length(ops)=0 then raise exception 'FIN_PAGO_NO_CONCILIADO'; end if;
 r:=jsonb_build_object('ok',true,'operation_id',p_operation_id,'periodo_pagado',p_periodo,'monto_centavos',v_aplicado,'mora_centavos',v_mora,'operaciones',ops,'repetida',false);
 insert into public.goxion_admin_pagos_externos_v1(operation_id,cliente_id,periodo,monto_centavos,fecha_pago,evidencia_nota,resultado)
 values(p_operation_id,p_cliente_id,p_periodo,p_monto_centavos,p_fecha_pago,v_nota,r);
 return r;
end $fn$;

create function public.goxion_finanzas_registrar_movimiento_v1(
 p_operation_id uuid,p_tipo text,p_fecha date,p_servicio_id uuid,p_cliente_id uuid,p_monto_centavos bigint,p_concepto text,p_confirmado boolean
) returns jsonb language plpgsql set search_path='' as $fn$
declare previo record; v_concepto text:=btrim(coalesce(p_concepto,''));
begin
 if p_confirmado is distinct from true or p_operation_id is null or p_fecha is null or p_fecha>(now() at time zone 'America/Mexico_City')::date
   or p_tipo not in ('egreso','incobrable') or p_monto_centavos is null or p_monto_centavos not between 1 and 1000000000
   or length(v_concepto) not between 3 and 240 or (p_tipo='egreso' and p_cliente_id is not null)
   or (p_tipo='incobrable' and (p_cliente_id is null or p_servicio_id is not null))
 then raise exception 'FIN_MOVIMIENTO_INVALIDO';end if;
 insert into public.goxion_finanzas_movimientos_v1(operation_id,tipo,fecha,servicio_id,cliente_id,monto_centavos,concepto)
 values(p_operation_id,p_tipo,p_fecha,p_servicio_id,p_cliente_id,p_monto_centavos,v_concepto) on conflict(operation_id) do nothing;
 select * into previo from public.goxion_finanzas_movimientos_v1 where operation_id=p_operation_id;
 if previo.tipo is distinct from p_tipo or previo.fecha is distinct from p_fecha or previo.servicio_id is distinct from p_servicio_id
   or previo.cliente_id is distinct from p_cliente_id or previo.monto_centavos is distinct from p_monto_centavos or previo.concepto is distinct from v_concepto
 then raise exception 'FIN_CLAVE_REUTILIZADA';end if;
 return jsonb_build_object('ok',true,'operation_id',p_operation_id);
end $fn$;

-- Caja de cobros: las operaciones nuevas son fuente primaria; los recibos B2
-- de cierre NO son un segundo ingreso. Los históricos sin operación se
-- presentan como registrados, no conciliados contra banco.
create function public.goxion_finanzas_resumen_v1(p_mes date)
returns jsonb language plpgsql set search_path='' as $fn$
declare hi date; hoy date:=(now() at time zone 'America/Mexico_City')::date; ing bigint;
 mora bigint; eg bigint; inc bigint; costo numeric; previsto numeric; pend bigint:=0; venc bigint:=0; omit int:=0;
 c record; q jsonb; j jsonb; plataformas jsonb; movimientos jsonb;
begin
 if p_mes is null or p_mes<>date_trunc('month',p_mes)::date then raise exception 'FIN_MES_INVALIDO';end if;
 hi:=(p_mes+interval '1 month')::date;
 with ext as (
  select e.fecha_pago,e.cliente_id,(x->>'operation_id')::uuid operation_id,
  e.resultado,e.operation_id as externo_id
  from public.goxion_admin_pagos_externos_v1 e cross join lateral jsonb_array_elements(e.resultado->'operaciones') x
 ), flujo as (
  select o.cliente_id,coalesce(e.fecha_pago,o.fecha_snapshot) fecha,o.monto_centavos monto
  from goxion_motor.operaciones_contables_v1 o left join ext e on e.operation_id=o.operation_id
  union all
  select b.cliente_id,b.fecha_aprobacion,b.monto_centavos from public.goxion_b2_abonos_aprobados b
  where not exists(select 1 from goxion_motor.operaciones_contables_v1 o where o.operation_id=b.operation_id)
  union all
  select p.cliente_id,p.fecha_pago,round(p.monto_pagado*100)::bigint from public.pagos_parciales p
  where p.monto_pagado>0 and not exists(select 1 from goxion_motor.operaciones_contables_v1 o where o.operation_id=p.operation_id)
  union all
  select p.cliente_id,p.fecha,round(p.monto*100)::bigint from public.pagos p where p.estado='pagado' and p.monto>0
  and not exists(select 1 from goxion_motor.operaciones_contables_v1 o where o.cliente_id=p.cliente_id and o.periodo=public.goxion_periodo_pago_canonico(p.periodo) and o.saldo_resultante_centavos=0)
  and not exists(select 1 from public.goxion_b2_abonos_aprobados b join public.goxion_b2_cargos ca on ca.id=b.cargo_id
        where b.cliente_id=p.cliente_id and ca.periodo=public.goxion_periodo_pago_canonico(p.periodo))
 )
 select coalesce(sum(f.monto),0)::bigint into ing from flujo f
 where f.fecha>=p_mes and f.fecha<hi and not exists(select 1 from public.goxion_finanzas_exclusiones_v1 e where e.cliente_id=f.cliente_id);
 -- B2 aporta mora imputada exacta. Mensual solo cuando está identificada
 -- por la nueva atestación de Admin; no estimar la mora histórica.
 with moras as (
 select b.cliente_id,coalesce((select e.fecha_pago from public.goxion_admin_pagos_externos_v1 e where exists(select 1 from jsonb_array_elements(e.resultado->'operaciones') a where a->>'operation_id'=b.operation_id::text)),b.fecha_aprobacion) fecha,
   b.aplicado_mora_centavos::bigint monto from public.goxion_b2_abonos_aprobados b
 union all
 select e.cliente_id,e.fecha_pago,(e.resultado->>'mora_centavos')::bigint from public.goxion_admin_pagos_externos_v1 e
 where not exists(select 1 from jsonb_array_elements(e.resultado->'operaciones') a join public.goxion_b2_abonos_aprobados b on b.operation_id=(a->>'operation_id')::uuid)
 )
 select coalesce(sum(m.monto),0)::bigint into mora from moras m where m.fecha>=p_mes and m.fecha<hi
 and not exists(select 1 from public.goxion_finanzas_exclusiones_v1 e where e.cliente_id=m.cliente_id);
 select coalesce(sum(m.monto_centavos) filter(where tipo='egreso'),0)::bigint,coalesce(sum(m.monto_centavos) filter(where tipo='incobrable'),0)::bigint
 into eg,inc from public.goxion_finanzas_movimientos_v1 m where fecha>=p_mes and fecha<hi
 and not exists(select 1 from public.goxion_finanzas_exclusiones_v1 e where e.cliente_id=m.cliente_id);
 select coalesce(sum(s.costo*s.cuentas),0) into costo from public.servicios s;
 select coalesce(sum(cs.monto),0) into previsto from public.cliente_servicios cs join public.clientes cl on cl.id=cs.cliente_id
 where cs.activo and cl.estado<>'suspendido' and not exists(select 1 from public.goxion_finanzas_exclusiones_v1 e where e.cliente_id=cl.id);
 for c in select id from public.clientes cl where estado<>'suspendido' and not exists(select 1 from public.goxion_finanzas_exclusiones_v1 e where e.cliente_id=cl.id)
 loop
  begin
   q:=goxion_motor.cotizar_obligaciones_v1(c.id,hoy);
   if q->>'ok' is distinct from 'true' then omit:=omit+1; continue;end if;
   for j in select value from jsonb_array_elements(q->'obligaciones') loop
    if (j->>'liquidado')::boolean=false then
     pend:=pend+greatest(0,(j->>'saldo_pendiente_centavos')::bigint);
     if (j->>'vencimiento')::date<hoy then venc:=venc+greatest(0,(j->>'saldo_pendiente_centavos')::bigint);end if;
    end if;
   end loop;
  exception when others then omit:=omit+1;
  end;
 end loop;
 select coalesce(jsonb_agg(jsonb_build_object('id',s.id,'nombre',s.nombre,'cuentas',s.cuentas,'costo_mensual_mxn',s.costo,'costo_total_mxn',s.costo*s.cuentas,
 'moneda',f.moneda,'importe_original',f.importe_original,'periodicidad_meses',f.periodicidad_meses,'vencimiento',f.vencimiento,'vencimiento_confirmado',f.vencimiento_confirmado,
 'mercado_mensual_mxn',f.mercado_mensual_mxn,'mercado_plan',f.mercado_plan) order by s.nombre),'[]') into plataformas
 from public.servicios s left join public.goxion_finanzas_costos_v1 f on f.servicio_id=s.id;
 select coalesce(jsonb_agg(to_jsonb(m) order by m.fecha desc,m.creado_en desc),'[]') into movimientos from (select operation_id,tipo,fecha,servicio_id,cliente_id,monto_centavos,concepto,creado_en from public.goxion_finanzas_movimientos_v1 where fecha>=p_mes and fecha<hi order by fecha desc,creado_en desc limit 100) m;
 return jsonb_build_object('ok',true,'mes',p_mes,'fecha_snapshot',hoy,'ingresos_registrados_centavos',ing,'egresos_registrados_centavos',eg,
 'flujo_registrado_centavos',ing-eg,'mora_identificada_centavos',mora,'incobrables_registrados_centavos',inc,
 'saldo_actual_centavos',pend,'saldo_vencido_actual_centavos',venc,'clientes_no_cotizados',omit,
 'ingreso_mensual_proyectado_mxn',previsto,'costo_mensual_proyectado_mxn',costo,
 'margen_bruto_proyectado_mxn',previsto-costo,'plataformas',plataformas,'movimientos',movimientos);
end $fn$;

revoke all on function public.goxion_admin_cotizar_pago_externo_v1(uuid),public.goxion_admin_pago_externo_v1(uuid,date,bigint,date,text,uuid,boolean),public.goxion_finanzas_registrar_movimiento_v1(uuid,text,date,uuid,uuid,bigint,text,boolean),public.goxion_finanzas_resumen_v1(date) from public,anon,authenticated;
grant execute on function public.goxion_admin_cotizar_pago_externo_v1(uuid),public.goxion_admin_pago_externo_v1(uuid,date,bigint,date,text,uuid,boolean),public.goxion_finanzas_registrar_movimiento_v1(uuid,text,date,uuid,uuid,bigint,text,boolean),public.goxion_finanzas_resumen_v1(date) to service_role;
