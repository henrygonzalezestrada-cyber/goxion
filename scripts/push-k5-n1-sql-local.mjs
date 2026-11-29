import {PGlite} from '@electric-sql/pglite';
import {readFileSync} from 'node:fs';
const read=p=>readFileSync(new URL('../'+p,import.meta.url),'utf8');
const db=new PGlite();
try{
await db.exec(`
create role anon;create role authenticated;create role service_role bypassrls;
create schema vault;
create table vault.decrypted_secrets(id uuid primary key,decrypted_secret text);
create function vault.create_secret(p_secret text,p_name text,p_desc text,p_key uuid) returns uuid language plpgsql as $$declare v uuid;begin insert into vault.decrypted_secrets values(gen_random_uuid(),p_secret) returning id into v; return v;end$$;
create table public.clientes(id uuid primary key default gen_random_uuid(), usuario_acceso text,estado text);
insert into public.clientes(usuario_acceso,estado) values('qa-v2-push-k1','pagado'),('qa-blocked','suspendido');
create function public.goxion_legal_estado_acceso(uuid) returns jsonb language sql stable as $$select '{"bloquea_operaciones":false}'::jsonb$$;
create table public.cliente_notificaciones(id uuid primary key default gen_random_uuid(),cliente_id uuid references public.clientes(id) on delete cascade,tipo text,titulo text,mensaje text,created_at timestamptz default now(),leida_at timestamptz);
`);
await db.exec(read('docs/sql/push_k2_schema.sql'));
await db.exec(read('docs/sql/push_k5_n1_global_transport.sql'));
console.log('N1 schema SQL loaded');
await db.exec(read('docs/sql/push_k2_qa_regression.sql'));
console.log('K2 pilot rollback regression PASS');
await db.exec('begin;'+read('supabase/tests/push_k5_n1_transport_qa.sql')+'rollback;');
console.log('N1 official, rate budget, pause, channel isolation, ACL PASS');
const r=await db.query('select (select count(*) from goxion_push_devices) devices,(select count(*) from goxion_push_rate_events) rate_events,(select official_enabled from goxion_push_settings) official_enabled');
if(r.rows[0].devices!==0||r.rows[0].rate_events!==0||r.rows[0].official_enabled!==false)throw Error('Rollback did not preserve closed default');
console.log('Closed default and no persisted fixtures PASS');
} catch(e){console.error(e.message);console.error('detail:',e.detail??'',e.where??'');process.exitCode=1} finally{await db.close()}
