create function public.gx_admin_actividad_v1() returns trigger language plpgsql security definer set search_path='' as $$
declare rating boolean := tg_table_name='goxion_calificaciones_plataforma';
begin
 if tg_op='UPDATE' and new is not distinct from old then return new;end if;
 insert into public.notificaciones_admin(cliente_id,cliente_nombre,tipo,titulo,mensaje,leida)
 select new.cliente_id,c.nombre,case when rating then 'calificacion' else 'prorroga_solicitada' end,
 case when rating then 'Nueva valoración' else 'Solicitud de prórroga' end,
 case when rating then 'El cliente calificó una plataforma.' else 'Revisa el calendario de pagos del cliente.' end,false from public.clientes c where c.id=new.cliente_id;
 return new;
exception when others then raise warning 'No se pudo registrar actividad de Admin %',SQLSTATE;return new;
end $$;
revoke all on function public.gx_admin_actividad_v1() from public,anon,authenticated;
create trigger gx_admin_valoracion after insert or update of calificacion,comentario on public.goxion_calificaciones_plataforma for each row execute function public.gx_admin_actividad_v1();
create trigger gx_admin_prorroga after insert on public.goxion_b2_prorrogas for each row execute function public.gx_admin_actividad_v1();