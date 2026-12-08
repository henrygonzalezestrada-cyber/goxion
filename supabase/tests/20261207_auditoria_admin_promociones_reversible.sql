-- AUDITORIA DE COMPORTAMIENTO ACTUAL, NO CRITERIO DE LANZAMIENTO.
-- Solo QA. Ejecutar dentro de BEGIN/ROLLBACK con 202612070002 instalada.
-- Captura limitaciones reproducibles sin modificar cuentas existentes.
create temporary table audit_admin_promo(caso text, esperado_negocio text, observado text) on commit drop;
do $audit$
declare cid uuid:=gen_random_uuid(); segundo uuid:=gen_random_uuid(); sid uuid; pid uuid; contrato uuid;
  p date:=date_trunc('month',now() at time zone 'America/Mexico_City')::date;
  q jsonb; r jsonb; op uuid:=gen_random_uuid(); msg text;
begin
 insert into public.servicios(nombre,precio,costo,cuentas,limite,tipo_producto,modo_acceso,activo)
 values('QA AUDIT PRIME '||gen_random_uuid(),45,0,8,8,'individual','invitacion',true) returning id into sid;
 insert into public.clientes(id,clave,folio,nombre,dia_pago,estado,periodo_pendiente,pagos_puntuales)
 values(cid,'QAA'||substr(cid::text,1,8),'QAA'||substr(cid::text,10,4),'QA AUDITORIA PROMO',25,'pendiente',p,0),
 (segundo,'QAA'||substr(segundo::text,1,8),'QAA'||substr(segundo::text,10,4),'QA AUDITORIA PROMO',25,'pendiente',p,0);
 insert into public.promociones_catalogo(servicio_id,nombre,precio_promocional,duracion_periodos,inicio,fin,activa,publicada,adquisicion_habilitada,mecanica,audiencia)
 values(sid,'QA AUDIT PRIME 3 MESES',99,3,now()-interval '1 day',now()+interval '20 days',true,true,true,'precio_fijo','todos') returning id into pid;
 insert into public.promocion_items(promocion_id,servicio_id,rol) values(pid,sid,'principal');
 r:=public.goxion_admin_adquirir_promocion_v1(cid,pid,p,op,1);
 q:=goxion_motor.cotizar_obligaciones_v1(cid,(now() at time zone 'America/Mexico_City')::date);
 insert into audit_admin_promo values('P01 precio inicial','9900 centavos en una sola obligación',coalesce(q->>'total_pendiente_centavos','NULL')||' centavos');
 r:=public.goxion_admin_adquirir_promocion_v1(cid,pid,p,op,1);
 insert into audit_admin_promo values('P02 reintento','1 adquisición, mismo ID',format('reutilizada=%s; adquisiciones=%s',r->>'reutilizada',(select count(*) from public.promocion_adquisiciones where cliente_id=cid)));
 begin
   r:=public.goxion_admin_adquirir_promocion_v1(cid,pid,p,gen_random_uuid(),1);
   msg:='Aceptada';
 exception when others then msg:=SQLERRM; end;
 insert into audit_admin_promo values('P03 segunda intención','Otra adquisición y otro acceso, si hay stock',msg);
 begin
   r:=public.goxion_admin_adquirir_promocion_v1(segundo,pid,p+6,gen_random_uuid(),1);
   msg:='Aceptada';
 exception when others then msg:=SQLERRM; end;
 insert into audit_admin_promo values('P04 fecha exacta','Contratación en cualquier día válido del mes',msg);
 insert into public.cliente_servicios(cliente_id,servicio_id,nombre,monto,activo)
 select segundo,sid,nombre,45,true from public.servicios where id=sid returning id into contrato;
 r:=public.goxion_admin_adquirir_promocion_v1(segundo,pid,p,gen_random_uuid(),1);
 insert into audit_admin_promo values('P05 plataforma existente','Elegir acceso existente o contratar uno nuevo',format('contratos activos=%s; conserva ID previo=%s',(select count(*) from public.cliente_servicios where cliente_id=segundo and activo),exists(select 1 from public.promocion_adquisicion_items where adquisicion_id=(r->>'adquisicion_id')::uuid and cliente_servicio_id=contrato)));
 insert into public.goxion_b2_regimen_cliente(cliente_id,activo,periodo_inicio,autorizado_por) values(segundo,true,p,'qa:audit');
 begin
   r:=public.goxion_admin_adquirir_promocion_v1(segundo,pid,p,gen_random_uuid(),1);
   msg:='Aceptada';
 exception when others then msg:=SQLERRM; end;
 insert into audit_admin_promo values('P06 cliente B2','Elegir acceso/fecha y previsualizar efectos',msg);
 insert into audit_admin_promo values('P07 dinero','El alta sola no acredita dinero no recibido',format('pagos=%s',(select count(*) from public.pagos where cliente_id in (cid,segundo))));
end $audit$;
select * from audit_admin_promo order by caso;
