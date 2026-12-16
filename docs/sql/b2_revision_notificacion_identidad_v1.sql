-- Use the report identity instead of the transaction timestamp for B2 review
-- notifications; two legitimate reports can be reconciled in the same transaction.
do $patch$
declare d text; a text; b text;
begin
 d:=pg_get_functiondef('public.goxion_notify_payment_review()'::regprocedure);
 a:=$a$v_key := 'pago-reporte:' || new.id::text || ':' || v_stamp;$a$;
 b:=a||$b$
    select 'pago-reporte:'||new.id::text||':b2:'||r.id::text into v_key
    from public.goxion_b2_comprobantes r
    where r.cliente_id=new.id and r.estado='reportado' and r.creado_en=new.pago_revision_updated_at
    order by r.id limit 1;
    v_key:=coalesce(v_key,'pago-reporte:'||new.id::text||':'||v_stamp);$b$;
 if length(d)-length(replace(d,a,''))<>length(a) then raise exception 'B2_AVISO_ANCLA_CAMBIO';end if;
 execute replace(d,a,b);
end $patch$;