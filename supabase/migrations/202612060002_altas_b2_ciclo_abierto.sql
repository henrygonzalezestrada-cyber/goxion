-- Añadir obligaciones nuevas a un ciclo existente sin editar las anteriores.
-- Mantiene el dueño de cobro B2, cotizaciones, comprobantes y cierre sin cambios.
-- Sólo Admin autenticado (service_role) y contrataciones explícitas.
-- El par original identifica un reintento incluso tras renovar el acceso.
alter table public.cliente_servicios
  add column if not exists alta_fecha_solicitada date,
  add column if not exists alta_dia_solicitado smallint;

-- La atribución previa sigue congelada, incluso si el cargo ya fue pagado.
-- Permitir únicamente una atribución NUEVA a un acceso independiente verificado
-- que todavía no tiene cargo, dentro del ciclo abierto de su propio cliente.
create or replace function public.goxion_b2_bloquear_mutacion_atribucion()
returns trigger language plpgsql security definer set search_path='' as $$
declare v_id uuid; v_periodo date;
begin
 v_id=case when tg_op='INSERT' then new.cliente_id else old.cliente_id end;
 v_periodo=case when tg_op='INSERT' then new.periodo else old.periodo end;
 perform 1 from public.clientes where id=v_id for update;
 if not found then raise exception 'ATRIBUCION_CLIENTE_NO_EXISTE';end if;
 if exists(select 1 from public.goxion_b2_ciclos where cliente_id=v_id and periodo=v_periodo) then
   if tg_op<>'INSERT' or not exists(
     select 1
     from public.goxion_b2_ciclos c
     join public.clientes cl on cl.id=c.cliente_id and cl.periodo_pendiente=c.periodo
     join public.goxion_b2_regimen_cliente r on r.cliente_id=c.cliente_id and r.activo
     join public.cliente_accesos a on a.id=new.cliente_acceso_id and a.cliente_id=c.cliente_id and a.activo
     join public.cliente_servicios s on s.id=a.cliente_servicio_id and s.cliente_id=c.cliente_id and s.activo and s.alta_independiente
     join public.goxion_calendario_accesos cal on cal.cliente_acceso_id=a.id and cal.estado='verificado'
     where c.cliente_id=v_id and c.periodo=v_periodo and c.estado='pendiente'
       and s.alta_fecha_solicitada is not null
       and cal.cobertura_hasta>=v_periodo and cal.cobertura_hasta<(v_periodo+interval '1 month')::date
       and not exists(select 1 from public.goxion_b2_cargos b where b.cliente_acceso_id=a.id and b.periodo=v_periodo)
       -- Los beneficios de una contratación añadida únicamente amplían la
       -- atribución elegible: nunca redistribuyen una asignación anterior.
       and new.fuente in ('especial','programado') and new.bloqueo_lealtad_centavos=0
       and not exists(select 1 from public.beneficio_aplicaciones ba
          where ba.beneficio_id=new.referencia_id and ba.cliente_id=v_id
            and ba.periodo=v_periodo and ba.estado='consumido')
   ) then raise exception 'ATRIBUCION_CICLO_INMUTABLE';end if;
 end if;
 if tg_op='UPDATE' and (new.cliente_id is distinct from old.cliente_id or new.periodo is distinct from old.periodo) then
   raise exception 'ATRIBUCION_NO_TRANSFERIBLE';end if;
 if tg_op='DELETE' then return old; end if;
 return new;
end $$;

