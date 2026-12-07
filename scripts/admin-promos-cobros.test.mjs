import {readFileSync} from 'node:fs';
import {runInNewContext} from 'node:vm';
import assert from 'node:assert/strict';
import {test} from 'node:test';
const admin=readFileSync('panel-admin/app.js','utf8');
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
