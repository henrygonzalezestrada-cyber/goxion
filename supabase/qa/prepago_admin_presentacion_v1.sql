-- QA ONLY: canonical package contract and projection for Admin.
-- Public name reserved for the single existing authenticated Edge action.
create or replace function public.goxion_admin_adquirir_prepago_v1(
 p_cliente_id uuid,p_promocion_id uuid,p_fecha_contratacion date,p_operation_id uuid,p_revision integer
) returns jsonb language sql security invoker set search_path='' as $f$
 select goxion_motor.admin_adquirir_prepago_qa_v1(p_cliente_id,p_promocion_id,p_fecha_contratacion,p_revision,p_operation_id)
        ||jsonb_build_object('modelo_cobro','prepago_v1');
$f$;
revoke all on function public.goxion_admin_adquirir_prepago_v1(uuid,uuid,date,uuid,integer) from public,anon,authenticated;
grant execute on function public.goxion_admin_adquirir_prepago_v1(uuid,uuid,date,uuid,integer) to service_role;

-- Read-only projection; preserve ordinary balance and its invariant for
-- the existing B2/legacy consumers. New consumers display the separate pack
-- rows and the explicit combined figure, never turn packs into monthly debt.
create or replace function goxion_motor.anexar_prepagos_estado_v1(p_cliente uuid,p_hoy date,p_base jsonb)
returns jsonb language plpgsql stable security invoker set search_path='' as $f$
declare a record; q jsonb; filas jsonb:='[]'; ids jsonb; total bigint:=0; pens bigint; i bigint;
begin
 if p_base->>'ok' is distinct from 'true' then return p_base;end if;
 for a in select id,nombre_snapshot,condiciones_snapshot
 from public.promocion_adquisiciones where cliente_id=p_cliente and estado='activa'
  and condiciones_snapshot->>'modelo_cobro'='prepago_v1' order by id loop
  q:=goxion_motor.cotizar_prepago_adquisicion_v1(p_cliente,a.id,p_hoy);
  select coalesce(jsonb_agg(cliente_servicio_id order by cliente_servicio_id),'[]') into ids
  from public.promocion_adquisicion_items where adquisicion_id=a.id and activo;
  pens:=coalesce((q->>'exigible_hoy_centavos')::bigint,0);total:=total+pens;
  filas:=filas||jsonb_build_array(q||jsonb_build_object('nombre',a.nombre_snapshot,'contratos',ids));
 end loop;
 if jsonb_array_length(filas)=0 then return p_base;end if;
 i:=coalesce((p_base->>'total_pendiente_centavos')::bigint,0);
 return p_base||jsonb_build_object('prepagos',filas,'total_prepago_pendiente_centavos',total,
  'total_con_prepagos_centavos',i+total,'total_ordinario_centavos',i);
end $f$;
revoke all on function goxion_motor.anexar_prepagos_estado_v1(uuid,date,jsonb) from public,anon,authenticated;
grant execute on function goxion_motor.anexar_prepagos_estado_v1(uuid,date,jsonb) to service_role;

do $patch$
declare f text; old text;
begin
 f:=pg_get_functiondef('public.goxion_hibrido_contrato_unico_v1(uuid,date)'::regprocedure);
 old:='return v_global || jsonb_build_object(';
 if length(f)-length(replace(f,old,''))<>length(old) then raise exception 'PREPAGO_ESTADO_GLOBAL_ANCLA';end if;
 f:=replace(f,old,'return goxion_motor.anexar_prepagos_estado_v1(p_cliente_id,p_hoy,v_global || jsonb_build_object(');
 old:=$a$'transicion_requiere_revision',coalesce((v_plan->>'requiere_revision')::boolean,true),
     'version','hibrido-contrato-unico-v1'
   );
 end if;$a$;
 if length(f)-length(replace(f,old,''))<>length(old) then raise exception 'PREPAGO_ESTADO_GLOBAL_CIERRE_ANCLA';end if;
 f:=replace(f,old,$a$'transicion_requiere_revision',coalesce((v_plan->>'requiere_revision')::boolean,true),
     'version','hibrido-contrato-unico-v1'
   ));
 end if;$a$);
 old:='return v_res;';
 if length(f)-length(replace(f,old,''))<>length(old) then raise exception 'PREPAGO_ESTADO_B2_ANCLA';end if;
 execute replace(f,old,'return goxion_motor.anexar_prepagos_estado_v1(p_cliente_id,p_hoy,v_res);');
end $patch$;
