-- F2: instalación separada de activación comercial. Sin datos nuevos.
-- Ejecutar al final del bundle de F2, antes de exponer la acción Edge.
-- La función privada es el único gate temporal, cerrado hasta F3 y Admin.
create or replace function goxion_motor.prepago_habilitado_v1()
returns boolean language sql stable security invoker set search_path='' as $$ select false $$;
revoke all on function goxion_motor.prepago_habilitado_v1() from public,anon,authenticated;
grant execute on function goxion_motor.prepago_habilitado_v1() to service_role;
do $patch$
declare d text; a text; b text;
begin
 d:=pg_get_functiondef('public.goxion_adquirir_promocion(uuid,uuid,date,uuid,text)'::regprocedure);
 a:=$a$if p.mecanica in ('precio_fijo','combo') and p.duracion_tipo='periodos'
    and p_origen is distinct from 'admin:prepago-qa-v1' then$a$;
 b:=$b$if goxion_motor.prepago_habilitado_v1() and p.mecanica in ('precio_fijo','combo') and p.duracion_tipo='periodos'
    and p_origen is distinct from 'admin:prepago-qa-v1' then$b$;
 if length(d)-length(replace(d,a,''))<>length(a) then raise exception 'PREPAGO_GATE_LEGACY_ANCLA';end if;
 execute replace(d,a,b);
 d:=pg_get_functiondef('goxion_motor.admin_adquirir_prepago_v1(uuid,uuid,date,integer,uuid)'::regprocedure);
 a:='if p_cliente_id is null or p_promocion_id is null or p_fecha is null or not isfinite(p_fecha)';
 b:='if not goxion_motor.prepago_habilitado_v1() then raise exception ''PREPAGO_ACTIVACION_PENDIENTE'';end if;'||chr(10)||' '||a;
 if length(d)-length(replace(d,a,''))<>length(a) then raise exception 'PREPAGO_GATE_ALTA_ANCLA';end if;
 execute replace(d,a,b);
end $patch$;
