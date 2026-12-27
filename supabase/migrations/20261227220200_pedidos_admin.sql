do $guard$ begin
 if not exists (select 1 from pg_proc where pronamespace='public'::regnamespace and proname='goxion_notify_order_activity' and md5(prosrc)='f0f142af8bb260fffee966e8af80f2ec') then raise exception 'Revisar versión de goxion_notify_order_activity'; end if;
end $guard$;

-- Pedido duradero y aviso separable. Sin datos de PIN ni autorización de cobro.
create table public.goxion_pedidos_v1 (
 referencia text primary key check (length(btrim(referencia)) between 1 and 160),
 cliente_id uuid references public.clientes(id) on delete set null,
 solicitud text not null,
 aviso_id uuid unique references public.notificaciones_admin(id) on delete set null,
 creado_en timestamptz not null default now(),
 revision_en timestamptz,
 entrega text not null default 'pendiente' check(entrega in ('historica','pendiente','enviada','fallida'))
);
alter table public.goxion_pedidos_v1 enable row level security;
revoke all on public.goxion_pedidos_v1 from public,anon,authenticated;
grant select,insert,update on public.goxion_pedidos_v1 to service_role;
insert into public.goxion_pedidos_v1(referencia,cliente_id,solicitud,aviso_id,creado_en,entrega,revision_en)
 select coalesce(nullif(btrim(n.referencia),''),n.id::text),n.cliente_id,coalesce(n.mensaje,''),n.id,n.created_at,'historica',
 (select min(c.created_at) from public.cliente_notificaciones c where c.cliente_id=n.cliente_id and c.dedupe_key='pedido:'||coalesce(nullif(btrim(n.referencia),''),n.id::text)||':revision')
 from public.notificaciones_admin n where n.tipo='pedidos';
-- Leer en bloque no equivale a aceptar el caso.
CREATE OR REPLACE FUNCTION public.goxion_notify_order_activity()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_ref text;
  v_key text;
begin
  if new.cliente_id is null or lower(coalesce(new.tipo,'')) <> 'pedidos' then
    return new;
  end if;

  v_ref := coalesce(nullif(trim(new.referencia),''),new.id::text);

  if TG_OP = 'INSERT' then
    v_key := 'pedido:' || v_ref || ':recibido';
    insert into public.cliente_notificaciones(
      cliente_id,tipo,titulo,mensaje,referencia,prioridad,dedupe_key
    )
    select
      new.cliente_id,
      'pedido_recibido',
      'Solicitud recibida',
      'Recibimos tu solicitud de contratación. Te avisaremos conforme avance.',
      v_ref,
      2,
      v_key
    where not exists (
      select 1 from public.cliente_notificaciones
      where cliente_id=new.cliente_id and dedupe_key=v_key
    );
  end if;
  return new;
end $function$;

create function public.goxion_recibir_pedido_v1(ref text, cliente uuid, nombre text, titulo text, detalle text)
returns boolean language plpgsql set search_path='' as $$
declare aviso uuid;
begin
 if nullif(trim(detalle),'') is null or length(detalle)>3000 then raise exception 'SOLICITUD_INVALIDA'; end if;
 insert into public.goxion_pedidos_v1(referencia,cliente_id,solicitud) values(ref,cliente,detalle)
 on conflict(referencia) do nothing;
 if not found then
   if not exists(select 1 from public.goxion_pedidos_v1 p where p.referencia=ref and p.cliente_id is not distinct from cliente and p.solicitud=detalle)
   then raise exception 'REFERENCIA_OCUPADA'; end if;
   return false;
 end if;
 insert into public.notificaciones_admin(cliente_id,cliente_nombre,tipo,titulo,mensaje,referencia,leida)
 values(cliente,nombre,'pedidos',titulo,detalle,ref,false) returning id into aviso;
 update public.goxion_pedidos_v1 set aviso_id=aviso where referencia=ref;
 return true;
end $$;

create function public.goxion_tomar_pedido_v1(ref text)
returns boolean language plpgsql set search_path='' as $$
declare p public.goxion_pedidos_v1%rowtype;
begin
 select * into strict p from public.goxion_pedidos_v1 where referencia=ref for update;
 if p.revision_en is not null then return false; end if;
 update public.goxion_pedidos_v1 set revision_en=now() where referencia=ref;
 update public.notificaciones_admin set leida=true where id=p.aviso_id;
 if p.cliente_id is not null then
   insert into public.cliente_notificaciones(cliente_id,tipo,titulo,mensaje,referencia,prioridad,dedupe_key)
   values(p.cliente_id,'pedido_revision','Estamos revisando tu solicitud',
    'Tu solicitud ya fue tomada por el equipo. El siguiente aviso llegará cuando haya una novedad en tus servicios o accesos.',
    ref,1,'pedido:'||ref||':revision') on conflict do nothing;
 end if;
 return true;
end $$;
revoke all on function public.goxion_recibir_pedido_v1(text,uuid,text,text,text),public.goxion_tomar_pedido_v1(text) from public,anon,authenticated;
grant execute on function public.goxion_recibir_pedido_v1(text,uuid,text,text,text),public.goxion_tomar_pedido_v1(text) to service_role;
