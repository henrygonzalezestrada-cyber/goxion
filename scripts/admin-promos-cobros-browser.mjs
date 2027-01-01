// Real Admin, synthetic accounts and campaigns, no requests reach production.
import assert from 'node:assert/strict';
import {chromium,webkit} from 'playwright';
import {spawn} from 'node:child_process';
import {mkdirSync} from 'node:fs';
import './admin-feed-siete-dias.test.mjs';
import './admin-recordatorio-copiar.test.mjs';
import './admin-account-cancellation-preflight.test.mjs';
const bt=process.env.INDEX3_BROWSER==='webkit'?webkit:chromium;
const browser=await bt.launch({headless:true,args:bt===chromium?['--no-sandbox']:[]});
const origin='http://127.0.0.1:8893';
const server=spawn(process.execPath,['scripts/serve-preview.mjs'],{env:{...process.env,PORT:'8893'},stdio:'ignore'});
for(let i=0;i<90;i++){try{if((await fetch(origin+'/admin.html')).ok)break}catch{}await new Promise(r=>setTimeout(r,120))}
const uid=n=>'00000000-0000-4000-8000-'+String(n).padStart(12,'0');
const id=uid(1),regular=uid(2),contract=uid(3),vix=uid(4),prime=uid(5),promo=uid(6),reminderPhone=uid(9),reminderNoPhone=uid(10);
const today=new Intl.DateTimeFormat('sv-SE',{timeZone:'America/Mexico_City',year:'numeric',month:'2-digit',day:'2-digit'}).format(new Date());
const day=n=>new Date(Date.parse(today+'T12:00:00Z')+n*86400000).toISOString().slice(0,10);
const period=today.slice(0,7)+'-01',prev=new Date(Date.parse(period+'T12:00:00Z')-86400000).toISOString().slice(0,7)+'-01';
const rows=[[-7,prev,2,6615,1715],[-1,period,1,5145,245],[20,period,2,4900,0]].map(([d,p,a,c,m],i)=>({cargo_id:uid(20+i),ciclo_id:p===prev?uid(30):uid(31),acceso_id:uid(40+a),cliente_servicio_id:contract,periodo:p,vence:day(d),base_centavos:4900,principal_centavos:4900,total_centavos:c,mora_centavos:m,descuento_centavos:0,descuento_total_centavos:0,pagado:false,ordinal:a,servicio:'Vix Premium (x2)'}));
const b2={ok:true,cliente_id:id,periodo:prev,estado:'vencido',codigo:'B2_VERIFICADO',fuente_saldo:'obligaciones_b2',fuente_financiera:'supabase:goxion_hibrido_contrato_unico_v1',contrato_financiero:{modo:'oficial',motor:'hibrido',version:'2.0',contabilidad:'obligaciones_b2'},modo_cobro:'b2',publicable:true,total_actual:166.6,total_pendiente_centavos:16660,total_exigible_centavos:11760,periodos_abiertos:2,subtotal:147,cargos:{mora:19.6},descuentos:{total:0},fecha_calculo:today,obligaciones:rows};
const monthly={ok:true,cliente_id:regular,periodo:period,estado:'pendiente',codigo:'GLOBAL_VERIFICADO',fuente_saldo:'global_legacy',fuente_financiera:'supabase:goxion_hibrido_contrato_unico_v1',contrato_financiero:{modo:'oficial',motor:'hibrido',version:'2.0',contabilidad:'global_legacy'},publicable:true,total_actual:45,total_pendiente_centavos:4500,subtotal:45,desglose:[]};
let reminderAmount=45;
const reminderStatement=client=>({...monthly,...(client===reminderNoPhone?{total_actual:reminderAmount,subtotal:reminderAmount,total_pendiente_centavos:reminderAmount*100}:{}),cliente_id:client,estado:'vencido',dias_atraso:1,fecha_vencimiento:day(-1)});
const reminderClient=(id,nombre,telefono_normalizado)=>({id,nombre,folio:'QA-'+id.slice(-2),estado:'pendiente',dia_pago:Number(day(-1).slice(-2)),periodo_pendiente:period,telefono_normalizado});
const offer={id:promo,nombre:'Prime video 3 meses',precio_promocional:99,duracion_periodos:3,duracion_tipo:'periodos',mecanica:'precio_fijo',activa:true,publicada:true,adquisicion_habilitada:true,inicio:new Date(Date.now()-86400000).toISOString(),fin:new Date(Date.now()+86400000).toISOString(),revision:1};
// Add-ons still use the monthly acquisition flow, unlike prepaid fixed-price packages.
const addon={...offer,id:uid(8),nombre:'Complemento mensual',mecanica:'addon',duracion_periodos:1,precio_promocional:15,revision:2};
try{
 for(const width of [320,390]){
  const page=await browser.newPage({viewport:{width,height:844},reducedMotion:'reduce',serviceWorkers:'block'});
  const feed=[1,2].map(i=>({id:uid(60+i),titulo:"\u{1f514} Pedido de prueba "+i,mensaje:"**Un título largo** ".repeat(9),tipo:"pedidos",cliente_id:id,referencia:"pedido-"+i,created_at:new Date().toISOString(),leida:false,prioridad:i}));
  const orders=feed.map(n=>({aviso_id:n.id,referencia:n.referencia,cliente_id:id,creado_en:n.created_at}));
  const writes=[],cancellations=[],errors=[],unexpected=[],operations=new Set();
  const altas=[],calendarios=[],created=new Map(),confirmed=new Map();
  let agreementUpdated=false,reminderReads=0,whatsAppAttempts=0;
  page.on('pageerror',e=>errors.push(e.message));
  await page.addInitScript(()=>{window.supabase={};window.GOXION_REALTIME={connect(){},disconnect(){},getStatus(){return 'SUBSCRIBED';}};});
  await page.routeWebSocket('**/*',s=>s.close());
  await page.route('**/*',async route=>{
   const req=route.request(),url=new URL(req.url());if(url.origin===origin)return route.continue();
   if(url.hostname==='wa.me'){whatsAppAttempts++;return route.abort();}
   if(!url.pathname.startsWith('/functions/v1/'))return route.abort();
   const headers={'access-control-allow-origin':'*','access-control-allow-headers':'*','access-control-allow-methods':'POST, OPTIONS'};
   if(req.method()==='OPTIONS')return route.fulfill({status:204,headers});
   const endpoint=url.pathname.split('/').at(-1),body=req.postDataJSON()||{},action=body.accion,data=body.datos||{};
   const json=(v,status=200)=>route.fulfill({status,headers,contentType:'application/json',body:JSON.stringify(v)});
   if(action==='avisos_listar')return json({ok:true,avisos:feed,pedidos:orders,corte:new Date().toISOString(),leidos:feed.filter(n=>n.leida&&!n.eliminado).length,sin_leer:feed.filter(n=>!n.leida&&!n.eliminado).length});
   if(action==='avisos_entrada'){
    const batch=new Date().toISOString();let afectados=0;
    for(const n of feed){
     if(data.op==='leer'&&!n.eliminado&&!n.leida){n.leida=true;afectados++}
     if(data.op==='limpiar'&&!n.eliminado&&n.leida){n.eliminado=batch;afectados++}
     if(data.op==='deshacer'&&n.eliminado===data.corte){n.eliminado=null;afectados++}
    }
    return json({ok:true,afectados,deshacer:data.op==='limpiar'?batch:null});
   }
   if(action==='avisos_editar'){
    for(const n of feed.filter(n=>data.ids.includes(n.id))){
     if(data.op==='eliminar')n.eliminado=new Date().toISOString();
     if(data.op==='restaurar')n.eliminado=null;
     if(data.op==='leer')n.leida=true;
    }
    return json({ok:true,afectados:data.ids.length});
   }
   if(endpoint==='cancelaciones-admin'){
    if(action==='listar')return json({ok:true,solicitudes:[],legacy:[]});
    if(action==='ejecutar_baja_cuenta'&&data.cliente_id===regular&&data.vista?.cliente_id===regular
      &&data.confirmacion==='CANCELAR_CUENTA'&&/^[0-9a-f-]{36}$/.test(data.operacion_id)){
     cancellations.push(data);return json({ok:true,resultado:{ok:true,cliente_id:regular,operacion_id:data.operacion_id,
       renovaciones_tras_baja_centavos:0,retiro_externo:'pendiente_manual'}});
    }
    if(action==='prever_baja_cuenta'&&data.cliente_id===regular)
     return json({ok:true,resultado:{ok:true,solo_lectura:true,cliente_id:regular,fecha_efectiva_simulada:today,
       servicios:[{id:uid(700),nombre:'Prime Video',precio_registrado_centavos:4500}],accesos_activos:1,
       saldo_ordinario_actual_centavos:14900,saldo_exigible_b2_centavos:null,renovaciones_tras_baja_centavos:0,bloqueos:[],advertencias:['SALDO_MENSUAL_A_REVISAR']}});
    if(action!=='prever_baja_cuenta'||data.cliente_id!==id||Object.hasOwn(data,'origen')){
     unexpected.push({endpoint,action});return json({ok:false,error:'Unexpected cancellation write'},400);
    }
    return json({ok:true,resultado:{ok:true,solo_lectura:true,cliente_id:id,
     fecha_efectiva_simulada:today,servicios:[{id:contract,nombre:'Vix Premium',precio_registrado_centavos:4900}],accesos_activos:2,
     saldo_ordinario_actual_centavos:16660,saldo_exigible_b2_centavos:11760,renovaciones_tras_baja_centavos:0,
     bloqueos:['ADEUDO_A_REVISAR','COMPROBANTE_EN_REVISION']}});
   }
   if(endpoint==='login-admin')return json({ok:true,token:'qa-local-only'});
   if(endpoint==='admin-datos')return json({ok:true,estado_financiero_fuente:'supabase:goxion_hibrido_contrato_unico_v1',estados_financieros:[b2,monthly,reminderStatement(reminderPhone),reminderStatement(reminderNoPhone)],clientes:[{id,nombre:'Perfil B2 Local',folio:'QA-B2',estado:'pendiente',dia_pago:6},{id:regular,nombre:'Perfil mensual Local',folio:'QA-REG',estado:'pendiente',dia_pago:15},reminderClient(reminderPhone,'Frida Prueba','0000000000'),reminderClient(reminderNoPhone,'Nora Prueba','')],cliente_servicios:[{id:contract,cliente_id:id,servicio_id:vix,nombre:'Vix Premium (x2)',monto:98,activo:true}],catalogo:[{id:vix,nombre:'Vix Premium',precio:49},{id:prime,nombre:'Prime Video',precio:45}],promociones_activas:[offer,addon,{...offer,id:uid(7),nombre:'Caducada',fin:new Date(Date.now()-100).toISOString()}],notificaciones:[],pagos:[]});
   if(data.cliente_id===reminderPhone||data.cliente_id===reminderNoPhone){
    if(action==='b2_listar_prorrogas'){reminderReads++;return json({ok:true,solicitudes:[]});}
    if(action==='b2_listar_comprobantes')return json({ok:true,modo:'global',comprobantes:[]});
   }
   if(action==='b2_cotizar_ciclo'){
    const cargos=agreementUpdated?rows.map((r,i)=>i===1?{...r,prorroga_estado:'aprobada',fecha_pactada:day(2),mora_centavos:0,total_centavos:4900}:r):rows;
    return json({ok:true,resultado:{ok:true,cargos,comprobante_en_revision:false}});
   }
   if(action==='simular_calendario_beta'){
    const items=[...created.values()].filter(x=>x.cliente_id===data.cliente_id);
    return json({ok:true,calendario:{servicios:items.map(x=>({id:x.alta_id,cliente_servicio_id:x.alta_id,nombre:x.nombre,fecha_vencimiento:confirmed.get(x.alta_id)?.cobertura_hasta||null,cobertura_confirmada:confirmed.has(x.alta_id),monto_base_centavos:x.monto*100,unidad:1}))},persistencia:{configuracion:Object.fromEntries(items.filter(x=>confirmed.has(x.alta_id)).map(x=>[x.alta_id,{...confirmed.get(x.alta_id),dia_original:confirmed.get(x.alta_id).dia_corte,cobertura_confirmada:true}])),accesos:Object.fromEntries(items.map(x=>[x.alta_id,x.alta_id]))}});
   }
   if(endpoint==='admin-acciones'&&action==='agregar_servicio_cliente'){
    altas.push(data);const retry=created.has(data.alta_id);created.set(data.alta_id,data);
    if(data.cliente_id===id&&!retry&&altas.length===1)return route.abort();
    return json({ok:true,servicio:{id:data.alta_id},fecha_confirmada:data.cliente_id===id});
   }
   if(action==='guardar_calendario_beta'){
    calendarios.push(data);for(const u of data.unidades)confirmed.set(u.acceso_id,u);
    return json({ok:true});
   }
   if(action==='promocion_adquirir'||action==='admin_contratar_prepago'){
    const retry=writes.some(w=>w.data.cliente_id===data.cliente_id&&w.data.promocion_id===data.promocion_id);
    writes.push({endpoint,action,data});
    const prepaid=action==='admin_contratar_prepago';
    // Lose the first response. For the monthly client's package, return an incorrect price instead.
    if(!retry&&(!prepaid||data.cliente_id===id))return route.abort();
    const acquisition={adquisicion_id:uid(prepaid?data.cliente_id===id?101:102:100),reutilizada:retry};
    if(prepaid)Object.assign(acquisition,{modelo_cobro:'prepago_v1',precio_paquete_centavos:retry?9900:3300});
    return json({ok:true,resultado:{adquisicion:acquisition}});
   }
   // Normal Admin startup refreshes rates and loads the dashboard on the same endpoint.
   if(endpoint==='acciones-financieras'&&['finanzas_resumen','finanzas_actualizar_divisas'].includes(action))
    return json({ok:true,resultado:{ok:true}});
   if(action==='agregar_servicio_cliente'||endpoint==='acciones-financieras'||/^(registrar_|marcar_|b2_aprobar_|acreditar_)/.test(action||'')){
    unexpected.push({endpoint,action});return json({ok:false,error:'Unexpected write'},400);
   }
   return json({ok:true,clientes:[],periodos:[],solicitudes:[],estados:[],tratos:[],reportes:[],notificaciones:[],comprobantes:[],revision:[],resultado:{ok:true}});
  });
  await page.goto(origin+'/admin.html',{waitUntil:'domcontentloaded'});
  await page.getByLabel('Usuario',{exact:true}).fill('operador-local');await page.getByLabel('Contraseña',{exact:true}).fill('sin-acceso-real');await page.getByRole('button',{name:'Entrar al Admin'}).click();
  await page.locator('#gx-daily [data-bucket="1"] b').filter({hasText:'2'}).first().waitFor({timeout:10000});
  const checkLayout=async selector=>{
   const bad=await page.locator(selector).evaluateAll(items=>items.filter(n=>n.offsetWidth&&(n.getBoundingClientRect().left< -1||n.getBoundingClientRect().right>innerWidth+1||n.scrollWidth>n.clientWidth+2)).map(n=>n.className));
   assert.deepEqual(bad,[],selector+' en '+width+'px');
  };
  const home='.gx-buckets button,.gx-spot,.gx-tasks,.gx-tasks button';
  await checkLayout(home);
  if(width===390){await page.setViewportSize({width:430,height:910});await checkLayout(home);await page.setViewportSize({width,height:844})}
  await page.locator('#notifications').click();
  const inbox=page.locator('.gx-inbox');
  await inbox.locator('.gx-entry').nth(1).waitFor();
  await checkLayout('.gx-inbox,.gx-entry,.gx-inbox .notice-item,.gx-inbox .gx-bar');
  assert.equal(await inbox.locator('.gx-entry input,.gx-entry .item-icon').count(),0);
  assert.equal(await inbox.locator('.gx-entry strong').first().innerText(),'Pedido de prueba 1');
  assert.ok(!(await inbox.locator('.gx-entry .gx-sub').first().textContent()).includes('**'));
  await inbox.locator('.gx-settings,[data-device]').evaluateAll(nodes=>nodes.forEach(n=>n.open=true));
  await inbox.locator('.gx-hours input').first().waitFor();
  assert.equal(await inbox.locator('.gx-hours input').count(),2);
  assert.ok(await inbox.locator('.gx-hours input').evaluateAll(nodes=>nodes.every(n=>{
    const r=n.getBoundingClientRect(),p=n.closest('[data-device]').getBoundingClientRect();
    return r.width>90&&r.left>=p.left-1&&r.right<=p.right+1;
  })));
  await inbox.locator('.gx-settings,[data-device]').evaluateAll(nodes=>nodes.forEach(n=>n.open=false));
  await checkLayout('.gx-tools,.gx-quick,.gx-quick button');
  const box=await inbox.locator('.notice-item').first().boundingBox();
  await page.mouse.move(box.x+box.width-14,box.y+25);await page.mouse.down();
  await page.mouse.move(box.x+12,box.y+25,{steps:12});await page.mouse.up();
  await inbox.locator('[data-undo]').waitFor({timeout:5500});
  assert.equal(await inbox.locator('.gx-entry').count(),1);
  await inbox.locator('[data-undo]').click();await inbox.locator('.gx-entry').nth(1).waitFor();
  await inbox.locator('[data-mode]').click();
  await inbox.locator('[data-select]').click();
  await inbox.locator('.gx-batch select').selectOption('eliminar');
  await inbox.locator('[data-apply]').click();
  await inbox.locator('[data-undo]').waitFor();
  assert.equal(await inbox.locator('.gx-entry').count(),0);
  assert.equal(await page.locator('[data-bucket="1"] b').innerText(),'2');
  await inbox.locator('[data-undo]').click();
  await inbox.locator('.gx-entry').nth(1).waitFor();
  await inbox.locator('[data-read]').click();
  await page.locator('#notice-dot').waitFor({state:'hidden'});
  page.once('dialog',d=>d.accept());
  await inbox.locator('[data-clean]').click();
  await inbox.locator('[data-undo]').waitFor();
  assert.equal(await inbox.locator('.gx-entry').count(),0);
  await inbox.locator('[data-undo]').click();await inbox.locator('.gx-entry').nth(1).waitFor();
  assert.equal(await inbox.locator('.gx-entry[data-unread=true]').count(),0);
  console.log('Deslizar, seleccionar, limpiar leídas y deshacer OK');
  await page.locator('#close-dialog').click();
  console.log(bt.name(),width,'Inicio + dos pedidos distintos + papelera, restaurar, leer OK');
  await page.locator('a[href="#clientes"]:visible').first().click();
  const b2Card=page.locator('[data-key="client-'+id+'"]');
  await b2Card.getByText('Vencido y próximos 7 días',{exact:true}).waitFor();
  assert.match(await b2Card.locator('.money-value').innerText(),/117\.60/);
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
  const info=dlg.locator('[data-promo-info]'),activation=dlg.locator('input[name=prepago-date]');
  const button=name=>dlg.getByRole('button',{name,exact:true});
  async function reopen(client,feature='add-service'){
   await dlg.locator('#close-dialog').click();await dlg.waitFor({state:'hidden'});
   await page.locator('[data-client="'+client+'"]').first().click();
   if(!await dlg.locator('[data-feature="'+feature+'"]:visible').count()&&await dlg.locator('.gx-actions [data-feature="'+feature+'"]').count())await dlg.locator('.gx-actions summary').click();
   await page.locator('[data-feature="'+feature+'"]:visible').first().click();
   if(feature==='add-service')await select.waitFor();
  }
  async function acquire(client,offerToBuy,action,fields,success){
   const start=writes.length;
   await button(action).click();
   await button('Completar promoción').waitFor({timeout:15000});
   if(client===regular&&offerToBuy===offer)
    await dlg.getByText('No se confirmó la adquisición. Reintenta la misma operación.',{exact:true}).waitFor();
   assert.equal(writes.length,start+1);
   const first=writes[start],operation=first.data.operation_id;
   assert.match(operation,/^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i);
   assert.ok(!operations.has(operation));operations.add(operation);
   assert.deepEqual(first,{
    endpoint:'acciones-financieras',action:offerToBuy===offer?'admin_contratar_prepago':'promocion_adquirir',
    data:{cliente_id:client,promocion_id:offerToBuy.id,revision:offerToBuy.revision,operation_id:operation,...fields}
   });
   await button('Completar promoción').click();
   await dlg.getByText(success,{exact:true}).waitFor();
   assert.deepEqual(writes.slice(start),[first,first]);
   assert.deepEqual(unexpected,[]);
  }
  async function checkPackage(client,date){
   await select.selectOption('promo:'+promo);
   assert.match(await info.innerText(),/\$99 total \/ 3 meses\. Se cobra el total al inicio/);
   assert.equal(await dlg.locator('[data-renewal]').isVisible(),false);
   await activation.waitFor();
   assert.equal(await activation.getAttribute('max'),today);
   const start=writes.length;
   await activation.fill(day(1));await button('Contratar paquete').click();
   await dlg.getByText('Confirma la fecha de activación del servicio.',{exact:true}).waitFor();
   assert.equal(writes.length,start);
   await activation.fill(date);
   await acquire(client,offer,'Contratar paquete',{fecha_contratacion:date},
    'Paquete contratado. Registra el pago real desde Marcar pagado.');
  }

  // B2 blocks a monthly promotion but accepts an independent package with its own activation date.
  await select.selectOption('promo:'+addon.id);
  assert.match(await info.innerText(),/Oferta disponible en catálogo.*multifecha/);
  assert.equal(await activation.isVisible(),false);
  await button('Contratar promoción').click();
  await dlg.getByText('Este cliente tiene calendario multifecha.',{exact:false}).waitFor();
  assert.equal(writes.length,0);assert.deepEqual(unexpected,[]);
  await checkPackage(id,day(-1));

  await reopen(regular);
  const options=select.locator('optgroup[label="Promociones vigentes"] option');
  assert.equal(await options.count(),2);
  assert.equal(await select.locator('option[value="promo:'+uid(7)+'"]').count(),0);
  assert.match(await select.locator('option[value="promo:'+promo+'"]').innerText(),/\$99 total \/ 3 meses/);
  await select.selectOption('promo:'+addon.id);
  assert.equal(await dlg.locator('[data-renewal]').isVisible(),false);
  assert.equal(await activation.isVisible(),false);
  await acquire(regular,addon,'Contratar promoción',{periodo_inicio:period,origen:'admin-servicios-v2'},'Promoción contratada.');

  await reopen(regular);
  await checkPackage(regular,today);
  // Same component: use activation day by default; a different payment date is explicit.
  await reopen(id);
  const mode=value=>dlg.locator('input[name=mode][value='+value+']');
  const other=dlg.locator('input[name=date]');
  assert.equal(await mode('today').isChecked(),true);
  assert.equal(await other.isVisible(),false);
  await select.selectOption(vix);
  assert.equal(await select.locator('option:checked').innerText(),'Vix Premium · $49');
  assert.match(await info.innerText(),/1 contratación activa/);
  mkdirSync('artifacts/admin-alta',{recursive:true});
  await page.screenshot({path:'artifacts/admin-alta/'+bt.name()+'-'+width+'.png'});
  await button('Agregar con esta fecha').click();
  await button('Completar alta').waitFor({timeout:15000});
  assert.equal(altas.length,1);
  assert.equal(altas[0].fecha,today);
  assert.equal(altas[0].dia_corte,Number(today.slice(-2)));
  await button('Completar alta').click();
  await dlg.getByText('Servicio y fecha confirmados.',{exact:true}).waitFor();
  assert.deepEqual(altas[1],altas[0]);assert.equal(created.size,1);assert.equal(calendarios.length,0);
  await reopen(regular);
  assert.equal(await mode('today').isChecked(),true);
  await select.selectOption(prime);await mode('other').check();
  await other.waitFor();await button('Agregar con esta fecha').click();
  await dlg.getByText('Elige una fecha de pago válida.',{exact:true}).waitFor();
  assert.equal(altas.length,2);
  await other.fill(day(3));
  await button('Agregar con esta fecha').click();
  await dlg.getByText('Servicio y fecha confirmados.',{exact:true}).waitFor();
  assert.equal(altas.length,3);assert.equal(altas[2].fecha,day(3));assert.equal(altas[2].dia_corte,Number(day(3).slice(-2)));
  assert.equal(calendarios.length,1);assert.equal(calendarios[0].contrato_id,altas[2].alta_id);
  assert.equal(calendarios[0].unidades[0].cobertura_hasta,day(3));
  assert.equal(calendarios[0].unidades[0].dia_corte,Number(day(3).slice(-2)));
  assert.equal(created.size,2);
  await reopen(regular);
  await select.selectOption(prime);
  const habitual=mode('same');
  if(await habitual.count()){
   const expected=await habitual.getAttribute('data-date');
   await habitual.check();assert.equal(await other.isVisible(),false);
   await button('Agregar con esta fecha').click();
   await dlg.getByText('Servicio y fecha confirmados.',{exact:true}).waitFor();
   assert.equal(altas[3].fecha,expected);assert.equal(altas[3].dia_corte,15);
   assert.equal(created.size,3);assert.equal(calendarios.length,2);
  }
  await reopen(id);
  await select.selectOption(prime);await mode('other').check();await other.fill(day(4));
  const b2Before=altas.length,calBefore=calendarios.length;
  await button('Agregar con esta fecha').click();
  await dlg.getByText('Servicio y fecha confirmados.',{exact:true}).waitFor();
  assert.equal(altas.length,b2Before+1);assert.equal(altas.at(-1).fecha,day(4));
  assert.equal(altas.at(-1).dia_corte,Number(day(4).slice(-2)));assert.equal(calendarios.length,calBefore);
  await reopen(regular);
  const monthlyBefore=altas.length;
  await select.selectOption(prime);assert.equal(await mode('today').isChecked(),true);
  await button('Agregar con esta fecha').click();
  await dlg.getByText('Servicio y fecha confirmados.',{exact:true}).waitFor();
  assert.equal(altas.length,monthlyBefore+1);assert.equal(altas.at(-1).fecha,today);
  assert.equal(altas.at(-1).dia_corte,Number(today.slice(-2)));assert.equal(calendarios.length,calBefore+1);
  // A background refresh invalidates access dates. Keep the active B2 agreement usable.
  await reopen(id,'agreement');
  const dates=dlg.locator('#agreement-dates');
  await dates.locator('.access-date').first().waitFor();
  assert.equal(await dates.getByText('Fecha pactada',{exact:true}).count(),0);
  agreementUpdated=true;
  await Promise.all([
   page.waitForResponse('**/functions/v1/admin-datos'),
   page.evaluate(()=>window.dispatchEvent(new CustomEvent('goxion:realtime',{detail:{scope:'resync'}})))
  ]);
  await dates.getByText('Fecha pactada',{exact:true}).waitFor({timeout:10000});
  assert.equal(await dates.locator('.access-date').count(),rows.length);
  // The actual embedded Admin reads synthetic clients and prepares the draft.
  // Stub only the OS clipboard so both success and denial are deterministic.
  await page.evaluate(()=>{
   const state=window.qaReminderClipboard={drafts:[],deny:false};
   Object.defineProperty(navigator,'clipboard',{configurable:true,value:{async writeText(value){
    if(state.deny)throw new DOMException('Clipboard denied','NotAllowedError');
    state.drafts.push(value);
   }}});
  });
  await reopen(reminderNoPhone,'reminder');
  const copy=button('Copiar mensaje'),wa=dlg.getByRole('link',{name:'Abrir WhatsApp',exact:true});
  await copy.waitFor({timeout:20000});
  await dlg.getByText('Sin número registrado. Puedes copiar el mensaje.',{exact:true}).waitFor();
  const draft=copy.locator('xpath=preceding-sibling::p[1]');
  const noPhoneText=await draft.textContent();
  assert.match(noPhoneText,/Nora.*\$45/s);
  assert.equal(await wa.count(),0);
  // Una actualización de fondo no debe invalidar el recordatorio de esta cuenta.
  const syncReminder=()=>Promise.all([
   page.waitForResponse(r=>r.url().endsWith('/admin-operaciones')&&r.request().method()==='POST'&&r.request().postDataJSON()?.accion==='avisos_listar',{timeout:12000}),
   page.evaluate(()=>window.dispatchEvent(new CustomEvent('goxion:realtime',{detail:{scope:'resync'}})))
  ]);
  const beforeCopy=await draft.elementHandle();
  await syncReminder();
  await copy.click();
  assert.equal(await beforeCopy.evaluate(n=>n.isConnected),true);
  await dlg.getByText('Mensaje copiado.',{exact:true}).waitFor();
  assert.deepEqual(await page.evaluate(()=>window.qaReminderClipboard.drafts),[noPhoneText]);
  await page.evaluate(()=>window.qaReminderClipboard.deny=true);
  await copy.click();
  await dlg.getByText('No se pudo copiar automáticamente. Mantén presionado el mensaje y elige Copiar.',{exact:true}).waitFor();
  assert.equal(await page.evaluate(()=>getSelection().getRangeAt(0).cloneContents().textContent),noPhoneText);
  // Un importe distinto sí requiere preparar el texto de nuevo, sin enviarlo.
  reminderAmount=55;
  await syncReminder();
  await dlg.getByText('El recordatorio cambió. Revisa el mensaje actualizado.',{exact:true}).waitFor({timeout:15000});
  assert.match(await draft.textContent(),/Nora.*\$55/s);
  assert.deepEqual(await page.evaluate(()=>window.qaReminderClipboard.drafts),[noPhoneText]);
  reminderAmount=45;
  console.log('Recordatorio estable tras resincronizar y saldo actualizado antes de copiar OK');
  await reopen(reminderPhone,'reminder');
  await copy.waitFor({timeout:20000});
  const phoneText=await draft.textContent();
  assert.match(phoneText,/Frida.*\$45/s);
  assert.equal(await wa.getAttribute('href'),'https://wa.me/520000000000?text='+encodeURIComponent(phoneText));
  assert.ok(reminderReads>=2);
  assert.equal(whatsAppAttempts,0);
  await dlg.locator('#close-dialog').click();await dlg.waitFor({state:'hidden'});
  await page.locator('[data-client="'+id+'"]').first().click();
  await dlg.getByRole('heading',{name:'Perfil B2 Local',exact:true}).waitFor();
  await dlg.locator('summary[aria-label="Más acciones"]').click();
  await button('Cancelar cuenta').click();
  await dlg.getByRole('heading',{name:'Servicios a cancelar',exact:true}).waitFor();
  assert.equal(await dlg.getByLabel('Origen de la solicitud').count(),0);
  assert.match(await dlg.locator('#gx-account-cancel-result').innerText(),/166\.60[\s\S]*117\.60[\s\S]*Próximo cobro/);
  await dlg.getByText('Hay un comprobante en revisión',{exact:true}).waitFor();
  assert.equal(await dlg.getByRole('button',{name:/Sí, cancelar cuenta|Hacer efectiva/}).count(),0);
  await button('Volver al expediente').click();
  await dlg.getByRole('heading',{name:'Perfil B2 Local',exact:true}).waitFor();
  await dlg.locator('#close-dialog').click();await dlg.waitFor({state:'hidden'});
  await page.locator('[data-client="'+regular+'"]').first().click();
  await dlg.getByRole('heading',{name:'Perfil mensual Local',exact:true}).waitFor();
  await dlg.locator('summary[aria-label="Más acciones"]').click();
  await button('Cancelar cuenta').click();
  await dlg.getByText('El saldo se conservará en el registro de baja, sin registrarlo como pagado.',{exact:true}).waitFor();
  assert.match(await dlg.locator('#gx-account-cancel-result').innerText(),/149\.00.*Próximo cobro/s);
  const cancellationInfo=dlg.locator('.gx-cancel-info');assert.equal(await cancellationInfo.getAttribute('open'),null);
  await cancellationInfo.locator('summary').click();await dlg.getByText('Accesos a retirar',{exact:true}).waitFor();
  await cancellationInfo.locator('summary').click();
  assert.equal(cancellations.length,0);
  await button('Sí, cancelar cuenta').click();
  await dlg.getByText('Cuenta cancelada en GOXION. Sin renovaciones futuras.',{exact:true}).waitFor();
  assert.equal(cancellations.length,1);
  assert.equal(writes.length,6);assert.deepEqual(unexpected,[]);assert.deepEqual(errors,[]);
  console.log('Admin promociones, prepago y deuda por periodo '+width+'px PASS');await page.close();
 }
}finally{await browser.close();server.kill()}
