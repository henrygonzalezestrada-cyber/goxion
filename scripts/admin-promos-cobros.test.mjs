import {readFileSync} from 'node:fs';
import {runInNewContext} from 'node:vm';
import assert from 'node:assert/strict';
import {test} from 'node:test';
const admin=readFileSync('panel-admin/app.js','utf8');
const window={GOXION_CORE:{}};
runInNewContext(readFileSync('assets/js/core/financial-engine.js','utf8'),{window});
const extract=(start,end)=>admin.slice(admin.indexOf(start),admin.indexOf(end,admin.indexOf(start)));
test('two access identities, three charges: only due today takes primary amount',()=>{
 const cx={Xt:x=>Array.isArray(x)?x:[],_e:x=>/^\d{4}-\d{2}-\d{2}$/.test(x||'')?x:'',Je:x=>x||'',he:x=>x,h:x=>String(x),gxCompactServiceNames:x=>x,ze:(a,b,c)=>JSON.stringify([a,b,c])};
 runInNewContext(extract('function xo(','function sa(')+extract('function gxOpenBalance(','function Ts(')+';this.balance=gxOpenBalance;this.statement=gxOpenStatement;',cx);
 const name='Vix Premium (x2)',e={multi:true,amount:166.60,contracts:[{name}],accessNames:{p1:{name,ordinal:1},p2:{name,ordinal:2}},statement:{periodos_abiertos:2,total_pendiente_centavos:16660,total_exigible_centavos:11760,fecha_calculo:'2026-12-07',obligaciones:[
 {acceso_id:'p2',vence:'2026-11-30',total_centavos:6615,mora_centavos:1715},
 {acceso_id:'p1',vence:'2026-12-06',total_centavos:5145,mora_centavos:245},
 {acceso_id:'p2',vence:'2026-12-30',total_centavos:4900,mora_centavos:0}
 ]}};
 const before=JSON.stringify(e),bal=cx.balance(e);
 assert.deepEqual(JSON.parse(JSON.stringify(bal)),{all:16660,due:11760,future:4900});
 const html=cx.statement(e,e.statement,n=>'$'+n.toFixed(2),bal);
 assert.match(html,/Servicios activos: Vix Premium \(x2\)/);assert.match(html,/Perfil 1/);assert.match(html,/Perfil 2/);
 assert.doesNotMatch(html,/Perfil 3|Subtotal de servicios/);
 assert.match(html,/Exigible hoy","\$117.60/);
 assert.match(html,/Próximos vencimientos · \$49.00/);
 assert.match(html,/Saldo pendiente total","\$166.60/);assert.equal(JSON.stringify(e),before);
 e.statement.obligaciones[0].total_centavos=6600;assert.equal(cx.statement(e,e.statement,String,bal),null);
});

test('whole prepaid display preserves the separate ordinary statement and uses canonical package cents',()=>{
 const cx={window,h:String,he:String,ze:(a,b)=>`${a}: ${b}`};
 runInNewContext(extract('function gxOpenBalance(','function gxB2ChargeLabel(')+extract('function gxPrepagoStatement(','function So(')+';this.render=gxPrepagoStatement;',cx);
 const money=n=>'$'+n.toFixed(2);
 const pack={nombre:'Prime Video 3 meses',precio_paquete_centavos:9900,meses_por_paquete:3,exigible_hoy_centavos:9900,fecha_contratacion:'2026-12-08',proximo_cobro:'2026-12-08',cobertura_pagada_hasta:null};
 const e={amount:50,statement:{total_ordinario_centavos:5000,prepagos:[pack,{...pack,exigible_hoy_centavos:0,proximo_cobro:'2027-03-08',cobertura_pagada_hasta:'2027-03-08'}],total_prepago_pendiente_centavos:9900,total_con_prepagos_centavos:14900}};
 const before=JSON.stringify(e),html=cx.render(e,money);
 assert.equal((html.match(/\$99\.00 \/ 3 mes/g)||[]).length,2);
 assert.match(html,/Activación 2026-12-08/);assert.match(html,/Cobro inicial 2026-12-08/);assert.match(html,/Próximo cobro 2027-03-08/);
 assert.match(html,/Pago inicial pendiente/);assert.match(html,/Cobertura pagada hasta 2027-03-08/);
 assert.match(html,/Saldo de paquetes: \$99.00/);assert.match(html,/Saldo combinado: \$149.00/);
 assert.doesNotMatch(html,/\$33/);assert.equal(JSON.stringify(e),before);
 assert.equal(cx.render({statement:{}},money),'');
 const broken={...e,statement:{...e.statement,total_con_prepagos_centavos:5000}};
 assert.match(cx.render(broken,money),/por conciliar/);
 assert.doesNotMatch(cx.render(broken,money),/Saldo combinado/);
});

test('un solo ciclo B2 distingue lo exigible hoy del saldo futuro y suma cada paquete una vez',()=>{
 const cx={window};
 runInNewContext(extract('function gxOpenBalance(','function gxB2ChargeLabel(')+';this.balance=gxAdminBalance;',cx);
 const client={multi:true,amount:100,statement:{periodos_abiertos:1,total_pendiente_centavos:10000,total_exigible_centavos:4000}};
 const check=(label,amount)=>assert.deepEqual({...cx.balance(client)},{label,amount});
 check('Exigible hoy',40);
 Object.assign(client.statement,{prepagos:[{exigible_hoy_centavos:9900}],total_prepago_pendiente_centavos:9900,total_ordinario_centavos:10000,total_con_prepagos_centavos:19900});
 check('Exigible hoy',139);
 client.statement.total_exigible_centavos=0;
 check('Exigible hoy',99);
 delete client.statement.total_exigible_centavos;
 check('Saldo',null);
 client.statement.total_exigible_centavos=0;
 client.statement.prepagos[0].exigible_hoy_centavos=3300;
 check('Saldo',null);
});
