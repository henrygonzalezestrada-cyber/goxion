// Regression of the real Admin UI; synthetic endpoint replies only.
import assert from 'node:assert/strict';
import { financialDay as today, financialInstant } from './fixtures/reloj-financiero.mjs';
import {chromium,webkit} from 'playwright';
import {spawn} from 'node:child_process';
const bt=process.env.INDEX3_BROWSER==='webkit'?webkit:chromium;
const browser=await bt.launch({headless:true,args:bt===chromium?['--no-sandbox']:[]});
const origin='http://127.0.0.1:8893';
const server=spawn(process.execPath,['scripts/serve-preview.mjs'],{env:{...process.env,PORT:'8893'},stdio:'ignore'});
for(let i=0;i<90;i++){try{if((await fetch(origin+'/admin.html')).ok)break}catch{}await new Promise(r=>setTimeout(r,120))}
const id='00000000-0000-4000-8000-000000000001';
const first=today.slice(0,7)+'-01',next=new Date(first+'T12:00:00Z');next.setUTCMonth(next.getUTCMonth()+1);
const second=next.toISOString().slice(0,10);
try{
 for(const width of [320,390]){
  const page=await browser.newPage({viewport:{width,height:844},reducedMotion:'reduce',serviceWorkers:'block',timezoneId:'Asia/Tokyo'});
  await page.clock.setFixedTime(financialInstant);
  const writes=[],errors=[];let period=first,failReads=false,suspended=false;
  page.on('pageerror',e=>errors.push(e.message));
  await page.addInitScript(()=>{window.supabase={};window.GOXION_REALTIME={connect(){},disconnect(){},getStatus(){return 'SUBSCRIBED';}};});
  await page.routeWebSocket('**/*',s=>s.close());
  await page.route('**/*',async route=>{
   const req=route.request(),url=new URL(req.url());if(url.origin===origin)return route.continue();
   if(!url.pathname.startsWith('/functions/v1/'))return route.abort();
   const headers={'access-control-allow-origin':'*','access-control-allow-headers':'*','access-control-allow-methods':'POST, OPTIONS'};
   if(req.method()==='OPTIONS')return route.fulfill({status:204,headers});
   const endpoint=url.pathname.split('/').at(-1),body=req.postDataJSON()||{},action=body.accion,data=body.datos||{};
   const json=(v,status=200)=>route.fulfill({status,headers,contentType:'application/json',body:JSON.stringify(v)});
   const account={ok:true,cliente_id:id,periodo:period,estado:suspended?'suspendido':'pendiente',total_actual:115,total_pendiente_centavos:11500,subtotal:115,desglose:[{concepto:'Saldo',monto:115}]};
   if(endpoint==='login-admin')return json({ok:true,token:'qa-local-only'});
   if(endpoint==='admin-datos'){
    if(failReads)return route.abort();
    return json({ok:true,clientes:[{id,nombre:'Cliente Local',folio:'QA-01',estado:account.estado,periodo_pendiente:period,dia_pago:15}],catalogo:[],cliente_servicios:[],notificaciones:[],pagos:[],estados_financieros:[account]});
   }
   if(action==='listar_admin')return json({ok:true,estados:[account]});
   if(action==='estado_operativo_admin'){
    writes.push(data);
    if(writes.length===1){period=second;return json({ok:false,error:'FIN_SALDO_O_PERIODO_DESACTUALIZADO',codigo:'FIN_SALDO_O_PERIODO_DESACTUALIZADO'},409)}
    suspended=true;return json({ok:true,resultado:{ok:true,estado:'suspendido'}});
   }
   return json({ok:true,clientes:[],periodos:[],solicitudes:[],estados:[],tratos:[],reportes:[],notificaciones:[],comprobantes:[],resultado:{ok:true}});
  });
  await page.goto(origin+'/admin.html',{waitUntil:'domcontentloaded'});
  await page.getByLabel('Usuario',{exact:true}).fill('operador-local');await page.getByLabel('Contraseña',{exact:true}).fill('sin-acceso-real');await page.getByRole('button',{name:'Entrar al Admin'}).click();
  await page.locator('a[href="#clientes"]:visible').first().click();
  await page.locator('[data-client="'+id+'"]').first().click();
  await page.locator('#detail summary[aria-label="Más acciones"]').click();
  await page.locator('#detail [data-feature="status"]').click();
  await page.locator('#detail [data-action="suspend"]').click();
  const dlg=page.locator('#gx-fin-dialog'),reason=dlg.locator('textarea'),confirm=dlg.locator('input[type="checkbox"]'),cta=dlg.locator('button[type="submit"]');
  await dlg.waitFor();
  await reason.fill('QA decisión administrativa');
  await confirm.check();
  failReads=true;
  await page.evaluate(()=>window.dispatchEvent(new CustomEvent('goxion:realtime',{detail:{scope:'resync'}})));
  await page.waitForTimeout(1500);
  await cta.click();
  try{await dlg.getByRole('button',{name:'Consultar periodo actual'}).waitFor({timeout:8000})}catch(err){console.error('QA solicitud:',writes.length,'estado:',await dlg.locator('[role=status]').textContent());throw err}
  assert.equal(writes.length,1);
  assert.equal(writes[0].periodo,first);
  assert.equal(await reason.inputValue(),'QA decisión administrativa');
  assert.equal(await confirm.isChecked(),false);
  failReads=false;
  await dlg.getByRole('button',{name:'Consultar periodo actual'}).click();
  await dlg.getByText('Periodo a confirmar: '+second.slice(0,7),{exact:true}).waitFor();
  assert.equal(await reason.inputValue(),'QA decisión administrativa');
  await confirm.check();await cta.click();
  await dlg.waitFor({state:'hidden'});
  assert.equal(writes.length,2);
  assert.equal(writes[1].periodo,second);
  assert.notEqual(writes[0].operation_id,writes[1].operation_id);
  assert.equal(writes[1].motivo,writes[0].motivo);
  assert.deepEqual(errors,[]);
  console.log('Admin estado operativo y periodo actualizado '+width+'px PASS');
  await page.close();
 }
}finally{await browser.close();server.kill()}
