import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {createContext,runInContext} from 'node:vm';

const source=readFileSync(new URL('../panel-admin/app.js',import.meta.url),'utf8');
const core=readFileSync(new URL('../assets/js/core/financial-engine.js',import.meta.url),'utf8');
const today='2026-12-18';
const context=createContext({window:{fetch(){throw Error("No network")}}, Date, Intl});
runInContext(readFileSync(new URL('../assets/js/core/runtime.js',import.meta.url),'utf8'),context);
runInContext(core,context);
assert.equal(typeof context.window.GOXION_FINANCIAL.prepaidBalance,'function');
runInContext(`const le=()=>"${today}";const _e=e=>/^\\d{4}-\\d{2}-\\d{2}$/.test(String(e||""))?e:"";`+
 source.match(/function Gt\(e,t\)\{.*?\}/)[0]+
 source.slice(source.indexOf('function gxClientListBalance('),source.indexOf('function gxB2ChargeLabel(')),context);
const balance=runInContext('gxClientListBalance',context);
const monthly=(amount,due,estado='pendiente')=>({amount,due,statement:{estado}});
const row=(cargo_id,vence,total_centavos,extra={})=>({cargo_id,vence,total_centavos,...extra});
const b2=(amount,obligaciones)=>({multi:true,amount,statement:{obligaciones}});
const cases=[
 ['mensual liquidado',monthly(0,''),0],
 ['mensual marcado pagado con total nominal',monthly(79,'2026-12-18','pagado'),0],
 ['mensual vencido, importe oficial con mora',monthly(94.23,'2026-12-17'),94.23],
 ['mensual vence hoy',monthly(79,'2026-12-18'),79],
 ['día +7 incluido',monthly(79,'2026-12-25'),79],
 ['día +8 fuera',monthly(79,'2026-12-26'),0],
 ['fecha pactada desplaza la original',{...monthly(79,'2026-12-17'),agreement:'2026-12-26'},0],
 ['mensual sin fecha',monthly(79,''),null],
 ['saldo bloqueado',{blocked:true,...monthly(0,'')},null],
 ['B2 omite cargo liquidado y +8, incluye vencido y +7',b2(270,[row('a','2026-12-17',9000),row('b','2026-12-25',8000),row('c','2026-12-26',10000),row('d','2026-12-18',9000,{pagado:true})]),170],
 ['B2: fecha pactada fuera de ventana',b2(79,[row('a','2026-12-15',7900,{prorroga_estado:'aprobada',fecha_pactada:'2026-12-26'})]),0],
 ['B2: fecha faltante',b2(79,[row('a','',7900)]),null],
 ['B2: importe no conciliado',b2(79,[row('a','2026-12-18',7800)]),null],
 ['B2: cargo duplicado',b2(158,[row('a','2026-12-18',7900),row('a','2026-12-18',7900)]),null],
 ['B2: saldo ordinario cero con $59 de prepago',{multi:true,amount:0,statement:{total_ordinario_centavos:0,total_exigible_centavos:0,total_prepago_pendiente_centavos:5900,total_con_prepagos_centavos:5900,prepagos:[{adquisicion_id:'p',exigible_hoy_centavos:5900}]}},59],
 ['prepago cubierto, renovación futura no es deuda',{amount:0,statement:{total_ordinario_centavos:0,total_prepago_pendiente_centavos:0,total_con_prepagos_centavos:0,prepagos:[{adquisicion_id:'p',proximo_cobro:'2026-12-23',exigible_hoy_centavos:0}]}},0],
 ['prepago inconsistente no se presenta como cero',{amount:0,statement:{total_ordinario_centavos:0,total_prepago_pendiente_centavos:5900,total_con_prepagos_centavos:5900,prepagos:[]}},null],
];
for(const [name,input,expected] of cases){
 const before=JSON.stringify(input);
 assert.equal(balance(input,today).amount,expected,name);
 assert.equal(JSON.stringify(input),before,name+' no altera datos');
}
const prioritize=runInContext("gxPrioritizeClientList",context);
const ordered=prioritize([
 {id:"future",name:"Zoe",...monthly(79,"2026-12-26")},
 {id:"next",...monthly(79,"2026-12-20")},
 {id:"paid",name:"Álvaro",...monthly(0,"")},
 {id:"today",...monthly(79,"2026-12-18")},
 {id:"suspended",name:"Ñora",status:"suspended",...monthly(79,"2026-12-12")},
 {id:"overdue",...monthly(79,"2026-12-17")},
 {id:"b2",...b2(90,[row("q","2026-12-15",9000)])},
 {id:"unknown",name:"Nora",...monthly(79,"")},
],today);
assert.deepEqual(Array.from(ordered,x=>x.client.id),["b2","overdue","today","next","paid","unknown","suspended","future"]);
assert.match(source,/function Gi\(e,listBalance=null\)\{[^\n]*gxAdminBalance\(e\)/);
assert.equal((source.match(/gxPrioritizeClientList\(ja\(\)\)/g)||[]).length,2,'lista y búsqueda usan el mismo orden');
assert.match(source,/slice\(0,3\)\.map\(c=>Gi\(c\)\)/,'Inicio conserva su orden y su saldo originales');
console.log('Admin lista siete días: '+cases.length+' casos correctos, más orden y aislamiento de Inicio');
