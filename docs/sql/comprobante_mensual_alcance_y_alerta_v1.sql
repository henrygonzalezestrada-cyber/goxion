-- F0/F3: conserve el alcance canónico de nuevas recepciones ordinarias.
-- No reescribe comprobantes históricos ni cambia la política de acceso.
-- Aviso interno si una entrega no se pudo confirmar; nunca acredita ni reenvía.
alter table public.goxion_comprobantes_mensuales_envios_v1
 add column alcance_snapshot jsonb;
create function goxion_motor.avisar_comprobante_incierto_v1()
returns trigger language plpgsql security invoker set search_path='' as $f$
begin
 if new.estado='incierto' and old.estado is distinct from new.estado then
  insert into public.notificaciones_admin(cliente_id,cliente_nombre,tipo,titulo,mensaje,referencia,leida)
  select c.id,c.nombre,'soporte','Comprobante por conciliar',
    'No se confirmó la entrega del comprobante del periodo '||new.periodo::text||
    '. Verifica la recepción antes de solicitar otro envío. No se ha acreditado un pago por este aviso.',
    new.id::text,false from public.clientes c where c.id=new.cliente_id
  and not exists(select 1 from public.notificaciones_admin n
   where n.cliente_id=c.id and n.referencia=new.id::text and n.titulo='Comprobante por conciliar');
 end if;
 return new;
end $f$;
revoke all on function goxion_motor.avisar_comprobante_incierto_v1() from public,anon,authenticated;
grant execute on function goxion_motor.avisar_comprobante_incierto_v1() to service_role;
create trigger goxion_comprobante_mensual_incierto_v1
 after update of estado on public.goxion_comprobantes_mensuales_envios_v1
 for each row when(new.estado='incierto' and old.estado is distinct from new.estado)
 execute function goxion_motor.avisar_comprobante_incierto_v1();

do $patch$
declare d text; a text; b text; pares text[][]; i integer;
begin
 d:=pg_get_functiondef('public.goxion_comprobante_mensual_iniciar_v1(uuid,text)'::regprocedure);
 pares:=array[
 array['q jsonb; saldo bigint;', 'q jsonb; saldo bigint; alcance jsonb;'],
 array[$a$select * into r from public.goxion_comprobantes_mensuales_envios_v1 where cliente_id=p_cliente and archivo_sha256=p_hash for update;$a$,
       $b$-- Recovery on retry after an interrupted server request; do not resend.
 update public.goxion_comprobantes_mensuales_envios_v1
 set estado='incierto',codigo='ENVIO_SIN_CIERRE',actualizado_en=now()
 where cliente_id=p_cliente and estado='enviando' and actualizado_en<now()-interval '5 minutes';
 select * into r from public.goxion_comprobantes_mensuales_envios_v1 where cliente_id=p_cliente and archivo_sha256=p_hash for update;$b$],
 array[$a$if r.estado='confirmado' then return jsonb_build_object('ok',true,'repetido',true,'estado',r.estado,'id',r.id);end if;$a$,
       $b$if r.estado='confirmado' then
     if r.periodo is distinct from c.periodo_pendiente then raise exception 'COMPROBANTE_PERIODO_CAMBIO';end if;
     return jsonb_build_object('ok',true,'repetido',true,'estado',r.estado,'id',r.id,'periodo',r.periodo,'monto_centavos',r.monto_esperado_centavos);
   end if;$b$],
 array[$a$if saldo is null or saldo<=0 then raise exception 'COMPROBANTE_SALDO_NO_DISPONIBLE';end if;$a$,
       $b$if saldo is null or saldo<=0 then raise exception 'COMPROBANTE_SALDO_NO_DISPONIBLE';end if;
 -- The legacy path remains for pre-existing review/legal exceptions. Do
 -- not fabricate a scope that Admin cannot quote. New eligible ordinary
 -- reports carry the exact selection and amount of the canonical engine.
 if not coalesce(c.pago_en_revision,false) and not coalesce((public.goxion_legal_estado_acceso(p_cliente)->>'bloquea_operaciones')::boolean,false) then
   begin
    alcance:=public.goxion_cotizar_alcance_comprobante_v1(p_cliente,c.periodo_pendiente,null);
   exception when others then
    if SQLERRM not in ('FIN_SIN_SALDO_COBRABLE','FIN_PERIODO_NO_DISPONIBLE','FIN_COMPROBANTE_EN_REVISION') then raise;end if;
    alcance:=null;
   end;
   if alcance is not null and ((alcance->>'monto_centavos')::bigint is distinct from saldo
      or (alcance->>'prepago_centavos')::bigint is distinct from 0)
    then raise exception 'COMPROBANTE_ALCANCE_NO_CONCILIADO';end if;
 end if;$b$],
 array[$a$insert into public.goxion_comprobantes_mensuales_envios_v1(cliente_id,periodo,monto_esperado_centavos,archivo_sha256,estado)
   values(p_cliente,c.periodo_pendiente,saldo,p_hash,'enviando') returning * into r;$a$,
       $b$insert into public.goxion_comprobantes_mensuales_envios_v1(cliente_id,periodo,monto_esperado_centavos,archivo_sha256,estado,alcance_snapshot)
   values(p_cliente,c.periodo_pendiente,saldo,p_hash,'enviando',alcance) returning * into r;$b$],
 array[$a$set estado='enviando',monto_esperado_centavos=saldo,codigo=null,actualizado_en=now() where id=r.id returning * into r;$a$,
       $b$set estado='enviando',monto_esperado_centavos=saldo,codigo=null,alcance_snapshot=alcance,actualizado_en=now() where id=r.id returning * into r;$b$]
 ];
 for i in 1..array_length(pares,1) loop
  a:=pares[i][1];b:=pares[i][2];
  if length(d)-length(replace(d,a,''))<>length(a) then raise exception 'F0_F3_ANCLA_%',i;end if;
  d:=replace(d,a,b);
 end loop;
 execute d;
end $patch$;
