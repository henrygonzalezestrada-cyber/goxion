-- Candidato para QA. El archivo documental lee las capturas confirmadas.
-- Conserva las referencias y el contenido de los recibos ordinarios existentes.
alter function goxion_documentos.movimientos(uuid) rename to movimientos_ordinarios;

create function goxion_documentos.capturas_paquete(p_cliente uuid)
returns table(ref text,periodo date,fecha date,centavos bigint,mora bigint,partidas jsonb,refs_ordinarias text[])
language sql stable set search_path='' as $$
 with capturas as (
   select e.operation_id,e.periodo,e.fecha_pago,e.monto_centavos,e.resultado,
     case when jsonb_typeof(e.resultado->'operaciones')='array' then e.resultado->'operaciones' else '[]'::jsonb end as ops,
     case when jsonb_typeof(e.resultado->'asignaciones')='array' then e.resultado->'asignaciones' else '[]'::jsonb end as asignaciones,
     case when e.resultado->>'mora_centavos' ~ '^[0-9]{1,10}$' then (e.resultado->>'mora_centavos')::bigint end as mora
   from public.goxion_admin_pagos_externos_v1 e
   where e.cliente_id=p_cliente and e.monto_centavos>0
     and e.resultado->'asignaciones' @> '[{"origen_tipo":"prepago"}]'::jsonb
     and e.resultado @> jsonb_build_object('ok',true,'operation_id',e.operation_id,'periodo_pagado',e.periodo,'monto_centavos',e.monto_centavos)
 ), operaciones as (
   select c.*,j.value as op,count(*) over(partition by j.value->>'operation_id') as usos
   from capturas c cross join lateral jsonb_array_elements(c.ops) j
 ), ordinarios as materialized (
   select * from goxion_documentos.movimientos_ordinarios(p_cliente)
 ), lineas as (
   select c.operation_id,c.periodo,c.fecha_pago,c.monto_centavos as total,c.mora,
     jsonb_array_length(c.asignaciones) as cantidad,o.operation_id as aplicacion,o.origen_tipo,o.origen_id,o.monto_centavos,
     h.ref as ref_ordinaria,
     case o.origen_tipo when 'prepago' then case when o.saldo_resultante_centavos=0 then 'Paquete · ' else 'Abono a paquete · ' end||a.nombre_snapshot
       when 'mensual' then case when o.saldo_resultante_centavos=0 then 'Mensualidad' else 'Abono a mensualidad' end
       when 'acceso' then 'Acceso · vence '||b.fecha_vencimiento::text end as concepto
   from operaciones c
   join goxion_motor.operaciones_contables_v1 o on o.cliente_id=p_cliente and o.periodo=c.periodo
     and o.operation_id::text=c.op->>'operation_id' and o.fecha_snapshot=c.fecha_pago
     and c.op @> jsonb_build_object('origen_id',o.origen_id,'monto_centavos',o.monto_centavos)
     and o.respuesta @> jsonb_build_object('ok',true,'solo_qa',false,'contabilidad_real_actualizada',true,
           'operation_id',o.operation_id,'saldo_restante_centavos',o.saldo_resultante_centavos)
     and o.monto_centavos>0 and o.saldo_resultante_centavos=o.saldo_esperado_centavos-o.monto_centavos and o.saldo_resultante_centavos>=0
     and c.asignaciones @> jsonb_build_array(jsonb_build_object('origen_tipo',o.origen_tipo,'origen_id',o.origen_id,
           'monto_centavos',o.monto_centavos,'saldo_esperado_centavos',o.saldo_esperado_centavos))
   left join public.promocion_adquisiciones a on o.origen_tipo='prepago' and a.id=o.origen_id and a.cliente_id=p_cliente
     and a.condiciones_snapshot->>'modelo_cobro'='prepago_v1'
   left join public.goxion_b2_cargos b on o.origen_tipo='acceso' and b.id=o.origen_id and b.cliente_id=p_cliente and b.periodo=c.periodo
   left join public.pagos_parciales p on o.origen_tipo='mensual' and o.saldo_resultante_centavos>0
     and p.cliente_id=p_cliente and p.operation_id=o.operation_id
   left join ordinarios h on h.periodo=c.periodo and h.centavos=o.monto_centavos and
     case when o.origen_tipo='acceso' then h.ref='b2-abono:'||o.operation_id
       when o.origen_tipo='mensual' and o.saldo_resultante_centavos>0 then h.ref='parcial:'||p.id
       when o.origen_tipo='mensual' then h.ref like 'pago:%' and h.fecha=c.fecha_pago and o.origen_id=p_cliente
         and o.respuesta->'acreditacion_original'->>'acreditada_global'='true' else false end
   where c.usos=1 and jsonb_array_length(c.ops)=jsonb_array_length(c.asignaciones)
     and c.mora between 0 and c.monto_centavos
 )
 select 'captura:'||l.operation_id,l.periodo,l.fecha_pago,l.total,l.mora,
   jsonb_agg(jsonb_build_object('tipo',l.origen_tipo,'concepto',l.concepto,'centavos',l.monto_centavos) order by l.origen_tipo,l.origen_id),
   array_agg(l.ref_ordinaria) filter(where l.ref_ordinaria is not null)
 from lineas l
 group by l.operation_id,l.periodo,l.fecha_pago,l.total,l.mora,l.cantidad
 having count(*)=l.cantidad and count(distinct l.aplicacion)=l.cantidad
   and count(distinct (l.origen_tipo,l.origen_id))=l.cantidad and sum(l.monto_centavos)=l.total
   and bool_and(l.concepto is not null and (l.origen_tipo='prepago' or l.ref_ordinaria is not null))
   and bool_or(l.origen_tipo='prepago');
