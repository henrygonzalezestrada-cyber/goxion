// Real Admin form, synthetic reports. No outgoing requests except localhost.
import assert from 'node:assert/strict';
const uid=n=>'00000000-0000-4000-8000-'+String(n).padStart(12,'0');
const id=uid(1),proof=uid(2);
const today=new Intl.DateTimeFormat('sv-SE',{timeZone:'America/Mexico_City'}).format(new Date());
const day=n=>new Date(Date.parse(today+'T12:00:00Z')+n*86400000).toISOString().slice(0,10);
const period=today.slice(0,7)+'-01',prior=new Date(Date.parse(period+'T12:00:00Z')-86400000).toISOString().slice(0,7)+'-01';
const actions={monthly:'admin_aprobar_comprobante_mensual',b2:'admin_aprobar_comprobante_b2_seleccion',mixed:'admin_aprobar_comprobante_mixto',mixedB2:'admin_aprobar_comprobante_mixto',manual:'admin_registrar_pago_externo_seleccion'};
export async function testAdaptive(browser,origin){
 for(const width of [320,390])for(const kind of Object.keys(actions)){
  const page=await browser.newPage({viewport:{width,height:844},reducedMotion:'reduce',serviceWorkers:'block'});
  page.setDefaultTimeout(10000);
  const errors=[],reads=[],writes=[],unexpected=[];
  const review=kind!=='manual',multi=kind==='b2'||kind==='manual'||kind==='mixedB2',mixed=kind.startsWith('mixed');
  const monthly={origen_tipo:'mensual',origen_id:id,nombre:'Ciclo mensual',vencimiento:day(-2),saldo_pendiente_centavos:11000,mora_centavos:1000,mora_maxima_centavos:5000,admite_decision_mora:true,admite_abono:true,liquidado:false};
  const access=[{...monthly,origen_tipo:'acceso',origen_id:uid(5),nombre:'Servicio actual'},{...monthly,origen_tipo:'acceso',origen_id:uid(6),nombre:'Servicio futuro',vencimiento:day(4),saldo_pendiente_centavos:7900,mora_centavos:0}];
  const catalog=multi?access:[monthly];
  const account={ok:true,cliente_id:id,periodo:period,estado:review?'revision':'vencido',pago_en_revision:review,modo_cobro:multi?'b2':'global',fuente_saldo:multi?'obligaciones_b2':'global_legacy',codigo:multi?'B2_VERIFICADO':'GLOBAL_VERIFICADO',fuente_financiera:'supabase:goxion_hibrido_contrato_unico_v1',contrato_financiero:{modo:'oficial',motor:'hibrido',version:'2.0',contabilidad:multi?'obligaciones_b2':'global_legacy'},publicable:true,total_actual:multi?189:110,total_pendiente_centavos:multi?18900:11000,subtotal:multi?179:100,obligaciones:[],desglose:[]};
  page.on('pageerror',e=>errors.push(e.message));
  await page.addInitScript(()=>{window.supabase={};window.GOXION_REALTIME={connect(){},disconnect(){},getStatus(){return 'SUBSCRIBED'}}});
  await page.routeWebSocket('**/*',s=>s.close());
  await page.route('**/*',async route=>{
   const req=route.request(),url=new URL(req.url());
   if(url.origin===origin)return route.continue();
   if(!url.pathname.startsWith('/functions/v1/'))return route.abort();
   const headers={'access-control-allow-origin':'*','access-control-allow-headers':'*','access-control-allow-methods':'POST, OPTIONS'};
   if(req.method()==='OPTIONS')return route.fulfill({status:204,headers});
   const endpoint=url.pathname.split('/').at(-1),body=req.postDataJSON()||{},action=body.accion,data=body.datos||{};
   const json=(v,status=200)=>route.fulfill({status,headers,contentType:'application/json',body:JSON.stringify(v)});
   if(endpoint==='login-admin')return json({ok:true,token:'qa-local-only'});
   if(endpoint==='admin-datos')return json({ok:true,estado_financiero_fuente:account.fuente_financiera,clientes:[{id,nombre:'Cliente Local',folio:'QA-01',estado:'pendiente',pago_en_revision:review,periodo_pendiente:period,dia_pago:10}],catalogo:[],cliente_servicios:[],notificaciones:[],pagos:[],estados_financieros:[account]});
   if(action==='listar_admin')return json({ok:true,estados:[account]});
   if(action==='b2_cotizar_ciclo')return json({ok:true,resultado:{ok:true,cargos:[],comprobante_en_revision:review}});
   if(action==='b2_listar_comprobantes')return json({ok:true,modo:multi?'b2_multifecha':'global',comprobantes:[]});
   if(action==='simular_calendario_beta')return json({ok:true,calendario:{servicios:[]}});
   if(action==='admin_consultar_comprobante_mixto'&&mixed){
    const mix=[multi?access[0]:monthly,{origen_tipo:'prepago',origen_id:uid(9),nombre:'Paquete 3 meses',saldo_pendiente_centavos:9900}];
    const asignaciones=mix.map(({origen_tipo,origen_id,saldo_pendiente_centavos:v})=>({origen_tipo,origen_id,saldo_esperado_centavos:v,monto_centavos:v}));
    return json({ok:true,resultado:{ok:true,cliente_id:id,reporte_id:proof,periodo:period,acreditado:false,monto_centavos:20900,...(multi?{origen:'b2'}:{}),alcance:{asignaciones,obligaciones:mix}}});
   }
   if(action===({monthly:'admin_cotizar_comprobante_mensual',mixed:'admin_cotizar_comprobante_mensual',mixedB2:'admin_cotizar_comprobante_b2_seleccion',b2:'admin_cotizar_comprobante_b2_seleccion',manual:'admin_cotizar_pago_externo'})[kind]){
    reads.push(data);
    if(mixed)return json({ok:true,resultado:{ok:true,cliente_id:id,reporte_id:proof,mixto:true}});
    const items=kind==='monthly'&&data.fecha_pago===day(-2)?[{...monthly,mora_centavos:0,saldo_pendiente_centavos:10000}]:catalog;
    const total=items.reduce((s,r)=>s+r.saldo_pendiente_centavos,0);
    return json({ok:true,resultado:{ok:true,cliente_id:id,periodo:data.periodo||period,fecha_calculo:data.fecha_pago,
     ...(review?{reporte_id:proof,monto_reportado_centavos:total}:{modo_captura:'seleccion_v1',periodos_disponibles:[{periodo:prior},{periodo:period}]}),
     obligaciones:items,total_pendiente_centavos:total}});
   }
   if(action===actions[kind]){
    writes.push(data);
    if(kind==='monthly'&&writes.length===1)return route.abort();
    const total=data.asignaciones.reduce((n,v)=>n+v.monto_centavos,0);
    return json({ok:true,resultado:{ok:true,operation_id:data.operation_id,reporte_id:proof,monto_centavos:total}});
   }
   if(endpoint==='acciones-financieras'&&!['finanzas_resumen','finanzas_actualizar_divisas'].includes(action))unexpected.push(action);
   return json({ok:true,clientes:[],periodos:[],solicitudes:[],estados:[],tratos:[],reportes:[],notificaciones:[],comprobantes:[],resultado:{ok:true}});
  });
  try{
   await page.goto(origin+'/admin.html',{waitUntil:'domcontentloaded'});
   await page.getByLabel('Usuario',{exact:true}).fill('operador-local');await page.getByLabel('Contraseña',{exact:true}).fill('sin-acceso-real');
   await page.getByRole('button',{name:'Entrar al Admin'}).click();
   const dlg=page.locator('#detail');
   if(kind==='monthly'&&width===320){
    await page.locator('[data-operation="pay-'+id+'"]:visible').first().click();
    await dlg.locator('[data-feature="approve"]').first().click();
   }else{
    await page.locator('a[href="#clientes"]:visible').first().click();
    await page.locator('[data-client="'+id+'"]').first().click();
    await dlg.locator('[data-external-pay]').click();
   }
   const form=dlg.locator('[data-payment-review]'),rows=form.locator('.gx-fin-payment-choice'),cta=form.locator('button[type=submit]'),confirm=form.locator('#gx-b2-review-confirm');
   await rows.first().waitFor();
   assert.equal(await form.locator('select[name="punctual"]').count(),0);
   assert.equal(await form.locator('#gx-b2-review-note').isVisible(),false);
   assert.equal(await form.locator('.gx-b2-adjust[open]').count(),0);
   assert.equal(await cta.isDisabled(),true);
   assert.equal(await form.locator('#gx-payment-period').isVisible(),kind==='manual');
   if(kind==='monthly'){
    assert.equal(await rows.count(),1);
    assert.equal(await rows.locator('input[type=checkbox]:visible').count(),0);
    await confirm.check();assert.equal(await cta.textContent(),'Acreditar $110.00');
    await form.getByLabel('Fecha real del depósito').fill(day(-2));
    await form.getByText('Acreditar $100.00',{exact:true}).waitFor();
    assert.equal(await confirm.isChecked(),false);
    await form.getByText('Ajustar importe o mora',{exact:true}).click();
    const adjust=form.getByLabel('Ajustar mora',{exact:true});
    await adjust.check();assert.equal(await confirm.isDisabled(),true);
    await adjust.uncheck();assert.equal(await confirm.isDisabled(),false);
    assert.equal(reads.at(-1).reporte_id,proof);
   }else{
    assert.equal(await rows.count(),2);assert.equal(await confirm.isDisabled(),true);
    if(kind==='manual'){
     await form.locator('#gx-payment-period').selectOption(prior);
     await rows.first().waitFor();assert.equal(reads.at(-1).periodo,prior);
    }
    await rows.nth(1).locator('label.gx-fin-check').first().locator('input').check();
    assert.equal(await cta.textContent(),mixed?'Acreditar $99.00':'Acreditar $79.00');
    if(multi&&!mixed)assert.match(await rows.nth(1).innerText(),/Adelanto/);
   }
   assert.equal(await form.evaluate(node=>node.scrollWidth<=window.innerWidth),true);
   assert.equal(writes.length,0);
   await confirm.check();assert.equal(await cta.isEnabled(),true);await cta.click();
   if(kind==='monthly'){
    await dlg.getByText('Reintentar misma operación',{exact:true}).click();
    assert.deepEqual(writes[0],writes[1]);
   }
   await dlg.getByText('Pago acreditado',{exact:true}).waitFor();
   assert.equal(writes.length,kind==='monthly'?2:1);
   const paid=writes[0];assert.equal(paid.cliente_id,id);assert.equal(paid.confirmado,true);assert.ok(paid.operation_id);
   if(review)assert.equal(paid.reporte_id,proof);else assert.equal(paid.periodo,prior);
   assert.equal(paid.asignaciones.length,1);
   const item=paid.asignaciones[0];
   assert.equal(item.origen_id,kind==='monthly'?id:mixed?uid(9):uid(6));
   assert.equal(item.monto_centavos,kind==='monthly'?10000:mixed?9900:7900);
   assert.equal('motivo_mora' in item,false);
   assert.equal(paid.fecha_pago,kind==='monthly'?day(-2):today);
   assert.deepEqual(unexpected,[]);assert.deepEqual(errors,[]);
   console.log('Admin adaptativo '+kind+' '+width+'px PASS');
  }catch(e){console.log('QA',kind,width,errors,unexpected,await page.locator('#detail').innerText().catch(()=>''));throw e}
  finally{await page.close()}
 }
}