-- Una sola transacción desde el Admin: alta + fecha + obligación (si B2
-- tiene un ciclo abierto). Para fecha única/activación inicial, el
-- componente histórico de calendario mantiene su flujo y contrato.
create or replace function public.goxion_alta_servicio_fecha_admin_v1(
 p_operacion_id uuid,p_cliente_id uuid,p_servicio_id uuid,p_precio numeric,
 p_fecha date,p_dia_corte smallint,p_actor text
) returns jsonb
language plpgsql security invoker set search_path=''
as $$
declare
 v_cliente public.clientes%rowtype;
 v_ciclo public.goxion_b2_ciclos%rowtype;
 v_res jsonb; v_acceso uuid; v_n int; v_unidades jsonb;
 v_intencion_fecha date; v_intencion_dia smallint;
 v_cal public.goxion_calendario_accesos%rowtype;
 v_antes jsonb; v_despues jsonb; v_a jsonb; v_f jsonb;
 v_vence date; v_base int; v_comercial int:=0; v_lealtad int:=0;
 v_monto_previo bigint; v_delta bigint; v_lealtad_delta bigint; v_lealtad_vigente int;
 v_hoy date:=(now() at time zone 'America/Merida')::date;
 v_siguiente date; v_futuro boolean; v_cargo uuid;
