-- QA ONLY. A prepaid acquisition is an independent obligation, not another
-- monthly access in B2. Its identity is the acquisition, not a calendar row.
-- Run after A1–A3 and prepago_adquisicion_real_v1.sql. Exact version guards.
do $patch$
declare f text; sig text; n integer; actual int; old text; row record;
begin
 for row in select * from (values
  ('public.goxion_b2_iniciar_ciclo(uuid,date)',4),
  ('public.goxion_hibrido_plan_transicion_v1(uuid,date)',2),
  ('public.goxion_hibrido_estado_compatibilidad_v1(uuid,date)',1),
  ('public.goxion_b2_previsualizar_renovaciones(uuid,date)',1),
  ('public.goxion_b2_preparar_renovacion_anticipada_v1(uuid)',4),
  ('public.goxion_b2_desactivar_cliente(uuid,boolean,text,text)',1),
  ('goxion_motor.cerrar_ciclo_b2_ordenado_v1(uuid,uuid)',2)
 ) as t(firma,esperadas)
 loop
  f:=pg_get_functiondef(row.firma::regprocedure);
  old:='s.activo';
  actual:=(length(f)-length(replace(f,old,'')))/length(old);
  if actual<>row.esperadas then raise exception 'PREPAGO_B2_ANCLA % (%)',row.firma,actual;end if;
  execute replace(f,old,old||' and not goxion_motor.es_contrato_prepago_v1(s.id)');
 end loop;
 -- Do not let the ordinary calendar writer overwrite the package anchor.
 f:=pg_get_functiondef('public.goxion_guardar_calendario_contrato_borrador(uuid,jsonb,text)'::regprocedure);
 old:='  select id,cliente_id,monto,activo into contrato';
 if length(f)-length(replace(f,old,''))<>length(old) then raise exception 'PREPAGO_CALENDARIO_ANCLA';end if;
 execute replace(f,old,$a$  if goxion_motor.es_contrato_prepago_v1(p_cliente_servicio_id) then
    raise exception 'PREPAGO_FECHA_PERTENECE_AL_PAQUETE';
  end if;
$a$||old);
 -- Remove the temporary QA-only block once B2 ordinary owners ignore package contracts.
 f:=pg_get_functiondef('goxion_motor.admin_adquirir_prepago_qa_v1(uuid,uuid,date,integer,uuid)'::regprocedure);
 n:=position(' if exists(select 1 from public.goxion_b2_ciclos where cliente_id=p_cliente_id)' in f);
 if n=0 or position('PREPAGO_B2_INTEGRACION_QA_PENDIENTE' in f)<=n then raise exception 'PREPAGO_B2_ADQUISICION_ANCLA';end if;
 old:=substring(f from n for position('PREPAGO_B2_INTEGRACION_QA_PENDIENTE' in f)+length('PREPAGO_B2_INTEGRACION_QA_PENDIENTE'';end if;')-n);
 if old is null or position('PREPAGO_B2_INTEGRACION_QA_PENDIENTE' in old)=0 or position(' if exists(select 1 from public.goxion_b2_ciclos' in old)<>1
  or length(f)-length(replace(f,old,''))<>length(old) then raise exception 'PREPAGO_B2_ADQUISICION_ANCLA';end if;
 execute replace(f,old,'');
end $patch$;
