// Mismo contrato financiero, tres interfaces auténticas. Sólo transportes locales simulados.
import assert from 'node:assert/strict';
import { financialInstant } from './fixtures/reloj-financiero.mjs';
import { accounts, accountReads, clientId, future as later } from './fixtures/cuentas-cliente.mjs';
import {spawn} from 'node:child_process';
import {chromium,webkit} from 'playwright';

const engine=process.env.INDEX3_BROWSER==='webkit'?webkit:chromium;
const browser=await engine.launch({headless:true,args:engine===chromium?['--no-sandbox']:[]});
const origin='http://127.0.0.1:8878';
const server=spawn(process.execPath,['scripts/serve-preview.mjs'],{env:{...process.env,PORT:'8878'},stdio:'ignore'});
const amounts=text=>Array.from(text.matchAll(/\$\s*([\d,]+(?:\.\d{1,2})?)/g),m=>Math.round(Number(m[1].replace(/,/g,''))*100));
const cases=accounts.filter(scenario=>scenario.name);

async function check(scenario){
 const {ordinary,pack,ordinaryDue,invalid}=scenario;
 const b2=ordinaryDue!==undefined;
 const read=accountReads(scenario);
 const context=await browser.newContext({viewport:{width:390,height:844},reducedMotion:'reduce',serviceWorkers:'block',timezoneId:'Asia/Tokyo'});
 await context.clock.setFixedTime(financialInstant);
 const errors=[];
 await context.addInitScript(()=>{localStorage.setItem('goxion_client_token','qa-local');window.supabase={};window.GOXION_REALTIME={connect(){},disconnect(){},getStatus(){return 'SUBSCRIBED'}}});
 await context.routeWebSocket('**/*',ws=>ws.close());
 await context.route('**/*',async route=>{
  const req=route.request(),url=new URL(req.url());
  if(url.origin===origin)return route.continue();
  const headers={'access-control-allow-origin':'*','access-control-allow-methods':'POST, OPTIONS, GET','access-control-allow-headers':'*'};
  const json=v=>route.fulfill({status:200,headers,contentType:'application/json',body:JSON.stringify(v)});
  if(req.method()==='OPTIONS')return route.fulfill({status:204,headers});
  if(url.pathname.startsWith('/rest/v1/'))return json([]);
  if(!url.pathname.startsWith('/functions/v1/'))return route.abort();
  const path=url.pathname.split('/').pop(),body=req.postDataJSON()||{};
  return json(read(path,body));
 });
 const [admin,index,space]=await Promise.all([context.newPage(),context.newPage(),context.newPage()]);
 for(const page of [admin,index,space])page.on('pageerror',e=>errors.push(e.message));
 try{
  await Promise.all([admin.goto(origin+'/admin.html'),index.goto(origin+(b2?'/preview/integracion-b2/index.html?f3=1&cliente=qa-prepago':'/index.html?cliente=qa-prepago')),space.goto(origin+'/ayuda.html')]);
  await admin.getByLabel('Usuario',{exact:true}).fill('operador');await admin.getByLabel('Contraseña',{exact:true}).fill('local');await admin.getByRole('button',{name:'Entrar al Admin'}).click();
  await admin.locator('a[href="#clientes"]:visible').first().click();await admin.locator('[data-client="'+clientId+'"]').first().click();
  const adminBalance=admin.locator('#detail .client-heading-balance'),screen=index.locator('#gx3-screen');
  await adminBalance.waitFor();await screen.waitFor();
  await space.waitForFunction(()=>window.GOXION_V2_CLIENT_ID==='00000000-0000-4000-8000-000000000001',null,{timeout:10000});
  const meta=space.locator('#focus-meta'),info=space.locator('#gxi-account-info');
  if(invalid){
   assert.deepEqual(amounts(await adminBalance.innerText()),[]);
   await index.getByRole('heading',{name:'Saldo sin verificar',exact:true}).waitFor();
   assert.doesNotMatch(await info.textContent(),/\$|Saldo combinado/);
   assert.match(await space.locator('#focus-title').textContent(),/sincronizando/);
  }else{
   const expected=scenario.due;
   assert.ok(amounts(await adminBalance.innerText()).includes(expected),await adminBalance.innerText());
   assert.ok(amounts(await screen.locator('#gx3-hero').innerText()).includes(expected),await screen.locator('#gx3-hero').innerText());
   assert.ok(amounts(await info.textContent()).includes(expected),await info.textContent());
   assert.equal(await screen.getByRole('heading',{name:'Paquetes prepagados',exact:true}).count(),0);
   const details=screen.locator('#gx3-current .gx3-service-list > li').filter({hasText:'Prime Video'});
   assert.equal(await details.count(),1);
   assert.doesNotMatch(await screen.locator('#gx3-other').textContent(),/Prime Video/);
   if(pack)assert.ok(amounts(await meta.innerText()).includes(expected),await meta.innerText());
   else{assert.match(await details.innerText(),/Próximo cobro/);assert.match(await meta.innerText(),/Renovación de paquete/);}
   if(b2){
    const range=screen.locator('#gx3-all');
    await range.click();
    await screen.locator('#gx3-current .gx3-all-group').first().waitFor();
    assert.deepEqual(amounts(await screen.locator('#gx3-hero').innerText()),[ordinary]);
    const breakdown=screen.locator('#gx3-breakdown');
    await breakdown.locator('summary').click();
    assert.deepEqual(amounts(await breakdown.locator('li').filter({hasText:'Prime Video'}).innerText()),[pack]);
    assert.deepEqual(amounts(await breakdown.locator('dl').innerText()),[ordinary+pack]);
    await range.click();
    const futurePayment=screen.locator('[data-gx3-select="'+later+'"]');
    await futurePayment.click();
    assert.deepEqual(amounts(await screen.locator('#gx3-hero .gx3-amount').textContent()),[ordinary-ordinaryDue], 'Importe del vencimiento elegido');
    await screen.locator('#gx3-proof').click();
    await index.locator('#payment-modal[aria-hidden="false"]').waitFor();
    assert.deepEqual(amounts(await index.locator('#gx3-proof-amount').innerText()),[ordinary-ordinaryDue],'Importe del comprobante futuro');
    await index.keyboard.press('Escape');
    await index.locator('#payment-modal[aria-hidden="true"]').waitFor({state:'hidden'});
    await range.click();
    await range.click();
   }
   if(ordinary){
    assert.equal((await screen.locator('#gx3-proof').innerText()).trim(),'Reportar pago de servicios');
    assert.deepEqual(amounts(await screen.locator('#gx3-proof').innerText()),[],'El CTA no repite un segundo importe');
    await screen.locator('#gx3-proof').click();
    await index.locator('#payment-modal[aria-hidden="false"]').waitFor();
    assert.match(await index.locator('#payment-modal [data-gx3-scope]').innerText(),/^Servicios · /);
    const sheetAmount=await index.locator('#gx3-proof-amount').innerText();
    assert.equal(Math.round(Number(sheetAmount.replace(/[^0-9.]/g,''))*100),ordinaryDue??ordinary,sheetAmount);
   }else assert.equal(await screen.locator('#gx3-proof').count(),0);
  }
  assert.deepEqual(errors,[]);console.log(scenario.name+' PASS');
 }finally{await context.close();}
}
try{
 for(let i=0;i<90;i++){try{if((await fetch(origin+'/admin.html')).ok)break;}catch{}await new Promise(r=>setTimeout(r,100));}
 for(const scenario of cases)await check(scenario);
}finally{await browser.close();server.kill();}
