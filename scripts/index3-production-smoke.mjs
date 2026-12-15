import assert from 'node:assert/strict';
import { chromium, webkit } from 'playwright';
import {spawn} from 'node:child_process';
import {readFile} from 'node:fs/promises';
import {renderDocument} from '../docs/edge/documentos-cuenta/pdf.mjs';
const browserType=process.env.INDEX3_BROWSER==='webkit'?webkit:chromium;
const browser=await browserType.launch({...(process.env.CHROMIUM_PATH?{executablePath:process.env.CHROMIUM_PATH}:{}),headless:true,args:browserType===chromium?['--no-sandbox']:[]});
const origin=process.env.INDEX3_TEST_ORIGIN||'http://127.0.0.1:8876';
const server=process.env.INDEX3_TEST_ORIGIN?null:spawn(process.execPath,['scripts/serve-preview.mjs'],{env:{...process.env,PORT:'8876'},stdio:'ignore'});
for(let i=0;i<90;i++){try{if((await fetch(origin+'/index.html')).ok)break}catch{}await new Promise(r=>setTimeout(r,120));}
const id='10000000-0000-4000-8000-000000000001', uuid=n=>'10000000-0000-4000-8000-'+String(n).padStart(12,'0');
const date=new Date();const day=new Intl.DateTimeFormat('sv-SE',{timeZone:'America/Mexico_City',year:'numeric',month:'2-digit',day:'2-digit'}).format(date);
const future=n=>new Date(Date.parse(day+'T12:00:00Z')+n*86400000).toISOString().slice(0,10);
const periodo=day.slice(0,7)+'-01';
// Actual production names and assets used by Ayuda; neither mocks nor remote image hosts.
const platformLogos=[
 ['Netflix Premium','netflix.PNG'],['Disney+ Premium','disney.PNG'],
 ['Max Platino','hbo-max.PNG'],['Amazon Prime Video','prime-video.PNG'],
 ['YouTube Premium','youtube.PNG'],['Crunchyroll Mega fan','crunchyroll.PNG'],
 ['ViX Premium','vix.PNG'],['Google One 2TB','google-one.PNG'],
 ['Microsoft 365','microsoft.PNG'],['Servicio nuevo',null]
];
async function run(mode){
 const page=await browser.newPage({viewport:{width:390,height:844},serviceWorkers:'block'});
 const errors=[],writes=[],docs=[];page.on('pageerror',e=>errors.push(e.message));
 const b2=mode.startsWith('b2'),bad=mode==='b2bad',noauth=mode==='noauth',review=mode==='review',settled=mode==='settled',demo=mode==='demo';
 const renew=mode==='b2renew';
 const logoMode=['logos','b2logos','logoerror'].includes(mode);
 const amount=logoMode?platformLogos.length*12900:settled?0:b2?20800:12900;
 const client={id,clave:'qa-local',nombre:'Cliente Local',folio:'LOCAL',estado:settled?'pagado':'pendiente',pago_en_revision:review};
 const state={ok:true,codigo:b2?'B2_VERIFICADO':'GLOBAL_VERIFICADO',cliente_id:id,fuente_financiera:'supabase:goxion_hibrido_contrato_unico_v1',contrato_financiero:{modo:'oficial',version:'2.0'},fuente_saldo:b2?'obligaciones_b2':'global_legacy',publicable:true,cobrable:false,permitir_pago_global:false,periodo,fecha_corte:future(3),estado:settled?'pagado':'por_vencer',total_pendiente_centavos:amount,total_actual:amount/100,subtotal:amount/100,esta_pagado_periodo:settled,pago_en_revision:review,desglose:[]};
 const cargo=(n,vence,centavos,servicio)=>({cargo_id:uuid(n),acceso_id:uuid(n+20),ordinal:1,servicio,vence,total_centavos:centavos,base_centavos:centavos,principal_centavos:centavos,descuento_centavos:0,descuento_comercial_centavos:0,mora_centavos:0,pagado:false});
 let quote={ok:true,cliente_id:id,ciclo_id:uuid(90),periodo,cobrable:true,total_pendiente_centavos:logoMode?amount:20800,cargos:logoMode?platformLogos.map(([name],i)=>cargo(i+100,future(3),12900,name)):[cargo(2,future(3),12900,'Netflix Premium'),cargo(3,future(8),7900,'HBO Max')]};
 if(renew){
  const oldPeriod=new Date(Date.parse(periodo+'T12:00:00Z')-86400000).toISOString().slice(0,7)+'-01';
  const oldDue=new Date(Date.parse(periodo+'T12:00:00Z')-86400000).toISOString().slice(0,10);
  const newDue=day,futureDue=future(15);
  const row=(n,cycle,p,vence,total,mora=0)=>({...cargo(n,vence,total,'ViX Premium'),ciclo_id:uuid(cycle),periodo:p,base_centavos:4900,principal_centavos:4900,mora_centavos:mora});
  quote={...quote,periodo:oldPeriod,ciclos:[uuid(90),uuid(91)],periodos_abiertos:2,permite_pago_total:false,total_pendiente_centavos:16170,total_exigible_centavos:11270,cargos:[row(2,90,oldPeriod,oldDue,6370,1470),row(3,91,periodo,newDue,4900),row(4,91,periodo,futureDue,4900)]};
  Object.assign(state,{periodo:oldPeriod,fecha_corte:oldDue,estado:'vencido',periodos_abiertos:2,total_pendiente_centavos:16170,total_exigible_centavos:11270,total_actual:161.70,subtotal:147});
 }
 if(!noauth)await page.addInitScript(()=>localStorage.setItem('goxion_client_token','qa-local-only-never-real-session'));
 // No production HTTP or websocket may escape this test, including CDN.
 await page.route('**/*',async route=>{
  const req=route.request(),url=new URL(req.url());
  if(url.origin===origin){
   if(mode==='logoerror'&&url.pathname.endsWith('/logos/youtube.PNG'))return route.abort();
   return route.continue();
  }
  if(url.hostname==='cdn.jsdelivr.net')return route.fulfill({contentType:'application/javascript',body:'/* realtime isolated locally */'});
  if(!url.pathname.startsWith('/functions/v1/'))return route.abort();
  const path=url.pathname.split('/').at(-1);let body={};try{body=req.postDataJSON()||{}}catch{}
  const json=(value,status=200)=>route.fulfill({status,headers:{'access-control-allow-origin':'*','access-control-allow-headers':'*','access-control-allow-methods':'POST, OPTIONS'},contentType:'application/json',body:JSON.stringify(value)});
  if(req.method()==='OPTIONS')return json({},204);
  if(path==='mi-espacio'&&!body.modo)return json({ok:true,cliente:client,servicios:logoMode?platformLogos.map(([nombre],i)=>({id:uuid(i+200),nombre,monto:129})):[{id:uuid(4),nombre:'Netflix Premium',monto:129},...(b2?[{id:uuid(5),nombre:'HBO Max',monto:79}]:[])],pagos:[{id:uuid(7),fecha:day,periodo:periodo,estado:'pagado',monto:129}]});
  if(path==='estado-financiero')return json({ok:true,estado_financiero:state});
  if(path==='periodo-cobro')return json({ok:true,periodo_pendiente:periodo});
  if(path==='trato-justo')return json({ok:true,compensaciones:[]});
  if(path==='estado-cuenta-beta')return json({ok:true,estado_cuenta:state});
  if(path==='estado-financiero-b2-beta'&&body.accion==='mi_estado')return json({ok:true,modo:'b2_multifecha',calendario_financiero:bad?{...quote,cliente_id:uuid(44)}:quote});
  if(path==='estado-financiero-b2-beta'&&body.accion==='mi_prorroga')return json({ok:true,modo:b2?'b2_multifecha':'global',puede_solicitar:false,fecha_servidor:day});
  if(path==='documentos-cuenta'){
   docs.push(body.accion);
   const pagos=[{ref:'pago:'+uuid(7),fecha:day,periodo,centavos:12900,concepto:'Pago registrado'},
     {ref:'captura:'+uuid(8),fecha:day,periodo,centavos:14900,concepto:'Pago de varios conceptos',partidas:[{concepto:'Mensualidad',centavos:5000},{concepto:'Paquete',centavos:9900}]}];
   if(body.accion==='catalogo')return json({ok:true,cliente_id:id,recibos:pagos,periodos:[{periodo,actual:true}]});
   if(body.accion==='emitir'){
    const kind=body.datos.tipo,ref=body.datos.ref;
    assert.ok((kind==='receipt'&&pagos.some(p=>p.ref===ref))||(kind==='statement'&&ref===periodo));
    const movement=pagos.find(p=>p.ref===ref)||pagos[0];
    const pdf=renderDocument({id:uuid(98),emitido_en:day+'T15:00:00Z',sello:'f'.repeat(64),payload:{tipo:kind,periodo,cuenta:'Cuenta local',folio_cuenta:'CONTROL',movimiento:movement,movimientos:[movement],alcance:'historial_parcial'}});
    return json({ok:true,cliente_id:id,id:uuid(98),pdf_base64:Buffer.from(pdf,'ascii').toString('base64')});
   }
  }
  writes.push(path); return json({ok:false,error:'Write denied by local test'},403);
 });
 await page.routeWebSocket('**/*',ws=>ws.close());
 await page.goto(origin+(b2?'/preview/integracion-b2/index.html?f3=1&cliente=qa-local':demo?'/preview/integracion-b2/index.html?demo=1&cliente=b2-demo':'/index.html?cliente=qa-local'),{waitUntil:'domcontentloaded'});
 await page.waitForSelector('#gx3-screen',{timeout:10000});
 const screen=page.locator('#gx3-screen');assert.equal(await page.locator('.gx3-qa,#gx3-use-sample').count(),0);
 if(logoMode){
  await page.locator('#gx3-proof').waitFor();
  for(const [name,file] of platformLogos){
   const row=screen.locator('.gx3-service-list li').filter({has:page.getByText(name,{exact:true})}).first();
   await row.waitFor();
   if(!file||(mode==='logoerror'&&file==='youtube.PNG')){
    await row.locator('.gx3-generic').waitFor();
    assert.equal(await row.locator('img.gx3-service-logo').count(),0,name);
   }else{
    const img=row.locator('img.gx3-service-logo');
    await img.waitFor();
    assert.equal(await img.getAttribute('src'),'./logos/'+file,name);
    const decoded=await img.evaluate(async el=>{await el.decode();return el.naturalWidth>0&&el.naturalHeight>0});
    assert.equal(decoded,true,name+' image must decode');
   }
  }
 }else if(renew){
  await page.getByText('Saldo exigible',{exact:true}).first().waitFor();
  assert.match(await page.locator('#gx3-hero').innerText(),/112\.70/);
  assert.equal(await page.locator('#gx3-proof').count(),0);
  assert.equal(await page.locator('[data-gx3-select="todo"]').count(),0);
  const select=async r=>{
   const button=page.locator('[data-gx3-select="'+r.vence+'|'+r.ciclo_id+'"]');
   await button.waitFor({state:'attached'});
   if(!await button.isVisible())await button.locator('xpath=ancestor::details/summary').click();
   await button.click();
  };
  await select(quote.cargos[1]);await page.locator('#gx3-proof').waitFor();
  assert.match(await page.locator('#gx3-hero').innerText(),/49\.00/);
  await page.locator('[data-gx3-select=""]').click();
  assert.match(await page.locator('#gx3-hero').innerText(),/112\.70/);
  await select(quote.cargos[0]);
  assert.match(await page.locator('#gx3-hero').innerText(),/63\.70/);
 }else if(noauth||bad||demo){assert.match(await screen.innerText(),/Saldo sin verificar/);assert.equal(await page.locator('#gx3-proof,#gx3-pay,#gx3-documents').count(),0);}
 else if(review||settled){assert.match(await screen.innerText(),review?/Comprobante en revisión/:/Nada por aquí/);assert.equal(await page.locator('#gx3-pay,#gx3-proof').count(),0);}
 else {
  await page.locator('#gx3-proof').waitFor();assert.match(await screen.innerText(),/129\.00/);
  if(b2){const all=page.locator('[data-gx3-select="todo"]');await all.click();assert.match(await screen.innerText(),/208\.00/);}
  await page.locator('#gx3-pay').click();await page.waitForSelector('#bank-modal[aria-hidden="false"]');assert.equal(await page.locator('#gx-bank-list .gx-wallet-card').count(),2);
  await page.locator('#bank-modal .gx-bank-close').click();
  await page.locator('#gx3-proof').click();await page.waitForSelector('#payment-modal[aria-hidden="false"]');
  assert.match(await page.locator('#gx3-proof-amount').innerText(),b2?/208\.00/:/129\.00/);
  await page.locator('#payment-modal .close-modal').click();
  await page.locator('#gx3-history summary').click();await page.locator('#gx3-history-period').waitFor();
  // The history is revealed by the approved WAAPI accordion transition.
  await page.waitForFunction(()=>document.querySelector('#gx3-history')?.innerText.includes('Acreditado'),null,{timeout:3000});
  assert.match(await page.locator('#gx3-history').innerText(),/Acreditado/);
  assert.deepEqual(docs,[],'no eager request');
  await page.locator('#gx3-documents summary').click();
  await page.locator('#gx3-statement-period').waitFor();
  assert.deepEqual(docs,['catalogo']);
  await page.locator('#gx3-statement').click();
  await page.getByRole('button',{name:'Descargar PDF',exact:true}).waitFor();
  const statementDownload=page.waitForEvent('download');await page.locator('#gx3-statement').click();
  assert.match((await statementDownload).suggestedFilename(),/GOXION-estado-de-cuenta.*\.pdf$/);
  assert.equal(await page.locator('#gx3-receipt').isDisabled(),true);
  await page.locator('#gx3-receipt-select').selectOption(b2?'captura:'+uuid(8):'pago:'+uuid(7));
  await page.locator('#gx3-receipt').click();
  await page.getByRole('button',{name:'Descargar recibo',exact:true}).waitFor();
  const receiptDownload=page.waitForEvent('download');await page.locator('#gx3-receipt').click();
  const downloaded=await receiptDownload;
  assert.match(downloaded.suggestedFilename(),/GOXION-recibo.*\.pdf$/);
  if(b2){
   const file=await readFile(await downloaded.path(),'ascii');
   for(const value of ['Conceptos pagados','$149.00 MXN','$99.00 MXN','$50.00 MXN']){
    assert.ok(file.includes(Buffer.from(value,'latin1').toString('hex')),value);
   }
  }
  assert.deepEqual(docs,['catalogo','emitir','emitir']);
 }
 assert.deepEqual(writes,[]);assert.deepEqual(errors,[]);console.log(mode+' PASS');await page.close();
}
async function runAdmin(){
 const page=await browser.newPage({viewport:{width:1100,height:780},serviceWorkers:'block'});
 const checks=[];
 await page.route('**/*',async route=>{
  const req=route.request(),url=new URL(req.url());if(url.origin===origin)return route.continue();
  if(!url.pathname.startsWith('/functions/v1/'))return route.abort();
  const path=url.pathname.split('/').at(-1);let body={};try{body=req.postDataJSON()||{}}catch{}
  const json=(value,status=200)=>route.fulfill({status,headers:{'access-control-allow-origin':'*','access-control-allow-headers':'*','access-control-allow-methods':'POST, OPTIONS'},contentType:'application/json',body:JSON.stringify(value)});
  if(req.method()==='OPTIONS')return json({},204);
  if(path==='login-admin')return json({ok:true,token:'control-admin-only-not-real'});
  if(path==='admin-datos')return json({ok:true,clientes:[],catalogo:[],notificaciones:[],pagos:[],estados_financieros:[]});
  if(path==='documentos-cuenta'){
   assert.equal(req.headers()['x-admin-token'],'control-admin-only-not-real');
   assert.equal(body.accion,'verificar');
   const bytes=Buffer.from(body.datos.pdf_base64,'base64');
   checks.push(bytes.length);
   return json({ok:true,valido:checks.length===1,id:uuid(98),tipo:'receipt',periodo,emitido_en:day+'T15:00:00Z',folio_cuenta:'CONTROL'});
  }
  return json({ok:true,reportes:[],periodos:[],solicitudes:[],clientes:[],bajas:[],resultado:{ok:true}});
 });
 await page.routeWebSocket('**/*',ws=>ws.close());
 await page.goto(origin+'/admin.html',{waitUntil:'domcontentloaded'});
 await page.getByLabel('Usuario',{exact:true}).fill('operador-local');
 await page.getByLabel('Contraseña',{exact:true}).fill('control');
 await page.getByRole('button',{name:'Entrar al Admin'}).click();
 await page.locator('#app-view:not([hidden])').waitFor();
 await page.evaluate(()=>location.hash='gestion/finanzas');
 await page.getByRole('button',{name:'Verificar documento',exact:true}).click();
 const file=page.locator('#gx-fin-dialog input[type=file]');
 const buffer=Buffer.from('%PDF-1.4\n'+'.'.repeat(150));
 await file.setInputFiles({name:'control.pdf',mimeType:'application/pdf',buffer});
 await page.getByRole('button',{name:'Verificar PDF',exact:true}).click();
 await page.getByText(/Documento auténtico/).waitFor();
 await file.setInputFiles({name:'modificado.pdf',mimeType:'application/pdf',buffer:Buffer.concat([buffer,Buffer.from('x')])});
 await page.getByRole('button',{name:'Verificar PDF',exact:true}).click();
 await page.getByText(/No se pudo autenticar este archivo/).waitFor();
 assert.equal(checks.length,2);
 console.log('admin documents UI PASS');await page.close();
}
try{for(const mode of ['global','b2','b2renew','b2bad','noauth','review','settled','demo','logos','b2logos','logoerror'])await run(mode);await runAdmin()}finally{await browser.close();server?.kill()}
