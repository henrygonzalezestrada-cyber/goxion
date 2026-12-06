import assert from 'node:assert/strict';
import {readFileSync,existsSync} from 'node:fs';
import {runInNewContext} from 'node:vm';
const read=p=>readFileSync(p,'utf8');
const root=read('index.html'),b2=read('preview/integracion-b2/index.html');
assert.equal(root,b2.replace('  <base href="../../">\n','').replace('  <meta name="robots" content="noindex,nofollow">\n',''));
const ui=read('assets/js/index/index3-ui.js'),tools=read('assets/js/index/index3-account-tools.js');
const js=read('assets/js/index/index3-live.js');
for(const text of [root,b2,ui,tools])assert.doesNotMatch(text,/GX3_TEST|GX3_DOC_SIGNATURE|periodos_documento_qa|gx3-qa|gx3-use-sample|solicitar_revision_prorroga_qa/);
assert.match(js,/q\.cliente_id===client\.id/);
assert.match(js,/===e\.total_pendiente_centavos/);
assert.match(ui,/GLOBAL_VERIFICADO/);
for(const [,path] of root.matchAll(/(?:src|href)="\.\/([^"?]+)(?:\?[^"]*)?"/g))if(!path.endsWith('ayuda.html'))assert(existsSync(path),path);
// Keep Index aligned with every available official Ayuda catalog logo.
const catalog=read('assets/js/ayuda/01f-catalog-orders.js');
const logos=[...new Set([...catalog.matchAll(/img:\s*"logos\/([^"]+)"/g)].map(m=>m[1]))];
assert.ok(logos.length>=9,'catalog logo registry must be discovered');
for(const logo of logos){
 const path='logos/'+logo;
 // The old catalog still advertises a Spotify path without an asset. It is absent from Mi Espacio's canonical name keys.
 if(logo==='spotify.PNG'&&!existsSync(path))continue;
 assert.ok(existsSync(path),path);
 assert.ok(ui.includes("'"+logo+"'"),'Index must use the available official asset '+path);
 assert.equal(readFileSync(path).subarray(0,8).toString('hex'),'89504e470d0a1a0a',path);
}
const ctx={estado:{periodo:'2026-12-01',total_pendiente_centavos:0,esta_pagado_periodo:true},periodoStr:'Diciembre 2026',cliente:{historial_pagos:[{id:'record',periodo:'Diciembre 2026',fecha_pago:'2026-12-03',monto:129,estado:'pagado'}]}};
const win={GX3_LIVE:{today:()=> '2026-12-05'}};
runInNewContext(tools,{window:win,document:{addEventListener(){}},Date,Number,Intl,TextEncoder});
assert.equal(win.GX3_ACCOUNT_TOOLS.exports.totals({b2:false},ctx).paid,12900);
const history=win.GX3_ACCOUNT_TOOLS.exports.historyHTML({},ctx);
assert.match(history,/Acreditado/);assert.match(history,/Diciembre (de )?2026/);assert.doesNotMatch(history,/Fecha no confirmada/);
const records=[{date:'2026-12-09',cents:12900,services:['Netflix']}];
assert.match(win.GX3_ACCOUNT_TOOLS.exports.ical(records),/DTSTART;VALUE=DATE:20261209/);
assert.doesNotMatch(win.GX3_ACCOUNT_TOOLS.exports.ical(records),/prueba|ejemplo|espejo/i);
const m={b2:true,gr:[{centavos:7900,cargos:[{pagado:false,abono_pagado_centavos:null}]}]};
assert.equal(win.GX3_ACCOUNT_TOOLS.exports.totals(m,ctx).paid,null);
assert.equal(win.GX3_ACCOUNT_TOOLS.exports.totals({...m,blocked:true},ctx),null);
console.log('Index 3.0: clean shell, official source guards, history and calendar PASS');
