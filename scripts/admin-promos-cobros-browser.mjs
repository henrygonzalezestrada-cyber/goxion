// Real Admin, synthetic accounts and campaigns, no requests reach production.
import assert from 'node:assert/strict';
import {chromium,webkit} from 'playwright';
import {spawn} from 'node:child_process';
const bt=process.env.INDEX3_BROWSER==='webkit'?webkit:chromium;
const browser=await bt.launch({headless:true,args:bt===chromium?['--no-sandbox']:[]});
const origin='http://127.0.0.1:8893';
const server=spawn(process.execPath,['scripts/serve-preview.mjs'],{env:{...process.env,PORT:'8893'},stdio:'ignore'});
for(let i=0;i<90;i++){try{if((await fetch(origin+'/admin.html')).ok)break}catch{}await new Promise(r=>setTimeout(r,120))}
const uid=n=>'00000000-0000-4000-8000-'+String(n).padStart(12,'0');
const id=uid(1),regular=uid(2),contract=uid(3),vix=uid(4),prime=uid(5),promo=uid(6);
const today=new Intl.DateTimeFormat('sv-SE',{timeZone:'America/Mexico_City',year:'numeric',month:'2-digit',day:'2-digit'}).format(new Date());
const day=n=>new Date(Date.parse(today+'T12:00:00Z')+n*86400000).toISOString().slice(0,10);
const endDate=date=>{const [y,m,d]=date.split('-').map(Number);const e=new Date(Date.UTC(y,m+2,1));return e.toISOString().slice(0,7)+'-'+String(Math.min(d,new Date(Date.UTC(e.getUTCFullYear(),e.getUTCMonth()+1,0)).getUTCDate())).padStart(2,'0')};
const period=today.slice(0,7)+'-01',prev=new Date(Date.parse(period+'T12:00:00Z')-86400000).toISOString().slice(0,7)+'-01';
const rows=[[-7,prev,2,6615,1715],[-1,period,1,5145,245],[20,period,2,4900,0]].map(([d,p,a,c,m],i)=>({cargo_id:uid(20+i),ciclo_id:p===prev?uid(30):uid(31),acceso_id:uid(40+a),cliente_servicio_id:contract,periodo:p,vence:day(d),base_centavos:4900,principal_centavos:4900,total_centavos:c,mora_centavos:m,descuento_centavos:0,descuento_total_centavos:0,pagado:false,ordinal:a,servicio:'Vix Premium (x2)'}));
const b2={ok:true,cliente_id:id,periodo:prev,estado:'vencido',codigo:'B2_VERIFICADO',fuente_saldo:'obligaciones_b2',fuente_financiera:'supabase:goxion_hibrido_contrato_unico_v1',contrato_financiero:{modo:'oficial',motor:'hibrido',version:'2.0',contabilidad:'obligaciones_b2'},modo_cobro:'b2',publicable:true,total_actual:166.6,total_pendiente_centavos:16660,total_exigible_centavos:11760,periodos_abiertos:2,subtotal:147,cargos:{mora:19.6},descuentos:{total:0},fecha_calculo:today,obligaciones:rows};
const monthly={ok:true,cliente_id:regular,periodo:period,estado:'pendiente',codigo:'GLOBAL_VERIFICADO',fuente_saldo:'global_legacy',fuente_financiera:'supabase:goxion_hibrido_contrato_unico_v1',contrato_financiero:{modo:'oficial',motor:'hibrido',version:'2.0',contabilidad:'global_legacy'},publicable:true,total_actual:45,total_pendiente_centavos:4500,subtotal:45,desglose:[]};
const offer={id:promo,nombre:'Prime video 3 meses',precio_promocional:99,duracion_periodos:3,duracion_tipo:'periodos',mecanica:'precio_fijo',activa:true,publicada:true,adquisicion_habilitada:true,inicio:new Date(Date.now()-864000000).toISOString(),fin:new Date(Date.now()+86400000).toISOString(),revision:1};
const periodOffer={...offer,id:uid(8),nombre:'Oferta por periodo',precio_promocional:33,mecanica:'porcentaje'};
try{
 for(const width of [320,390]){
  const page=await browser.newPage({viewport:{width,height:844},reducedMotion:'reduce',serviceWorkers:'block'});
  const writes=[],errors=[];let calls=0;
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
   if(endpoint==='admin-datos')return json({ok:true,estado_financiero_fuente:'supabase:goxion_hibrido_contrato_unico_v1',estados_financieros:[b2,monthly],clientes:[{id,nombre:'Perfil B2 Local',folio:'QA-B2',estado:'pendiente',dia_pago:6},{id:regular,nombre:'Perfil mensual Local',folio:'QA-REG',estado:'pendiente',dia_pago:15}],cliente_servicios:[{id:contract,cliente_id:id,servicio_id:vix,nombre:'Vix Premium (x2)',monto:98,activo:true}],catalogo:[{id:vix,nombre:'Vix Premium',precio:49},{id:prime,nombre:'Prime Video',precio:45}],promociones_activas:[offer,periodOffer,{...offer,id:uid(7),nombre:'Caducada',fin:new Date(Date.now()-100).toISOString()}],notificaciones:[],pagos:[]});
   if(action==='b2_cotizar_ciclo')return json({ok:true,resultado:{ok:true,cargos:rows,comprobante_en_revision:false}});
   if(action==='simular_calendario_beta')return json({ok:true,calendario:{servicios:[]},persistencia:{configuracion:{},accesos:{}}});
   if(action==='promocion_adquirir'){writes.push(data);if(++calls===1)return route.abort();return json({ok:true,resultado:{adquisicion:{adquisicion_id:uid(100+calls),reutilizada:calls===2,fecha_contratacion:data.fecha_contratacion,fecha_fin_cobertura:endDate(data.fecha_contratacion)}}});}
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
  await select.selectOption('promo:'+periodOffer.id);await dlg.getByText('Oferta disponible en catálogo.',{exact:false}).waitFor();
  await dlg.getByRole('button',{name:'Contratar promoción'}).click();assert.equal(writes.length,0);
  // Reopen ordinary monthly customer; no B2 write and no ordinary service write.
  await dlg.getByText('Este cliente tiene calendario multifecha.',{exact:false}).waitFor();
  await dlg.locator('#close-dialog').click();await dlg.waitFor({state:'hidden'});await page.locator('[data-client="'+regular+'"]').first().click();
  await page.locator('[data-feature="add-service"]:visible').first().click();
  await select.waitFor();assert.equal(await select.locator('optgroup[label="Promociones vigentes"] option').count(),2);
  assert.match(await select.locator('option[value="promo:'+promo+'"]').innerText(),/\$99 total \/ 3 meses/);
  await select.selectOption('promo:'+promo);assert.equal(await dlg.locator('[data-renewal]').isVisible(),false);
  await dlg.locator('[name=promo_date]').fill(day(-1));await dlg.getByText('Pago inicial y renovación: $99 cada 3 meses.',{exact:false}).waitFor();
  await dlg.getByRole('button',{name:'Contratar promoción'}).click();await dlg.getByText('El paquete prepagado requiere confirmar el pago completo.',{exact:false}).waitFor();assert.equal(writes.length,0);
  await select.selectOption('promo:'+periodOffer.id);await dlg.getByText('Finaliza el',{exact:false}).waitFor();
  await dlg.getByRole('button',{name:'Contratar promoción'}).click();
  await dlg.getByRole('button',{name:'Completar promoción'}).waitFor({timeout:15000});
  await dlg.getByRole('button',{name:'Completar promoción'}).click();await dlg.getByText('Promoción contratada.',{exact:false}).waitFor();
  assert.equal(writes.length,2);assert.deepEqual(writes[0],writes[1]);assert.equal(writes[0].promocion_id,periodOffer.id);assert.equal(writes[0].cliente_id,regular);assert.equal(writes[0].fecha_contratacion,day(-1));assert.equal(writes[0].origen,'admin-servicios-fecha-v3');assert.equal(writes[0].revision,1);
  for(const date of [today,day(-1)]){
   await dlg.locator('#close-dialog').click();await dlg.waitFor({state:'hidden'});await page.locator('[data-client="'+regular+'"]').first().click();
   await page.locator('[data-feature="add-service"]:visible').first().click();await select.selectOption('promo:'+periodOffer.id);await dlg.locator('[name=promo_date]').fill(date);
   await dlg.getByRole('button',{name:'Contratar promoción'}).click();await dlg.getByText('Promoción contratada.',{exact:false}).waitFor();
  }
  assert.equal(writes.length,4);assert.equal(writes[2].fecha_contratacion,today);assert.equal(writes[3].fecha_contratacion,day(-1));assert.equal(new Set([writes[0].operation_id,writes[2].operation_id,writes[3].operation_id]).size,3);assert.deepEqual(errors,[]);
  console.log('Admin promociones y deuda por periodo '+width+'px PASS');await page.close();
 }
}finally{await browser.close();server.kill()}
