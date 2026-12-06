-- GOXION · altas explícitas e independientes desde Admin.
-- Preserva la protección de escritores históricos y el ID de cada contrato.
-- No reescribe nombres, importes, accesos, calendarios ni obligaciones existentes.
alter table public.cliente_servicios
  add column if not exists alta_independiente boolean not null default false;

drop index if exists public.uq_cliente_servicio_nombre;
create unique index if not exists uq_cliente_servicio_nombre_legacy
  on public.cliente_servicios (cliente_id, nombre)
  where not alta_independiente;

-- La clave de intención ES el PK del contrato. Ningún reintento puede
-- crear otro contrato; los contratos adicionales requieren otra clave.
create or replace function public.goxion_alta_servicio_admin_v1(
  p_operacion_id uuid, p_cliente_id uuid, p_servicio_id uuid, p_precio numeric
) returns jsonb
language plpgsql security invoker set search_path = ''
as $$
declare
  v_cliente public.clientes%rowtype;
  v_catalogo public.servicios%rowtype;
  v_contrato public.cliente_servicios%rowtype;
  v_repetida boolean := false;
begin
  if p_operacion_id is null or p_cliente_id is null or p_servicio_id is null
     or p_precio is null or p_precio < 0 then
    raise exception 'ALTA_DATOS_INVALIDOS';
  end if;

  -- Serializa altas para una ficha, incluso desde dos sesiones de Admin.
  select * into v_cliente from public.clientes where id=p_cliente_id for update;
  if not found then raise exception 'ALTA_CLIENTE_NO_EXISTE'; end if;
  if v_cliente.estado='suspendido' then raise exception 'ALTA_CLIENTE_SUSPENDIDO'; end if;
  if (public.goxion_legal_estado_acceso(p_cliente_id)->>'bloquea_operaciones')::boolean is true then
    raise exception 'ALTA_TERMINOS_RECHAZADOS';
  end if;

  select * into v_contrato from public.cliente_servicios where id=p_operacion_id;
  if found then
    if not v_contrato.alta_independiente or v_contrato.cliente_id<>p_cliente_id
       or v_contrato.servicio_id is distinct from p_servicio_id
       or v_contrato.monto is distinct from p_precio or not v_contrato.activo then
      raise exception 'ALTA_CLAVE_REUTILIZADA';
    end if;
    v_repetida := true;
  else
    select * into v_catalogo from public.servicios
      where id=p_servicio_id and activo is true for share;
    if not found then raise exception 'ALTA_SERVICIO_NO_DISPONIBLE'; end if;
    if v_catalogo.precio is distinct from p_precio then raise exception 'ALTA_PRECIO_CAMBIO'; end if;
    -- Respeta el límite vigente del lector de calendarios; no crea un contrato
    -- que el flujo de Admin no pueda configurar (no es un límite por plataforma).
    if (select count(*) from public.cliente_servicios where cliente_id=p_cliente_id and activo)>=31 then
      raise exception 'ALTA_LIMITE_CALENDARIO';
    end if;

    insert into public.cliente_servicios(id,cliente_id,servicio_id,nombre,monto,activo,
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

revoke all on function public.goxion_alta_servicio_admin_v1(uuid,uuid,uuid,numeric) from public,anon,authenticated;
grant execute on function public.goxion_alta_servicio_admin_v1(uuid,uuid,uuid,numeric) to service_role;
