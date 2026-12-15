// Browser regression for the actual Admin form; all requests mocked, no real money.
import assert from 'node:assert/strict';
import { financialDay as today, financialInstant } from './fixtures/reloj-financiero.mjs';
import {chromium,webkit} from 'playwright';
import {spawn} from 'node:child_process';
const bt=process.env.INDEX3_BROWSER==='webkit'?webkit:chromium;
const browser=await bt.launch({headless:true,...(process.env.GOXION_CHROMIUM_PATH&&bt===chromium?{executablePath:process.env.GOXION_CHROMIUM_PATH}:{}),args:bt===chromium?['--no-sandbox']:[]});
const origin='http://127.0.0.1:8893';
const server=spawn(process.execPath,['scripts/serve-preview.mjs'],{env:{...process.env,PORT:'8893'},stdio:'ignore'});
for(let i=0;i<90;i++){try{if((await fetch(origin+'/admin.html')).ok)break}catch{}await new Promise(r=>setTimeout(r,120))}
const id='00000000-0000-4000-8000-000000000001';
const plus=n=>new Date(Date.parse(today+'T12:00:00Z')+n*86400000).toISOString().slice(0,10);
const due=plus(-3),late=plus(-2),period=due.slice(0,7)+'-01';
try{
 for(const width of [320,390]){
 const page=await browser.newPage({viewport:{width,height:844},reducedMotion:'reduce',serviceWorkers:'block',timezoneId:'Asia/Tokyo'});
 await page.clock.setFixedTime(financialInstant);
 const calls=[],writes=[],errors=[];let slow=false,fail=false,settled=false;
 page.on('pageerror',e=>errors.push(e.message));
 await page.addInitScript(()=>{window.supabase={};window.GOXION_REALTIME={connect(){},disconnect(){},getStatus(){return 'SUBSCRIBED';}};});
 await page.routeWebSocket('**/*',s=>s.close());
 await page.route('**/*',async route=>{
  const req=route.request(),url=new URL(req.url());
  if(url.origin===origin)return route.continue();
  if(!url.pathname.startsWith('/functions/v1/'))return route.abort();
  const headers={'access-control-allow-origin':'*','access-control-allow-headers':'*','access-control-allow-methods':'POST, OPTIONS'};
  if(req.method()==='OPTIONS')return route.fulfill({status:204,headers});
  const endpoint=url.pathname.split('/').at(-1),body=req.postDataJSON()||{},action=body.accion,data=body.datos||{};
  const json=(v,status=200)=>route.fulfill({status,headers,contentType:'application/json',body:JSON.stringify(v)});
  const account={ok:true,cliente_id:id,periodo:period,estado:settled?'pagado':'vencido',total_actual:settled?0:115,total_pendiente_centavos:settled?0:11500,dias_atraso:3,subtotal:100,desglose:[{concepto:'Saldo',monto:115}]};
  if(endpoint==='login-admin')return json({ok:true,token:'qa-fecha-segura-only'});
  if(endpoint==='admin-datos')return json({ok:true,clientes:[{id,nombre:'Cliente Local',folio:'QA-01',estado:settled?'pagado':'pendiente',periodo_pendiente:period,dia_pago:+due.slice(8,10)}],catalogo:[],cliente_servicios:[],notificaciones:[],pagos:[],estados_financieros:[account]});
  if(action==='listar_admin')return json({ok:true,estados:[account]});
  if(action==='admin_cotizar_pago_externo'){
   const fecha=data.fecha_pago;calls.push(fecha);
   if(slow&&fecha===due)await new Promise(r=>setTimeout(r,400));
   if(fail&&fecha===due)return json({ok:false,error:'La fecha requiere conciliación.'},409);
   const amount=fecha===due?10000:fecha===late?10500:11500;
   return json({ok:true,resultado:{ok:true,cliente_id:id,periodo:period,modo:'mensual',fecha_calculo:fecha,total_pendiente_centavos:amount,obligaciones:[{vencimiento:due,saldo_pendiente_centavos:amount,mora_centavos:amount-10000,liquidado:false}]}});
  }
  if(action==='admin_registrar_pago_externo'){
   writes.push(data);settled=true;return json({ok:true,resultado:{ok:true}});
  }
  return json({ok:true,clientes:[],periodos:[],solicitudes:[],estados:[],tratos:[],reportes:[],notificaciones:[],comprobantes:[],resultado:{ok:true}});
 });
 await page.goto(origin+'/admin.html',{waitUntil:'domcontentloaded'});
 await page.getByLabel('Usuario',{exact:true}).fill('operador-local');
 await page.getByLabel('Contraseña',{exact:true}).fill('sin-acceso-real');
 await page.getByRole('button',{name:'Entrar al Admin'}).click();
 await page.locator('a[href="#clientes"]:visible').first().click();
 await page.locator('[data-client="'+id+'"]').first().click();
 await page.locator('[data-external-pay="'+id+'"]').click();
 const dlg=page.locator('#gx-fin-dialog'),date=dlg.getByLabel('Fecha en que recibiste el pago'),amount=dlg.getByLabel('Importe recibido (MXN)'),cta=dlg.locator('button[type=submit]');
 await dlg.getByText('Mora al',{exact:false}).waitFor({timeout:12000}).catch(async error=>{throw new Error('No se obtuvo la cotización inicial: '+await dlg.innerText()+'; llamadas: '+JSON.stringify(calls)+'; errores: '+JSON.stringify(errors),{cause:error})});
 assert.equal(await amount.inputValue(),'115.00');
 await date.fill(due);await dlg.getByText('Sin mora para la fecha seleccionada.').waitFor();
 assert.equal(await amount.inputValue(),'100.00');
 assert.equal(await cta.textContent(),'Acreditar $100.00');
 await date.fill(late);await dlg.getByText('Mora al',{exact:false}).waitFor();
 assert.equal(await amount.inputValue(),'105.00');
 await amount.fill('100.00');await dlg.getByLabel('Origen o referencia del comprobante').fill('Referencia ficticia de prueba');
 await dlg.locator('input[type=checkbox]').check();
 assert.equal(await cta.isDisabled(),true);
 await dlg.getByText('La diferencia con el saldo para esa fecha es',{exact:false}).waitFor();
 // A stale slow quote must not overwrite the new date, manual amount or confirmation.
 slow=true;await date.fill(due);await date.fill(late);
 await page.waitForTimeout(650);
 assert.equal(await amount.inputValue(),'100.00');
 assert.equal(await cta.textContent(),'Acreditar $105.00');
 assert.equal(await dlg.locator('input[type=checkbox]').isChecked(),false);
 fail=true;await date.fill(due);await dlg.getByText('La fecha requiere conciliación.',{exact:false}).waitFor();
 assert.equal(await cta.isDisabled(),true);
 fail=false;slow=false;await date.fill(late);await dlg.getByText('Mora al',{exact:false}).waitFor();
 await date.fill(due);await dlg.getByText('Sin mora para la fecha seleccionada.').waitFor();
 assert.equal(await amount.inputValue(),'100.00');
 await dlg.locator('input[type=checkbox]').check();
 await cta.waitFor();assert.equal(await cta.isDisabled(),false);
 assert.equal(await dlg.evaluate(d=>d.scrollWidth<=window.innerWidth),true);
 assert.equal(writes.length,0);
 await cta.click();
 await page.waitForFunction(()=>!document.querySelector('#gx-fin-dialog'));
 assert.equal(writes.length,1);assert.equal(writes[0].fecha_pago,due);assert.equal(writes[0].monto_centavos,10000);assert.ok(writes[0].operation_id);
 assert.deepEqual(errors,[]);console.log('Admin fecha de pago '+width+'px PASS',calls.length+' cotizaciones, 1 registro simulado');
 await page.close();
 }
}finally{await browser.close();server.kill()}
