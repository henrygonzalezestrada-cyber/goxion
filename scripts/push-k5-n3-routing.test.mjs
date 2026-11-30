import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {stripTypeScriptTypes} from 'node:module';
import vm from 'node:vm';
import {payloadFor} from '../supabase/functions/push-cliente/policy.mjs';
const source=readFileSync(new URL('../docs/edge/notificaciones-cliente.ts',import.meta.url),'utf8');
const fn=vm.runInNewContext(stripTypeScriptTypes(source.slice(source.indexOf('function actionFor('),source.indexOf('async function exigirClienteActivo(')))+';actionFor');
test('N3 bell routes to authenticated account/services and preserves existing production v8 actions',()=>{
 for(const kind of ['pago_recordatorio','pago_mora','pago_prorroga_disponible','pago_prorroga_vencimiento','servicio_suspension'])assert.equal(fn(kind,'general','estado-cuenta').accion,'account');
 assert.equal(fn('servicio_incidencia','general','servicios').accion,'services');
 for(const [kind,action] of [['legal_actualizacion','legal'],['campana_missions','coupon'],['campana_pay','account'],['campana_promo','catalog'],['pago_acreditado','account'],['cancelacion','services']])assert.equal(fn(kind,'general').accion,action);
 assert.equal(fn('password','servicio',null,'fixture').accion,'service');
});
test('provider still gets generic notification copy; no account, amount, platform or payment status exposed',()=>{
 const p=payloadFor(false,'fixture-id');
 assert.equal(p.title,'GOXION · Tienes un aviso');
 assert.equal(p.body,'Abre Mi Espacio para consultar la información.');
 assert.deepEqual(Object.keys(p).sort(),['body','tag','title']);
});
