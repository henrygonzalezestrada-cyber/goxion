BEGIN;
CREATE TEMP TABLE clientes (LIKE public.clientes INCLUDING DEFAULTS INCLUDING CONSTRAINTS);
CREATE TEMP TABLE servicios (LIKE public.servicios INCLUDING DEFAULTS INCLUDING CONSTRAINTS);
CREATE TEMP TABLE cliente_servicios (LIKE public.cliente_servicios INCLUDING DEFAULTS INCLUDING CONSTRAINTS);
CREATE TEMP TABLE cliente_accesos (LIKE public.cliente_accesos INCLUDING DEFAULTS INCLUDING CONSTRAINTS);
CREATE TEMP TABLE servicio_componentes (LIKE public.servicio_componentes INCLUDING DEFAULTS INCLUDING CONSTRAINTS);
ALTER TABLE pg_temp.cliente_servicios ADD COLUMN alta_independiente boolean not null default false;
CREATE UNIQUE INDEX qa_altas_pk ON pg_temp.cliente_servicios(id);
CREATE UNIQUE INDEX qa_altas_legacy ON pg_temp.cliente_servicios(cliente_id,nombre) where not alta_independiente;
CREATE UNIQUE INDEX qa_altas_slots ON pg_temp.cliente_accesos(cliente_servicio_id,servicio_id,ordinal);
CREATE FUNCTION pg_temp.goxion_legal_estado_acceso(uuid) RETURNS jsonb LANGUAGE sql AS $$select '{"bloquea_operaciones":false}'::jsonb$$;
CREATE OR REPLACE FUNCTION pg_temp.goxion_sync_cliente_accesos()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'pg_temp'
AS $function$
declare
  v_type text;
  v_qty int := 1;
  v_multiplier text;
  v_comp record;
  v_i int;
begin
  -- Si la contratación se desactiva, sus accesos también.
  if new.activo is not true then
    update pg_temp.cliente_accesos
    set activo=false, updated_at=now()
    where cliente_servicio_id=new.id and activo=true;
    return new;
  end if;

  -- Contratos legacy sin servicio_id pueden tener accesos ya materializados.
  -- Una edición de monto/nombre/estado no debe destruirlos.
  if new.servicio_id is null then
    return new;
  end if;

  if tg_op='UPDATE' then
    update pg_temp.cliente_accesos
    set activo=false, updated_at=now()
    where cliente_servicio_id=new.id;
  end if;

  select tipo_producto into v_type
  from pg_temp.servicios
  where id=new.servicio_id;

  if v_type='combo' then
    for v_comp in
      select servicio_componente_id,cantidad
      from pg_temp.servicio_componentes
      where servicio_padre_id=new.servicio_id
      order by servicio_componente_id
    loop
      for v_i in 1..greatest(1,least(20,v_comp.cantidad)) loop
        insert into pg_temp.cliente_accesos(
          cliente_servicio_id,cliente_id,servicio_id,ordinal,modo_config,activo
        ) values(
          new.id,new.cliente_id,v_comp.servicio_componente_id,v_i,'heredado',true
        )
        on conflict (cliente_servicio_id,servicio_id,ordinal)
        do update set cliente_id=excluded.cliente_id, activo=true, updated_at=now();
      end loop;
    end loop;
  elsif v_type='individual' then
    v_multiplier := coalesce(
      substring(coalesce(new.nombre,'') from '(?i)\\([[:space:]]*x[[:space:]]*([0-9]+)[[:space:]]*\\)[[:space:]]*$'),
      substring(coalesce(new.nombre,'') from '(?i)[[:space:]]+x[[:space:]]*([0-9]+)[[:space:]]*$')
    );
    if v_multiplier is not null then
      v_qty := greatest(1,least(20,v_multiplier::int));
    end if;

    for v_i in 1..v_qty loop
      insert into pg_temp.cliente_accesos(
        cliente_servicio_id,cliente_id,servicio_id,ordinal,cuenta_id,modo_config,activo
      ) values(
        new.id,new.cliente_id,new.servicio_id,v_i,
        case when v_qty=1 then new.cuenta_id else null end,
        'heredado',true
      )
      on conflict (cliente_servicio_id,servicio_id,ordinal)
      do update set cliente_id=excluded.cliente_id, activo=true, updated_at=now();
    end loop;
  end if;

  return new;
end;
$function$
;
CREATE TRIGGER qa_altas_sync AFTER INSERT OR UPDATE OF cliente_id,servicio_id,nombre,activo ON pg_temp.cliente_servicios FOR EACH ROW EXECUTE FUNCTION pg_temp.goxion_sync_cliente_accesos();
create or replace function pg_temp.goxion_alta_servicio_admin_v1(
  p_operacion_id uuid, p_cliente_id uuid, p_servicio_id uuid, p_precio numeric
) returns jsonb
language plpgsql security invoker set search_path = ''
as $$
declare
  v_cliente pg_temp.clientes%rowtype;
  v_catalogo pg_temp.servicios%rowtype;
  v_contrato pg_temp.cliente_servicios%rowtype;
  v_repetida boolean := false;
