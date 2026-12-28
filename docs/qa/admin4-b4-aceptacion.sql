-- Solo para reconstrucción en aceptación vacía tras instalar B1 a B3. Ya aplicado.
-- Nunca copiar a la base oficial.
create or replace function public.gx_admin_despertar_v1() returns void language plpgsql security definer set search_path='' as $$
declare u text; k text;
begin
 if not exists(select from public.gx_admin_envios_v1 where siguiente<=now()) then return;end if;
 select decrypted_secret into u from vault.decrypted_secrets where name='gx_admin_dispatch_url';
 select decrypted_secret into k from vault.decrypted_secrets where name='gx_admin_dispatch_token';
 if length(k)>=32 and u = 'https://nsvybyvvdpdgbgtvydfb.supabase.co/functions/v1/admin4-operaciones' then
 perform net.http_post(url:=u,headers:=jsonb_build_object('Content-Type','application/json','X-GX-Dispatch',k),body:='{}'::jsonb,timeout_milliseconds:=45000);
 end if;
end $$;
revoke all on function public.gx_admin_despertar_v1() from public,anon,authenticated;

-- Solo aceptación. No se imprime ni se devuelve el token de despacho.
do $$
begin
 if not exists(select from vault.secrets where name='gx_admin_dispatch_url') then
  perform vault.create_secret('https://nsvybyvvdpdgbgtvydfb.supabase.co/functions/v1/admin4-operaciones','gx_admin_dispatch_url');
 end if;
 if not exists(select from vault.secrets where name='gx_admin_dispatch_token') then
  perform vault.create_secret(encode(extensions.gen_random_bytes(32),'hex'),'gx_admin_dispatch_token');
 end if;
end $$;

create function public.gx_admin_qa_autorizar(candidato text) returns boolean
 language sql security definer set search_path='' as $$
 select exists(select from vault.decrypted_secrets where name='gx_admin_dispatch_token' and length(candidato)=64 and decrypted_secret=candidato)
$$;
create function public.gx_admin_qa_vapid(nuevo jsonb default null) returns jsonb
 language plpgsql security definer set search_path='' as $$
declare par jsonb;
begin
 perform pg_advisory_xact_lock(49116272);
 select decrypted_secret::jsonb into par from vault.decrypted_secrets where name='gx_admin_qa_vapid';
 if par is null and nuevo is not null then
  if coalesce(nuevo->>'publicKey','') !~ '^[a-zA-Z0-9_-]{87}$' or coalesce(nuevo->>'privateKey','') !~ '^[a-zA-Z0-9_-]{43}$' then raise exception 'Formato inválido';end if;
  perform vault.create_secret(nuevo::text,'gx_admin_qa_vapid');
  par:=nuevo;
 end if;
 return par;
end $$;
revoke all on function public.gx_admin_qa_autorizar(text),public.gx_admin_qa_vapid(jsonb) from public,anon,authenticated;
grant execute on function public.gx_admin_qa_autorizar(text),public.gx_admin_qa_vapid(jsonb) to service_role;
