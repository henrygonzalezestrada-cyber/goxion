CREATE OR REPLACE FUNCTION public.gx_admin_prod_autorizar(candidato text)
 RETURNS boolean
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
 select exists(select from vault.decrypted_secrets where name='gx_admin_dispatch_token' and length(candidato)=64 and decrypted_secret=candidato)
$function$
;
CREATE OR REPLACE FUNCTION public.gx_admin_prod_vapid(nuevo jsonb DEFAULT NULL::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare par jsonb;
begin
 perform pg_advisory_xact_lock(49116272);
 select decrypted_secret::jsonb into par from vault.decrypted_secrets where name='gx_admin_prod_vapid';
 if par is null and nuevo is not null then
  if coalesce(nuevo->>'publicKey','') !~ '^[a-zA-Z0-9_-]{87}$' or coalesce(nuevo->>'privateKey','') !~ '^[a-zA-Z0-9_-]{43}$' then raise exception 'Formato inválido';end if;
  perform vault.create_secret(nuevo::text,'gx_admin_prod_vapid');
  par:=nuevo;
 end if;
 return par;
end $function$
;
revoke all on function public.gx_admin_prod_vapid(jsonb),public.gx_admin_prod_autorizar(text) from public,anon,authenticated;
grant execute on function public.gx_admin_prod_vapid(jsonb),public.gx_admin_prod_autorizar(text) to service_role;
do $$ begin
perform vault.create_secret('https://hmpevcwodcgbkviarfic.supabase.co/functions/v1/admin-operaciones','gx_admin_dispatch_url');
perform vault.create_secret(encode(extensions.gen_random_bytes(32),'hex'),'gx_admin_dispatch_token');
end $$;