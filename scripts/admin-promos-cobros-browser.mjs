// Real Admin, synthetic accounts and campaigns, no requests reach production.
import assert from 'node:assert/strict';
import { financialDay as today, financialInstant } from './fixtures/reloj-financiero.mjs';
import {chromium,webkit} from 'playwright';
import {spawn} from 'node:child_process';
const bt=process.env.INDEX3_BROWSER==='webkit'?webkit:chromium;
const browser=await bt.launch({headless:true,args:bt===chromium?['--no-sandbox']:[]});
const origin='http://127.0.0.1:8893';
const server=spawn(process.execPath,['scripts/serve-preview.mjs'],{env:{...process.env,PORT:'8893'},stdio:'ignore'});
for(let i=0;i<90;i++){try{if((await fetch(origin+'/admin.html')).ok)break}catch{}await new Promise(r=>setTimeout(r,120))}
const uid=n=>'00000000-0000-4000-8000-'+String(n).padStart(12,'0');
const id=uid(1),regular=uid(2),contract=uid(3),vix=uid(4),prime=uid(5),promo=uid(6);
const day=n=>new Date(Date.parse(today+'T12:00:00Z')+n*86400000).toISOString().slice(0,10);
const period=today.slice(0,7)+'-01',prev=new Date(Date.parse(period+'T12:00:00Z')-86400000).toISOString().slice(0,7)+'-01';
const rows=[[-7,prev,2,6615,1715],[-1,period,1,5145,245],[20,period,2,4900,0]].map(([d,p,a,c,m],i)=>({cargo_id:uid(20+i),ciclo_id:p===prev?uid(30):uid(31),acceso_id:uid(40+a),cliente_servicio_id:contract,periodo:p,vence:day(d),base_centavos:4900,principal_centavos:4900,total_centavos:c,mora_centavos:m,descuento_centavos:0,descuento_total_centavos:0,pagado:false,ordinal:a,servicio:'Vix Premium (x2)'}));
const b2={ok:true,cliente_id:id,periodo:prev,estado:'vencido',codigo:'B2_VERIFICADO',fuente_saldo:'obligaciones_b2',fuente_financiera:'supabase:goxion_hibrido_contrato_unico_v1',contrato_financiero:{modo:'oficial',motor:'hibrido',version:'2.0',contabilidad:'obligaciones_b2'},modo_cobro:'b2',publicable:true,total_actual:166.6,total_pendiente_centavos:16660,total_exigible_centavos:11760,periodos_abiertos:2,subtotal:147,cargos:{mora:19.6},descuentos:{total:0},fecha_calculo:today,obligaciones:rows};
const monthly={ok:true,cliente_id:regular,periodo:period,estado:'pendiente',codigo:'GLOBAL_VERIFICADO',fuente_saldo:'global_legacy',fuente_financiera:'supabase:goxion_hibrido_contrato_unico_v1',contrato_financiero:{modo:'oficial',motor:'hibrido',version:'2.0',contabilidad:'global_legacy'},publicable:true,total_actual:45,total_pendiente_centavos:4500,subtotal:45,desglose:[]};
const offer={id:promo,nombre:'Prime video 3 meses',precio_promocional:99,duracion_periodos:3,duracion_tipo:'periodos',mecanica:'precio_fijo',activa:true,publicada:true,adquisicion_habilitada:true,inicio:new Date(financialInstant.getTime()-86400000).toISOString(),fin:new Date(financialInstant.getTime()+86400000).toISOString(),revision:1};
const futureOffer={...offer,id:uid(8),nombre:'Combo Estudio',mecanica:'combo',precio_promocional:247.85,duracion_periodos:5,revision:2};
const campaign={...offer,id:uid(9),nombre:'Tarifa por campaña',duracion_tipo:'hasta_fin_campana'};
try{
 for(const width of [320,390]){
  const page=await browser.newPage({viewport:{width,height:844},reducedMotion:'reduce',serviceWorkers:'block',timezoneId:'Asia/Tokyo'});
  await page.clock.setFixedTime(financialInstant);
  const writes=[],errors=[];let calls=0;let acquiredB2=false,compatible=false;const legacy=[];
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
   if(endpoint==='login-admin')return json({ok:true,token:'qa-local-only'});
   if(endpoint==='admin-datos')return json({ok:true,estado_financiero_fuente:'supabase:goxion_hibrido_contrato_unico_v1',estados_financieros:[acquiredB2?{...b2,prepagos:[{adquisicion_id:uid(102),nombre:offer.nombre,contratos:[uid(70)],precio_paquete_centavos:9900,meses_por_paquete:3,fecha_contratacion:day(-1),exigible_hoy_centavos:9900,cobertura_pagada_hasta:null,proximo_cobro:day(-1)}],total_prepago_pendiente_centavos:9900,total_con_prepagos_centavos:26560,total_ordinario_centavos:16660}:b2,monthly],clientes:[{id,nombre:'Perfil B2 Local',folio:'QA-B2',estado:'pendiente',dia_pago:6},{id:regular,nombre:'Perfil mensual Local',folio:'QA-REG',estado:'pendiente',dia_pago:15}],cliente_servicios:[{id:contract,cliente_id:id,servicio_id:vix,nombre:'Vix Premium (x2)',monto:98,activo:true},...(acquiredB2?[{id:uid(70),cliente_id:id,servicio_id:prime,nombre:'Prime Video',monto:45,activo:true}]:[])],catalogo:[{id:vix,nombre:'Vix Premium',precio:49},{id:prime,nombre:'Prime Video',precio:45}],promociones_activas:[offer,futureOffer,campaign,{...offer,id:uid(7),nombre:'Caducada',fin:new Date(financialInstant.getTime()-100).toISOString()}],notificaciones:[],pagos:[]});
   if(action==='b2_cotizar_ciclo')return json({ok:true,resultado:{ok:true,cargos:rows,comprobante_en_revision:false}});
   if(action==='simular_calendario_beta')return json({ok:true,calendario:{servicios:[]},persistencia:{configuracion:{},accesos:{}}});
   if(action==='promocion_adquirir'){legacy.push(data);return json({ok:true,resultado:{adquisicion:{adquisicion_id:uid(99)}}})}
   if(action==='admin_contratar_prepago'){if(!compatible)return json({ok:false,error:'Acción financiera no reconocida: '+action},400);writes.push(data);if(++calls===1)return route.abort();if(data.cliente_id===id)acquiredB2=true;return json({ok:true,resultado:{adquisicion:{adquisicion_id:uid(100+calls),repetida:calls===2,modelo_cobro:'prepago_v1',precio_paquete_centavos:data.promocion_id===futureOffer.id?24785:9900}}});}
   if(action==='agregar_servicio_cliente')throw Error('Unexpected ordinary acquisition');
   return json({ok:true,clientes:[],periodos:[],solicitudes:[],estados:[],tratos:[],reportes:[],notificaciones:[],comprobantes:[],revision:[],resultado:{ok:true}});
  });
  await page.goto(origin+'/admin.html',{waitUntil:'domcontentloaded'});
  await page.getByLabel('Usuario',{exact:true}).fill('operador-local');await page.getByLabel('Contraseña',{exact:true}).fill('sin-acceso-real');await page.getByRole('button',{name:'Entrar al Admin'}).click();
  await page.locator('a[href="#clientes"]:visible').first().click();
  await page.locator('[data-client="'+id+'"]').first().click();
  const dlg=page.locator('#detail');
  await dlg.getByText('Exigible hoy',{exact:true}).first().waitFor({timeout:10000});
  await dlg.getByText('Servicios activos: Vix Premium (x2)',{exact:true}).waitFor();
  await dlg.getByText('Perfil 2',{exact:true}).first().waitFor();
  assert.match(await dlg.locator('.client-heading-balance').innerText(),/117\.60/);
  assert.equal(await dlg.getByText('Perfil 3',{exact:true}).count(),0);
  const future=dlg.locator('summary').filter({hasText:'Próximos vencimientos'});await future.waitFor();assert.match(await future.innerText(),/49\.00|\$49/);
  assert.match(await dlg.locator('.account-statement').first().innerText(),/166\.60/);
  await page.locator('[data-feature="add-service"]:visible').first().click();
  const select=dlg.locator('select[name=service]');
  await select.selectOption('promo:'+promo);await dlg.getByText('Paquete independiente:',{exact:false}).waitFor();
  assert.match(await dlg.locator('[data-promo-info]').innerText(),/desde la fecha de activación/);
  assert.equal(await dlg.locator('[data-renewal]').isVisible(),false);
  await dlg.getByLabel('Fecha de activación del servicio',{exact:true}).fill(day(-1));
  await dlg.getByRole('button',{name:'Contratar paquete'}).click();
  await dlg.getByText('El prepago aún no está habilitado en este entorno.',{exact:false}).waitFor();
  assert.equal(writes.length,0);assert.equal(legacy.length,0);
  compatible=true;await dlg.getByRole('button',{name:'Contratar paquete'}).click();
  await dlg.getByRole('button',{name:'Completar promoción'}).waitFor({timeout:15000});
  await dlg.getByRole('button',{name:'Completar promoción'}).click();
  await dlg.getByText('Paquete contratado. Registra el pago real desde Marcar pagado.',{exact:true}).waitFor();
  assert.equal(writes.length,2);assert.deepEqual(writes[0],writes[1]);
  assert.equal(writes[0].origen,undefined);assert.equal(writes[0].cliente_id,id);
  assert.equal(writes[0].fecha_contratacion,day(-1));assert.equal(writes[0].periodo_inicio,undefined);
  await dlg.locator('#close-dialog').click();await dlg.waitFor({state:'hidden'});await page.locator('[data-client="'+id+'"]').first().click();
  const pack=dlg.locator('.account-statement').filter({hasText:'Paquetes prepagados'});await pack.waitFor();assert.match(await pack.innerText(),/\$99(?:\.00)? \/ 3 mes/);assert.doesNotMatch(await pack.innerText(),/\$33(?:\.00)?\b/);assert.match(await pack.innerText(),/265\.60/);
  await pack.getByText(/^Activación /).waitFor();
  assert.match(await dlg.locator('.client-heading-balance').innerText(),/Exigible hoy[\s\S]*216\.60/);
  const card=page.locator('article.client-card').filter({hasText:'Perfil B2 Local'});
  assert.match(await card.locator('.amount').innerText(),/216\.60/);
  await dlg.locator('#close-dialog').click();await dlg.waitFor({state:'hidden'});
  await page.locator('a[href="#gestion"]:visible').first().click();
  await page.getByRole('link',{name:'Ver mapa de funciones'}).click();
  await page.locator('[data-feature="promotion-state"]').click();
  await dlg.locator('.task-controls > *').first().waitFor();
  const frame=await (await page.locator('iframe.task-engine').elementHandle()).contentFrame();
  await frame.waitForFunction(()=>Object.keys(clientesDict).length===2);
  await frame.evaluate(({client,promoId})=>{
   const key=Object.keys(clientesDict).find(key=>clientesDict[key]._id===client);
   const menu=document.getElementById('add-srv-sel-'+key);
   menu.value='promo:'+promoId;
   if(!menu.value)throw Error('Falta la oferta en el selector de la ficha');
   setTimeout(()=>addClientService(key),0);
  },{client:regular,promoId:futureOffer.id});
  await select.waitFor();assert.equal(await select.inputValue(),'promo:'+futureOffer.id);
  assert.equal(await select.locator('optgroup[label="Promociones vigentes"] option').count(),3);
  assert.match(await select.locator('option[value="promo:'+promo+'"]').innerText(),/\$99 total \/ 3 meses/);
  assert.match(await dlg.locator('[data-promo-info]').innerText(),/\$247.85 total \/ 5 meses.*Se cobra el total al inicio/);
  assert.equal(writes.length,2);
  await select.selectOption('promo:'+campaign.id);
  await dlg.getByRole('button',{name:'Contratar promoción'}).waitFor();
  assert.equal(await dlg.locator('[data-prepago-date]').isVisible(),false);
  await select.selectOption('promo:'+futureOffer.id);
  await dlg.getByRole('button',{name:'Contratar paquete'}).click();
  await dlg.getByText('Paquete contratado. Registra el pago real desde Marcar pagado.',{exact:true}).waitFor();
  assert.equal(writes.length,3);assert.equal(writes[2].promocion_id,futureOffer.id);assert.equal(writes[2].cliente_id,regular);assert.equal(writes[2].periodo_inicio,undefined);assert.equal(writes[2].revision,2);assert.equal(writes[2].fecha_contratacion,today);assert.notEqual(writes[0].operation_id,writes[2].operation_id);assert.equal(legacy.length,0);assert.deepEqual(errors,[]);
  console.log('Admin promociones y deuda por periodo '+width+'px PASS');await page.close();
 }
}finally{await browser.close();server.kill()}