$$;

create function goxion_documentos.movimientos(p_cliente uuid)
returns table(ref text,periodo date,fecha date,centavos bigint,concepto text,principal bigint,mora bigint)
language sql stable set search_path='' as $$
 with capturas as materialized (select * from goxion_documentos.capturas_paquete(p_cliente))
 select o.* from goxion_documentos.movimientos_ordinarios(p_cliente) o
 where not exists(select 1 from capturas c where o.ref=any(c.refs_ordinarias))
 union all
 select c.ref,c.periodo,c.fecha,c.centavos,
   case when jsonb_array_length(c.partidas)=1 then c.partidas->0->>'concepto' else 'Pago de varios conceptos' end,
   c.centavos-c.mora,c.mora from capturas c;
$$;

-- Un cierre B2 concilia sólo las aplicaciones de ese ciclo. El cierre mensual
-- guarda su saldo ordinario antes del pago. Los paquetes se suman al leer el corte.
alter function goxion_documentos.corte(uuid,date) rename to corte_ordinario;
do $patch$
declare src text; antes text;
begin
 src:=pg_get_functiondef('goxion_documentos.corte_ordinario(uuid,date)'::regprocedure);
 antes:='from goxion_documentos.movimientos(p_cliente) m';
 if length(src)-length(replace(src,antes,''))<>length(antes) then raise exception 'DOC_CIERRE_B2_INCOMPATIBLE';end if;
 execute replace(src,antes,'from goxion_documentos.movimientos_ordinarios(p_cliente) m');
 src:=pg_get_functiondef('goxion_documentos.capturar_cierre_global()'::regprocedure);
 antes:='c:=goxion_documentos.corte(new.cliente_id,p);';
 if length(src)-length(replace(src,antes,''))<>length(antes) then raise exception 'DOC_CIERRE_MENSUAL_INCOMPATIBLE';end if;
 execute replace(src,antes,'c:=goxion_documentos.corte_ordinario(new.cliente_id,p);');
 src:=pg_get_functiondef('public.goxion_documentos_preparar_v1(uuid,text,text)'::regprocedure);
 antes:=$a$v_payload:=jsonb_build_object('movimiento',to_jsonb(v_mov));$a$;
 if length(src)-length(replace(src,antes,''))<>length(antes) then raise exception 'DOC_RECIBO_INCOMPATIBLE';end if;
 execute replace(src,antes,antes||$a$
   if v_mov.ref like 'captura:%' then
     select jsonb_set(v_payload,'{movimiento,partidas}',c.partidas) into strict v_payload
     from goxion_documentos.capturas_paquete(p_cliente) c where c.ref=v_mov.ref;
   end if;$a$);
end $patch$;

create function goxion_documentos.corte(p_cliente uuid,p_periodo date)
returns jsonb language plpgsql stable set search_path='' as $$
declare base jsonb; paquetes bigint; hoy date:=(now() at time zone 'America/Mexico_City')::date;
begin
 base:=goxion_documentos.corte_ordinario(p_cliente,p_periodo);
 if base is null then return null;end if;
 select sum((item->>'saldo_pendiente_centavos')::bigint) into paquetes
 from jsonb_array_elements(goxion_motor.cotizar_prepagos_admin_v1(p_cliente,hoy)) item
 where item->>'periodo'=p_periodo::text;
 if coalesce(paquetes,0)=0 then return base;end if;
 return base||jsonb_build_object('alcance','corte_verificado','fecha',hoy,'saldo_ordinario',base->'saldo',
    'saldo_paquetes',paquetes,'saldo',(base->>'saldo')::bigint+paquetes);
end $$;

revoke all on function goxion_documentos.capturas_paquete(uuid),goxion_documentos.movimientos(uuid),
 goxion_documentos.corte(uuid,date) from public,anon,authenticated,service_role;