begin
  if p_operacion_id is null or p_cliente_id is null or p_servicio_id is null
     or p_precio is null or p_precio < 0 then
    raise exception 'ALTA_DATOS_INVALIDOS';
  end if;

  -- Serializa altas para una ficha, incluso desde dos sesiones de Admin.
  select * into v_cliente from pg_temp.clientes where id=p_cliente_id for update;
  if not found then raise exception 'ALTA_CLIENTE_NO_EXISTE'; end if;
  if v_cliente.estado='suspendido' then raise exception 'ALTA_CLIENTE_SUSPENDIDO'; end if;
  if (pg_temp.goxion_legal_estado_acceso(p_cliente_id)->>'bloquea_operaciones')::boolean is true then
    raise exception 'ALTA_TERMINOS_RECHAZADOS';
  end if;

  select * into v_contrato from pg_temp.cliente_servicios where id=p_operacion_id;
  if found then
    if not v_contrato.alta_independiente or v_contrato.cliente_id<>p_cliente_id
       or v_contrato.servicio_id is distinct from p_servicio_id
       or v_contrato.monto is distinct from p_precio or not v_contrato.activo then
      raise exception 'ALTA_CLAVE_REUTILIZADA';
    end if;
    v_repetida := true;
  else
    select * into v_catalogo from pg_temp.servicios
      where id=p_servicio_id and activo is true for share;
    if not found then raise exception 'ALTA_SERVICIO_NO_DISPONIBLE'; end if;
    if v_catalogo.precio is distinct from p_precio then raise exception 'ALTA_PRECIO_CAMBIO'; end if;
    -- Respeta el límite vigente del lector de calendarios; no crea un contrato
    -- que el flujo de Admin no pueda configurar (no es un límite por plataforma).
    if (select count(*) from pg_temp.cliente_servicios where cliente_id=p_cliente_id and activo)>=31 then
      raise exception 'ALTA_LIMITE_CALENDARIO';
    end if;

    insert into pg_temp.cliente_servicios(id,cliente_id,servicio_id,nombre,monto,activo,
       correo_login,perfil_nombre,perfil_pin,alta_independiente)
    values(p_operacion_id,p_cliente_id,p_servicio_id,v_catalogo.nombre,v_catalogo.precio,true,
       '','','',true)
    returning * into v_contrato;
    -- El trigger existente materializa los accesos reales. No se replica
    -- la asignación de cuenta madre, precio por acceso ni el motor financiero.
  end if;

  return jsonb_build_object('ok',true,'repetida',v_repetida,'servicio',
    jsonb_build_object('id',v_contrato.id,'cliente_id',v_contrato.cliente_id,
      'servicio_id',v_contrato.servicio_id,'nombre',v_contrato.nombre,'monto',v_contrato.monto));
end
$$;


DO $qa$
DECLARE cid uuid:=gen_random_uuid(); sid uuid; initial uuid; a uuid:=gen_random_uuid(); b uuid:=gen_random_uuid(); v jsonb;
BEGIN
 INSERT INTO pg_temp.servicios(nombre,precio,costo,cuentas,limite,tipo_producto,modo_acceso,activo) values('QA YOUTUBE',79,0,3,5,'individual','invitacion',true) returning id into sid;
 INSERT INTO pg_temp.clientes(id,clave,folio,nombre,dia_pago,estado,periodo_pendiente,pagos_puntuales) values(cid,'QA001','QA001','TEST',15,'pendiente','2026-12-01',0);
 INSERT INTO pg_temp.cliente_servicios(cliente_id,servicio_id,nombre,monto,activo) values(cid,sid,'QA YOUTUBE',79,true) returning id into initial;
 v=pg_temp.goxion_alta_servicio_admin_v1(a,cid,sid,79);
 IF v->>'repetida'<>'false' OR v->'servicio'->>'id'<>a::text THEN RAISE EXCEPTION 'Alta inicial'; END IF;
 v=pg_temp.goxion_alta_servicio_admin_v1(a,cid,sid,79);
 IF v->>'repetida'<>'true' THEN RAISE EXCEPTION 'Replay'; END IF;
 v=pg_temp.goxion_alta_servicio_admin_v1(b,cid,sid,79);
 IF (SELECT count(*) FROM pg_temp.cliente_servicios WHERE cliente_id=cid AND activo)<>3 OR (SELECT count(*) FROM pg_temp.cliente_accesos WHERE cliente_id=cid AND activo)<>3 THEN RAISE EXCEPTION 'Contratos/accesos'; END IF;
 IF (SELECT sum(monto) FROM pg_temp.cliente_servicios WHERE cliente_id=cid AND activo)<>237 THEN RAISE EXCEPTION 'Precio'; END IF;
 BEGIN
  INSERT INTO pg_temp.cliente_servicios(cliente_id,servicio_id,nombre,monto,activo) values(cid,sid,'QA YOUTUBE',79,true);
  RAISE EXCEPTION 'Guard legacy failed';
 EXCEPTION WHEN unique_violation THEN NULL;
 END;
 BEGIN
  PERFORM pg_temp.goxion_alta_servicio_admin_v1(a,cid,sid,80);
  RAISE EXCEPTION 'Guard replay failed';
 EXCEPTION WHEN others THEN IF sqlerrm<>'ALTA_CLAVE_REUTILIZADA' THEN RAISE; END IF;
 END;
END $qa$;
select 'ALTAS_REALES_POSTGRES_TABLAS_TEMPORALES_PASS' as resultado;
ROLLBACK;
