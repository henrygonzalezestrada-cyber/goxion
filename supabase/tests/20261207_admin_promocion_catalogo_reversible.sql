-- Synthetic QA. Execute in a transaction and roll back.
do $qa$
declare cid uuid:=gen_random_uuid(); cid2 uuid:=gen_random_uuid(); sid uuid; pid uuid; op uuid:=gen_random_uuid();
 p date:=date_trunc('month',now() at time zone 'America/Mexico_City')::date;
 r jsonb; before_count int; got boolean;
begin
 insert into public.servicios(nombre,precio,costo,cuentas,limite,tipo_producto,modo_acceso,activo)
 values('QA ADMIN PROMO '||gen_random_uuid(),45,0,3,5,'individual','invitacion',true) returning id into sid;
 insert into public.clientes(id,clave,folio,nombre,dia_pago,estado,periodo_pendiente,pagos_puntuales)
 values(cid,'QAP'||substr(cid::text,1,8),'QAP'||substr(cid::text,10,4),'QA ADMIN PROMO',25,'pendiente',p,0),
 (cid2,'QAP'||substr(cid2::text,1,8),'QAP'||substr(cid2::text,10,4),'QA ADMIN PROMO',25,'pendiente',p,0);
 insert into public.promociones_catalogo(servicio_id,nombre,precio_promocional,duracion_periodos,inicio,fin,activa,publicada,adquisicion_habilitada,mecanica,audiencia)
 values(sid,'QA ADMIN PRIME 3 MESES',99,3,now()-interval '1 day',now()+interval '20 days',true,true,true,'precio_fijo','todos') returning id into pid;
 insert into public.promocion_items(promocion_id,servicio_id,rol) values(pid,sid,'principal');
 select count(*) into before_count from public.pagos;
 begin
  perform public.goxion_admin_adquirir_promocion_v1(cid,pid,p,op,2);
  raise exception 'Accepted stale revision';
 exception when others then if SQLERRM<>'PROMO_ADMIN_OFERTA_CAMBIO' then raise;end if;end;
 r:=public.goxion_admin_adquirir_promocion_v1(cid,pid,p,op,1);
 if not (r->>'adquisicion_id' is not null and (r->>'periodos_totales')::int=3 and (r->>'total_promocional')::numeric=33 and (r->>'subtotal_normal')::numeric=45) then raise exception 'Bad commercial quote %',r;end if;
 r:=goxion_motor.cotizar_obligaciones_v1(cid,(now() at time zone 'America/Mexico_City')::date);
 if r->>'cobrable'<>'true' or (r->>'total_pendiente_centavos')::bigint<>3300 then raise exception 'Canonical quote mismatch %',r;end if;
 if (select count(*) from public.cliente_servicios where cliente_id=cid and activo)<>1 then raise exception 'Duplicated contract';end if;
 if (select precio from public.servicios where id=sid)<>45 then raise exception 'Base price changed';end if;
 r:=public.goxion_admin_adquirir_promocion_v1(cid,pid,p,op,1);
 if r->>'reutilizada'<>'true' or (select count(*) from public.promocion_adquisiciones where cliente_id=cid)<>1 then raise exception 'Replay not idempotent';end if;
 begin perform public.goxion_admin_adquirir_promocion_v1(cid2,pid,p,op,1);
 raise exception 'Accepted reused key';
 exception when others then if SQLERRM<>'PROMO_ADMIN_CLAVE_REUTILIZADA' then raise;end if;end;
 begin perform public.goxion_admin_adquirir_promocion_v1(cid2,pid,(p-interval '1 month')::date,gen_random_uuid(),1);
 raise exception 'Accepted old period';
 exception when others then if SQLERRM<>'PROMO_ADMIN_PERIODO_CAMBIO' then raise;end if;end;
 insert into public.goxion_b2_regimen_cliente(cliente_id,activo,periodo_inicio,autorizado_por) values(cid2,true,p,'qa');
 begin perform public.goxion_admin_adquirir_promocion_v1(cid2,pid,p,gen_random_uuid(),1);
 raise exception 'Accepted frozen calendar';
 exception when others then if SQLERRM<>'PROMO_ADMIN_CALENDARIO_REQUIERE_CONCILIACION' then raise;end if;end;
 update public.goxion_b2_regimen_cliente set activo=false where cliente_id=cid2;
 update public.clientes set estado='suspendido' where id=cid2;
 begin perform public.goxion_admin_adquirir_promocion_v1(cid2,pid,p,gen_random_uuid(),1);
 raise exception 'Accepted suspended customer';
 exception when others then if SQLERRM<>'PROMO_ADMIN_CLIENTE_NO_DISPONIBLE' then raise;end if;end;
 if (select count(*) from public.pagos)<>before_count then raise exception 'Acquisition wrote payment';end if;
 if exists(select 1 from public.promocion_adquisiciones where cliente_id=cid2) then raise exception 'Rejected acquisition persisted';end if;
end $qa$;