begin
 if p_fecha is null or p_dia_corte is null or p_dia_corte not between 1 and 31
    or length(btrim(coalesce(p_actor,''))) not between 3 and 120 then
   raise exception 'ALTA_DATOS_INVALIDOS';end if;
 -- Mismo bloqueo y orden que aprobar_abono y preparar_ciclo.
 select * into v_cliente from public.clientes where id=p_cliente_id for update;
 if not found then raise exception 'ALTA_CLIENTE_NO_EXISTE';end if;
 -- Replay permanente de una contratación finalizada: no volver a insertar
 -- ni reescribir su fecha tras una renovación, un pago o un cambio de periodo.
 if exists(select 1 from public.cliente_servicios where id=p_operacion_id) then
   v_res:=public.goxion_alta_servicio_admin_v1(p_operacion_id,p_cliente_id,p_servicio_id,p_precio);
   select alta_fecha_solicitada,alta_dia_solicitado into v_intencion_fecha,v_intencion_dia
     from public.cliente_servicios where id=p_operacion_id;
   if v_intencion_fecha is not null then
     if v_intencion_fecha is distinct from p_fecha or v_intencion_dia is distinct from p_dia_corte then
       raise exception 'ALTA_CLAVE_REUTILIZADA';end if;
     return v_res||jsonb_build_object('fecha_confirmada',true);
   end if;
 end if;

 select * into v_ciclo from public.goxion_b2_ciclos c
 where c.cliente_id=p_cliente_id and c.periodo=v_cliente.periodo_pendiente
   and c.estado='pendiente' for update;
 if not found or not exists(select 1 from public.goxion_b2_regimen_cliente
       where cliente_id=p_cliente_id and activo and periodo_inicio<=v_ciclo.periodo) then
   -- No se altera el alta inicial ni el régimen fecha única.
   return public.goxion_alta_servicio_admin_v1(p_operacion_id,p_cliente_id,p_servicio_id,p_precio);
 end if;

 if exists(select 1 from public.pagos p where p.cliente_id=p_cliente_id and p.estado in ('pagado','revision')
         and public.goxion_periodo_pago_canonico(p.periodo)=v_ciclo.periodo)
    or exists(select 1 from public.pagos_parciales p where p.cliente_id=p_cliente_id and p.periodo=v_ciclo.periodo and p.activo)
    or exists(select 1 from public.goxion_b2_cargos b where b.cliente_id=p_cliente_id and b.periodo<>v_ciclo.periodo and not b.liquidado)
 then raise exception 'ALTA_B2_CONFLICTO_FINANCIERO';end if;
 -- Una revisión B2 se refiere a IDs concretos; no se altera ese comprobante.
 -- Una revisión global no es equivalente y mantiene el bloqueo original.
 if v_cliente.pago_en_revision and not exists(select 1 from public.goxion_b2_comprobantes
       where ciclo_id=v_ciclo.id and cliente_id=p_cliente_id and estado='reportado') then
    raise exception 'ALTA_B2_CONFLICTO_FINANCIERO';end if;

 v_siguiente:=(v_ciclo.periodo+interval '1 month')::date;
 if p_fecha<v_hoy or p_fecha<v_ciclo.periodo or p_fecha>=(v_siguiente+interval '1 month')::date then
   raise exception 'ALTA_B2_FECHA_INVALIDA';end if;
 v_futuro:=p_fecha>=v_siguiente;
 v_vence:=public.goxion_b2_vencimiento_periodo(p_fecha,p_dia_corte,
    case when v_futuro then v_siguiente else v_ciclo.periodo end);
 if v_vence is distinct from p_fecha then raise exception 'ALTA_B2_FECHA_INVALIDA';end if;

 -- No dejar sin atención un acceso anterior ausente del ciclo. Una
 -- incorporación futura ya registrada por este escritor es la excepción.
 if exists(
   select 1 from public.cliente_accesos a
   join public.cliente_servicios s on s.id=a.cliente_servicio_id and s.activo
   left join public.goxion_calendario_accesos cal on cal.cliente_acceso_id=a.id
   where a.cliente_id=p_cliente_id and a.activo
     and not exists(select 1 from public.goxion_b2_cargos b
        where b.ciclo_id=v_ciclo.id and b.cliente_acceso_id=a.id)
     and not (s.alta_independiente and s.alta_fecha_solicitada is not null
       and coalesce(cal.estado='verificado' and cal.cobertura_hasta>=v_siguiente
         and cal.cobertura_hasta<(v_siguiente+interval '1 month')::date,false))
 ) then raise exception 'ALTA_B2_ANTERIOR_REQUIERE_REVISION';end if;

 -- Fijar la situación anterior con el cotizador de beneficios existente.
 -- Una diferencia ajena a esta alta requiere revisión, sin alta parcial.
 v_antes:=public.goxion_b2_validar_atribuciones(p_cliente_id,v_ciclo.periodo);
 if v_antes->>'ok' is distinct from 'true' or v_antes->>'conciliado' is distinct from 'true' then
   raise exception 'ALTA_B2_BENEFICIOS_REQUIEREN_REVISION';end if;

 v_res:=public.goxion_alta_servicio_admin_v1(p_operacion_id,p_cliente_id,p_servicio_id,p_precio);
 if v_res->>'repetida'='true' then
   -- No inferir descuentos históricos de una alta preexistente sin snapshot.
   raise exception 'ALTA_B2_ANTERIOR_REQUIERE_REVISION';end if;
 update public.cliente_servicios set alta_fecha_solicitada=p_fecha,alta_dia_solicitado=p_dia_corte
   where id=p_operacion_id;
 -- Este flujo es una contratación individual del catálogo actual. No inventa
 -- un reparto de precios entre componentes de un combo no conciliado.
 select count(*) into v_n from public.cliente_accesos where cliente_servicio_id=p_operacion_id and activo;
 if v_n<>1 or p_precio<=0 or round(p_precio*100)<>p_precio*100 then raise exception 'ALTA_B2_ACCESOS_REQUIEREN_REVISION';end if;
 select id into v_acceso from public.cliente_accesos where cliente_servicio_id=p_operacion_id and activo;
 v_base:=round(p_precio*100)::int;
 select * into v_cal from public.goxion_calendario_accesos where cliente_acceso_id=v_acceso;
 if found and v_cal.estado='verificado' then
   if v_cal.cobertura_hasta is distinct from p_fecha or v_cal.dia_corte is distinct from p_dia_corte
      or v_cal.precio_centavos is distinct from v_base then raise exception 'ALTA_CLAVE_REUTILIZADA';end if;
 else
   v_unidades:=jsonb_build_array(jsonb_build_object('acceso_id',v_acceso,
      'cobertura_hasta',p_fecha,'dia_corte',p_dia_corte,'precio_centavos',v_base,'confirmado',true));
   perform public.goxion_guardar_calendario_contrato_borrador(p_operacion_id,v_unidades,p_actor);
   select * into strict v_cal from public.goxion_calendario_accesos where cliente_acceso_id=v_acceso;
 end if;
 v_despues:=public.goxion_b2_fuentes_comerciales(p_cliente_id,v_ciclo.periodo);
 if v_despues->>'ok' is distinct from 'true'
   or (v_despues->>'subtotal_centavos')::bigint is distinct from (v_antes->>'subtotal_centavos')::bigint+v_base
   or (v_despues->>'base_bloqueada_lealtad_centavos')::bigint is distinct from (v_antes->>'base_bloqueada_lealtad_centavos')::bigint
 then raise exception 'ALTA_B2_BENEFICIOS_REQUIEREN_REVISION';end if;

 -- Nunca retirar una asignación que ya existe, aun si el acceso está pagado.
 if exists(
   select 1 from jsonb_array_elements(v_antes->'fuentes') a
   where not exists(select 1 from jsonb_array_elements(v_despues->'fuentes') f
      where f->>'fuente'=a->>'fuente' and f->>'referencia_id'=a->>'referencia_id'
        and (f->>'monto_centavos')::bigint >=(a->>'monto_centavos')::bigint)
 ) then raise exception 'ALTA_B2_BENEFICIOS_REQUIEREN_REVISION';end if;

 -- El motor calcula el incremento de cada beneficio. Atribuir sólo esa
 -- diferencia al nuevo acceso (por ejemplo, el incremento de un cupón 10%).
 -- Los beneficios congelados y las imputaciones anteriores quedan intactos.
 for v_f in select value from jsonb_array_elements(v_despues->'fuentes') loop
   select coalesce(sum(a.monto_centavos),0) into v_monto_previo
   from public.goxion_b2_atribuciones_comerciales a
   where a.cliente_id=p_cliente_id and a.periodo=v_ciclo.periodo
     and a.fuente=v_f->>'fuente' and a.referencia_id=(v_f->>'referencia_id')::uuid;
   v_delta:=(v_f->>'monto_centavos')::bigint-v_monto_previo;
   if v_delta=0 then continue;end if;
   if v_delta<0 or v_futuro or v_f->>'fuente' not in ('especial','programado')
     or (jsonb_array_length(coalesce(v_f->'servicios_destino','[]'::jsonb))>0
       and not (v_f->'servicios_destino' ? p_operacion_id::text))
     or (v_f->>'origen'='bienvenida' and not exists(select 1 from public.servicios where id=p_servicio_id and coalesce(bienvenida_elegible,true)))
     or v_comercial+v_delta>=v_base
     or exists(select 1 from public.beneficio_aplicaciones ba where ba.beneficio_id=(v_f->>'referencia_id')::uuid
       and ba.cliente_id=p_cliente_id and ba.periodo=v_ciclo.periodo and ba.estado='consumido')
   then raise exception 'ALTA_B2_BENEFICIOS_REQUIEREN_REVISION';end if;
   insert into public.goxion_b2_atribuciones_comerciales(cliente_id,periodo,fuente,referencia_id,cliente_acceso_id,
      monto_centavos,bloqueo_lealtad_centavos,justificacion,validado_por)
   values(p_cliente_id,v_ciclo.periodo,v_f->>'fuente',(v_f->>'referencia_id')::uuid,v_acceso,
      v_delta,0,'Incremento conciliado por nueva contratación independiente',p_actor);
   v_comercial:=v_comercial+v_delta::int;
 end loop;
 v_a:=public.goxion_b2_validar_atribuciones(p_cliente_id,v_ciclo.periodo);
 if v_a->>'ok' is distinct from 'true' or v_a->>'conciliado' is distinct from 'true' then
   raise exception 'ALTA_B2_BENEFICIOS_REQUIEREN_REVISION';end if;

 if v_futuro then
   -- La fecha de renovación del siguiente mes se conserva para el escritor
   -- canónico que se ejecuta al liquidar este ciclo. No adelantar el cobro.
   return v_res||jsonb_build_object('fecha_confirmada',true,'codigo','ALTA_B2_PROXIMO_CICLO');
 end if;
 -- Incremento de lealtad exacto del motor (redondea a pesos), con el
 -- porcentaje congelado del ciclo; no repartir el residuo a cargos viejos.
 v_lealtad_delta:=(v_despues->>'lealtad_oficial_centavos')::bigint-(v_antes->>'lealtad_oficial_centavos')::bigint;
 v_lealtad:=round(v_base*v_ciclo.porcentaje_lealtad::numeric/100)::int;
 if v_ciclo.porcentaje_lealtad=0 then v_lealtad:=0;
 elsif not v_ciclo.lealtad_perdida and abs(v_lealtad_delta-v_lealtad)<100
        and v_lealtad_delta>=0 then v_lealtad:=v_lealtad_delta::int;
 end if;
 v_lealtad_vigente:=case when v_ciclo.lealtad_perdida then 0 else v_lealtad end;
 if v_lealtad_vigente+v_comercial>=v_base then raise exception 'ALTA_B2_BENEFICIOS_REQUIEREN_REVISION';end if;
 -- Inserción exclusivamente del acceso nuevo. Nada se actualiza en los
 -- otros cargos, comprobantes, pagos, prórrogas, mora o racha.
 insert into public.goxion_b2_cargos(ciclo_id,cliente_id,cliente_servicio_id,cliente_acceso_id,
    periodo,fecha_vencimiento,calendario_revision,base_centavos,descuento_comercial_centavos,
    descuento_original_centavos,descuento_vigente_centavos,principal_pendiente_centavos,mora_calculada_hasta)
 values(v_ciclo.id,p_cliente_id,p_operacion_id,v_acceso,v_ciclo.periodo,v_vence,v_cal.revision,v_base,v_comercial,
    v_lealtad,v_lealtad_vigente,v_base-v_comercial-v_lealtad_vigente,v_vence)
 returning id into v_cargo;
 return v_res||jsonb_build_object('fecha_confirmada',true,'codigo','ALTA_B2_CARGO_PREPARADO',
    'cargo_id',v_cargo,'ciclo_id',v_ciclo.id);
