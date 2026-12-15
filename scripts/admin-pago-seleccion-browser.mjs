// Browser regression for the flexible Admin form; all requests mocked, no real money.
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
 const calls=[],writes=[],errors=[];let fail=true,incomplete=true,settled=false,failedWrite=false;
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
   if(fail)return json({ok:false,error:'Consulta temporalmente no disponible.'},503);
   return json({ok:true,resultado:{ok:true,cliente_id:id,periodo:period,modo:'multifecha',modo_captura:'seleccion_v1',fecha_calculo:fecha,total_pendiente_centavos:incomplete?20100:20000,obligaciones:[
    {origen_tipo:'acceso',origen_id:'00000000-0000-4000-8000-000000000011',nombre:'Netflix QA',vencimiento:due,saldo_pendiente_centavos:10000,mora_centavos:0,liquidado:false,admite_abono:true},
    {origen_tipo:'acceso',origen_id:'00000000-0000-4000-8000-000000000012',nombre:'Max QA',vencimiento:late,saldo_pendiente_centavos:10000,mora_centavos:0,liquidado:false,admite_abono:true}]}});
  }
  if(action==='admin_registrar_pago_externo_seleccion'){
   writes.push(data);
   if(!failedWrite){failedWrite=true;return json({ok:false,error:'Resultado no confirmado.'},503)}
   settled=true;return json({ok:true,resultado:{ok:true,repetida:true}});
  }
  if(action==='admin_registrar_pago_externo')throw Error('Legacy write must not be called for a selection');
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
 await dlg.getByText('Consulta temporalmente no disponible.').waitFor();
 assert.equal(await cta.isDisabled(),true);
 fail=false;
 await dlg.getByRole('button',{name:'Volver a consultar'}).click();
 await dlg.getByText('El desglose del periodo no coincide con el saldo.',{exact:false}).waitFor();
 assert.equal(await cta.isDisabled(),true);
 incomplete=false;
 await dlg.getByRole('button',{name:'Volver a consultar'}).click();
 await dlg.getByText('Sin mora para la fecha seleccionada.').waitFor();
 assert.equal(await amount.inputValue(),'200.00');
 assert.equal(await amount.evaluate(el=>el.readOnly),true);
 await dlg.getByLabel('Importe de Netflix QA 1').fill('40.00');
 assert.equal(await amount.inputValue(),'140.00');
 await dlg.getByRole('checkbox',{name:/Max QA/}).uncheck();
 assert.equal(await amount.inputValue(),'40.00');
 assert.equal(await amount.evaluate(el=>el.readOnly),false);
 await amount.fill('35.00');
 await dlg.getByLabel('Origen o referencia del comprobante').fill('Referencia ficticia de prueba');
 await dlg.getByLabel('Confirmo que recibí el importe indicado y revisé su aplicación.').check();
 assert.equal(await cta.isDisabled(),false);
 await dlg.getByText('Quedará pendiente del periodo: $165.00.').waitFor();
 assert.equal(writes.length,0);
 assert.equal(await dlg.evaluate(d=>d.scrollWidth<=window.innerWidth),true);
 await cta.click();
 await dlg.getByText('No se confirmó el resultado.',{exact:false}).waitFor();
 await amount.fill('36.00');
 await dlg.getByLabel('Confirmo que recibí el importe indicado y revisé su aplicación.').check();
 assert.equal(await cta.isDisabled(),true);
 await dlg.getByText('El intento anterior no se confirmó.',{exact:false}).waitFor();
 await amount.fill('35.00');
 await dlg.getByLabel('Confirmo que recibí el importe indicado y revisé su aplicación.').check();
 if(width===390){
  await page.reload();
  await page.locator('[data-client="'+id+'"]').first().click();
  await page.locator('[data-external-pay="'+id+'"]').click();
  await dlg.getByRole('heading',{name:'Verificar pago anterior'}).waitFor();
  assert.equal(writes.length,1);
  await dlg.getByRole('button',{name:'Reintentar confirmación'}).click();
 }else await cta.click();
 await page.waitForFunction(()=>!document.querySelector('#gx-fin-dialog'));
 assert.equal(writes.length,2);assert.deepEqual(writes[0],writes[1]);assert.equal(writes[0].fecha_pago,today);
 assert.equal(await page.evaluate(()=>sessionStorage.getItem('goxion:pagos-por-confirmar-v1')),null);
 assert.deepEqual(writes[0].asignaciones,[{origen_tipo:'acceso',origen_id:'00000000-0000-4000-8000-000000000011',monto_centavos:3500,saldo_esperado_centavos:10000}]);
 assert.deepEqual(errors,[]);console.log('Admin selección '+width+'px PASS');
 await page.close();
 }
}finally{await browser.close();server.kill()}
