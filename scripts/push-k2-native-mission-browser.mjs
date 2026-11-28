import {chromium,webkit} from 'playwright';
import {readFileSync} from 'node:fs';
import {createServer} from 'node:http';
import assert from 'node:assert/strict';
const root='preview/mi-espacio-v2/';
const file=p=>readFileSync(p,'utf8');
const html=file('ayuda-espejo-feed-v2.html').replace(/<script\b[\s\S]*?<\/script>/gi,'').replace(/<link\b[^>]*>/gi,'');
// Use a real local origin; never reach the production API. Broken image fallbacks
// in the candidate can repeatedly request the same missing asset, so return a
// valid image fixture rather than a 404 and wait only for the DOM.
const image='<svg xmlns="http://www.w3.org/2000/svg" width="40" height="40"><rect width="40" height="40" fill="transparent"/></svg>';
const server=createServer((req,res)=>{
 if(req.url==='/ayuda-espejo-feed-v2.html'){res.writeHead(200,{'Content-Type':'text/html; charset=utf-8'});res.end(html)}
 else{res.writeHead(404);res.end()}
});
await new Promise((resolve,reject)=>{server.once('error',reject);server.listen(0,'127.0.0.1',resolve)});
const origin='http://127.0.0.1:'+server.address().port;
const fixture=origin+'/ayuda-espejo-feed-v2.html';
try{
const engineName=process.env.BROWSER_ENGINE||'chromium';
const engines=[[engineName,engineName==='webkit'?webkit:chromium]];
for(const [name,engine] of engines){
 const browser=await engine.launch({headless:true,...(process.env.GOXION_TEST_CHROMIUM?{executablePath:process.env.GOXION_TEST_CHROMIUM,args:['--no-sandbox']}: {})});
 try{
  const page=await browser.newPage({viewport:{width:390,height:844},hasTouch:true,reducedMotion:'reduce'});
  const errors=[];page.on('pageerror',e=>errors.push(e.message));
  let services=[],requests=[],delayMain=50,progress=[];
  const tasks='Activa tus avisos [PUSH_PILOTO_ACTIVAR]\nComparte tu experiencia [PUSH_PILOTO_FEEDBACK]';
  await page.route('**/*',async route=>{
   const url=new URL(route.request().url());
   if(url.href===fixture)return route.continue();
   if(url.origin===origin&&url.pathname.startsWith('/api/')){
    const endpoint=url.pathname.split('/').at(-1),token=route.request().headers()['x-client-token'];
    requests.push(endpoint);
    if(endpoint==='mi-espacio'&&delayMain)await new Promise(r=>setTimeout(r,delayMain));
    const response={ok:true,cliente:{id:'customer-'+token,nombre:'Cliente '+token,estado:'pagado'},servicios:services,pagos:[],gamificacion:{misiones_activas:true,tareas:tasks,descuento:20,misiones_version:10,cupon_ciclo:5,cupon_reclamado_ciclo:4},misiones_progreso:progress,referidos:[],solicitudes:[],entregas:[],novedades:[],accesos:[],estado_cuenta:{estado:'pagado',esta_pagado_periodo:true}};
    return route.fulfill({contentType:'application/json',body:JSON.stringify(response)});
   }
   if(route.request().resourceType()==='image')return route.fulfill({contentType:'image/svg+xml',body:image});
   return route.abort();
  });
  await page.goto(fixture,{waitUntil:'domcontentloaded'});
  await page.addStyleTag({content:file('assets/css/ayuda.css')});
  await page.addStyleTag({content:file(root+'official-feed.css')});
  await page.addStyleTag({content:file('assets/css/push-pilot.css')});
  await page.evaluate(()=>{
   document.body.classList.remove('no-scroll','gx-v2-handoff-active');document.getElementById('gx-v2-handoff').hidden=true;
   localStorage.setItem('fixture-token','A');window.getCurrentClientKey=()=>localStorage.getItem('fixture-token')?'customer-'+localStorage.getItem('fixture-token'):'';
   window.GOXION_CORE={STORAGE:{CLIENT_TOKEN:'fixture-token'},SUPABASE_ORIGIN:location.origin,endpoint:x=>location.origin+'/api/'+x};
   window.GOXY_ROBOT={mount(){}};window.missionActions=[];window.GOXION_PUSH_K3={openMission:kind=>window.missionActions.push(kind),openSettings:()=>window.missionActions.push('settings')};
   window.switchTab=(name,opts)=>{
    window.lastNavigate={name,opts};
    for(const el of document.querySelectorAll('.view'))el.classList.remove('active');
    for(const id of ['view-inicio','view-dashboard','view-catalogo','view-soporte'])document.getElementById(id).classList.remove('active');
    document.getElementById(name==='inicio'?'view-dashboard':'view-'+name).classList.add('active');
   };
   window.cerrarSesion=()=>{localStorage.removeItem('fixture-token');window.dispatchEvent(new Event('goxion:client-logout'))};
   window.scrollLog=[];
   Element.prototype.scrollIntoView=function(){window.scrollLog.push(this.id||this.dataset.service||this.className)};
   switchTab('inicio');
  });
  for(const path of [root+'feed-reads.js',root+'v2-data.js',root+'feed-continuity.js',root+'official-feed-runtime-k3.js',root+'official-feed-host.js'])await page.addScriptTag({content:file(path)});
  await page.waitForFunction(()=>window.GOXION_V2_CLIENT_ID==='customer-A');
  await page.waitForFunction(()=>!document.getElementById('gxi-shell').hidden);delayMain=0;
  const dest=(action,ref='')=>page.evaluate(({action,ref})=>window.GOXION_V2_NOTIFICATION_DESTINATION(action,ref),{action,ref});

  await dest('coupon');const panel=page.locator('#gxb-panel');await panel.waitFor({state:'visible'});
  await panel.getByText('Conéctate a GOXION',{exact:true}).waitFor();
  assert.equal(await panel.locator('.gxb-task-row').count(),2);
  assert.equal(await panel.locator('.gx-mission-task-info').count(),2);
  assert.equal(await panel.locator('.gx-mission-task-hint:visible').count(),0);
  const first=panel.getByRole('button',{name:'Cómo completar Activa tus avisos'}),second=panel.getByRole('button',{name:'Cómo completar Comparte tu experiencia'});
  await first.click();assert.equal(await first.getAttribute('aria-expanded'),'true');
  assert(await panel.getByText('Activa los avisos desde la campana.',{exact:false}).isVisible());
  assert.equal(await page.evaluate(()=>window.missionActions.length),0);
  await second.click();assert.equal(await first.getAttribute('aria-expanded'),'false');assert.equal(await second.getAttribute('aria-expanded'),'true');
  assert(await panel.getByText('Envía un aviso de prueba y responde',{exact:false}).isVisible());
  await second.click();assert.equal(await panel.locator('.gx-mission-task-hint:visible').count(),0);
  await panel.getByRole('button',{name:'Realizar Activa tus avisos'}).click();await page.waitForFunction(()=>window.missionActions.includes('push_piloto_activar'));
  await dest('coupon');await panel.waitFor({state:'visible'});
  await panel.getByRole('button',{name:'Realizar Comparte tu experiencia'}).click();await page.waitForFunction(()=>window.missionActions.includes('push_piloto_feedback'));
  // Server receipts update the real progress, not the preview. Fresh fetch is triggered explicitly.
  progress=[{mision_index:0,misiones_version:10,mision_key:tasks.split('\n')[0]}];
  await page.evaluate(()=>window.dispatchEvent(new Event('goxion:push-mission')));
  await page.waitForFunction(()=>document.querySelector('[data-gxb=mission]')?.textContent.includes('1/2'));
  await dest('coupon');await panel.waitFor({state:'visible'});assert.equal(await panel.locator('.gx-mission-task-info').count(),1);
  progress.push({mision_index:1,misiones_version:10,mision_key:tasks.split('\n')[1]});
  await page.evaluate(()=>window.dispatchEvent(new Event('goxion:push-mission')));
  await page.waitForFunction(()=>document.querySelector('[data-gxb=mission]')?.textContent.includes('2/2'));
  await panel.getByText('¡Completaste tus actividades!').waitFor();
  assert.equal(await panel.getByRole('button',{name:'Aplicar cupón'}).count(),0);
  if(process.env.K3_SCREENSHOTS){const {mkdirSync}=await import('node:fs');mkdirSync(process.env.K3_SCREENSHOTS,{recursive:true});await page.screenshot({path:process.env.K3_SCREENSHOTS+'/mission-2-of-2.png',animations:'disabled'});}
  assert.deepEqual(errors,[]);
  console.log(name+': native mission information, specific actions and server progress 0/2 to 2/2 OK');
 }finally{await browser.close()}
}
}finally{await new Promise(resolve=>server.close(resolve))}