end $$;
revoke all on function public.goxion_alta_servicio_fecha_admin_v1(uuid,uuid,uuid,numeric,date,smallint,text) from public,anon,authenticated;
grant execute on function public.goxion_alta_servicio_fecha_admin_v1(uuid,uuid,uuid,numeric,date,smallint,text) to service_role;

-- La prueba de cierre con beneficios detectó una referencia antigua del
-- aprobador canónico: intenta leer columnas de consumo en la tabla de
-- adquisición (no en la de aplicaciones). PostgreSQL resuelve esa consulta
-- aun cuando el beneficio actual no es una promoción. Corregir sólo el
-- nombre de relación; preservar toda la función vigente, firma y permisos.
do $fix$
declare
 d text:=pg_get_functiondef('public.goxion_b2_aprobar_abono(uuid,uuid,integer,integer,uuid,text)'::regprocedure);
 old_ref text:='from public.promocion_adquisiciones a';
 new_ref text:='from public.promocion_adquisicion_aplicaciones a';
begin
 if position(old_ref in d)>0 then
   if (length(d)-length(replace(d,old_ref,'')))/length(old_ref)<>1
      or d !~ 'from public\.promocion_adquisiciones a\s+where a\.adquisicion_id=v_item\.referencia_id'
   then raise exception 'ALTA_B2_APROBADOR_VERSION_NO_CONCILIADA';end if;
   execute replace(d,old_ref,new_ref);
 elsif position(new_ref in d)=0 then
   raise exception 'ALTA_B2_APROBADOR_VERSION_NO_CONCILIADA';
 end if;
end $fix$;
