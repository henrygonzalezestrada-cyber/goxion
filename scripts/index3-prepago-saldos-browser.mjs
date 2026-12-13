// Mismo contrato financiero, tres interfaces auténticas. Sólo transportes locales simulados.
import assert from 'node:assert/strict';
import {spawn} from 'node:child_process';
import {chromium,webkit} from 'playwright';

const engine=process.env.INDEX3_BROWSER==='webkit'?webkit:chromium;
const browser=await engine.launch({headless:true,args:engine===chromium?['--no-sandbox']:[]});
const origin='http://127.0.0.1:8878';
const server=spawn(process.execPath,['scripts/serve-preview.mjs'],{env:{...process.env,PORT:'8878'},stdio:'ignore'});
const id=n=>'00000000-0000-4000-8000-'+String(n).padStart(12,'0');
const clientId=id(1),source='supabase:goxion_hibrido_contrato_unico_v1';
const today=new Intl.DateTimeFormat('sv-SE',{timeZone:'America/Mexico_City',year:'numeric',month:'2-digit',day:'2-digit'}).format(new Date());
const period=today.slice(0,7)+'-01',later=new Date(Date.parse(today+'T12:00:00Z')+5*86400000).toISOString().slice(0,10);
const renewal=new Date(today+'T12:00:00Z');renewal.setUTCMonth(renewal.getUTCMonth()+3);
const coverage=renewal.toISOString().slice(0,10);
const amounts=text=>Array.from(text.matchAll(/\$\s*([\d,]+(?:\.\d{1,2})?)/g),m=>Math.round(Number(m[1].replace(/,/g,''))*100));
const cases=[
 {name:'paquete por liquidar',ordinary:0,pack:5900,due:5900},
 {name:'mensualidad y paquete',ordinary:5000,pack:9900,due:14900},
 {name:'B2 con saldo futuro',ordinary:10000,ordinaryDue:4000,pack:9900,due:13900},
 {name:'paquete cubierto',ordinary:0,pack:0,due:0},
 {name:'lectura contradictoria',ordinary:0,pack:5900,invalid:true}
];

async function check(scenario){
 const {ordinary,pack,ordinaryDue,invalid}=scenario;
 const b2=ordinaryDue!==undefined,paid=ordinary===0;
 const client={id:clientId,clave:'qa-prepago',nombre:'Cuenta de prueba',folio:'QA-P',estado:paid?'pagado':'pendiente',dia_pago:12,periodo_pendiente:period};
 const contracts=[{id:id(4),cliente_id:clientId,servicio_id:id(7),nombre:'Prime Video',monto:45,activo:true}];
 if(ordinary)contracts.unshift({id:id(3),cliente_id:clientId,servicio_id:id(6),nombre:'Servicio ordinario',monto:ordinary/100,activo:true});
 const row={adquisicion_id:id(8),cliente_id:clientId,contratos:[id(4)],nombre:'Prime Video',fecha_contratacion:today,meses_por_paquete:3,precio_paquete_centavos:9900,
  exigible_hoy_centavos:pack,cobertura_pagada_hasta:!pack?coverage:null,proximo_cobro:!pack?coverage:today};
 const mode=b2?'obligaciones_b2':'global_legacy';
 const state={ok:true,publicable:true,codigo:b2?'B2_VERIFICADO':'GLOBAL_VERIFICADO',cliente_id:clientId,fuente_saldo:mode,fuente_financiera:source,
  contrato_financiero:{modo:'oficial',version:'2.0',motor:'hibrido',contabilidad:mode},periodo:period,fecha_calculo:today,fecha_corte:today,estado:client.estado,esta_pagado_periodo:paid,
  total_actual:ordinary/100,total_pendiente_centavos:ordinary,subtotal:ordinary/100,desglose:[],prepagos:[row],total_ordinario_centavos:ordinary,
  total_con_prepagos_centavos:ordinary+pack+(invalid?1:0),total_prepago_pendiente_centavos:pack};
 const cargos=b2?[ordinaryDue,ordinary-ordinaryDue].map((c,i)=>({cargo_id:id(20+i),ciclo_id:id(19),cliente_servicio_id:id(3),acceso_id:id(25+i),periodo:period,
  servicio:'Servicio ordinario',ordinal:i+1,vence:i?later:today,total_centavos:c,base_centavos:c,principal_centavos:c,mora_centavos:0,descuento_centavos:0,pagado:false})):[];
 if(b2)Object.assign(state,{modo_cobro:'b2',periodos_abiertos:1,total_exigible_centavos:ordinaryDue,obligaciones:cargos});
 const quote={ok:true,cliente_id:clientId,ciclo_id:id(19),periodo:period,cobrable:true,periodos_abiertos:1,total_pendiente_centavos:ordinary,total_exigible_centavos:ordinaryDue,cargos};
 const context=await browser.newContext({viewport:{width:390,height:844},reducedMotion:'reduce',serviceWorkers:'block'});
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
  if(path==='login-admin')return json({ok:true,token:'admin-local'});
  if(path==='admin-datos')return json({ok:true,estado_financiero_fuente:source,estados_financieros:[state],clientes:[client],cliente_servicios:contracts,catalogo:[],pagos:[],notificaciones:[]});
  if(path==='mi-espacio')return json({ok:true,cliente:client,servicios:contracts,pagos:[],catalogo:[],notificaciones:[]});
  if(path==='estado-financiero'&&['mi_estado','obtener_admin'].includes(body.accion))return json({ok:true,estado_financiero:state});
  if(path==='estado-cuenta-beta')return json({ok:true,estado_cuenta:{...state,prepagos:undefined,total_con_prepagos_centavos:undefined,total_ordinario_centavos:undefined,total_prepago_pendiente_centavos:undefined}});
  if(path==='estado-financiero-b2-beta')return json({ok:true,modo:b2?'b2_multifecha':'global',calendario_financiero:b2?quote:null,puede_solicitar:false});
  if(path==='periodo-cobro')return json({ok:true,periodo_pendiente:period});
  return json({ok:true,estado:'vigente',solicitudes:[],clientes:[],periodos:[],notificaciones:[],estados:[],compensaciones:[],reportes:[],accesos:[],entregas:[],novedades:[],movimientos:[],resultado:{ok:true}});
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
   assert.doesNotMatch(await adminBalance.innerText(),/\$59/);
   await index.getByRole('heading',{name:'Saldo sin verificar',exact:true}).waitFor();
   assert.doesNotMatch(await info.textContent(),/\$|Saldo combinado/);
   assert.match(await space.locator('#focus-title').textContent(),/sincronizando/);
  }else{
   const expected=scenario.due;
   assert.ok(amounts(await adminBalance.innerText()).includes(expected),await adminBalance.innerText());
   assert.ok(amounts(await screen.locator('#gx3-hero').innerText()).includes(expected),await screen.locator('#gx3-hero').innerText());
   assert.ok(amounts(await info.textContent()).includes(expected),await info.textContent());
   assert.equal(await screen.getByRole('heading',{name:'Paquetes prepagados',exact:true}).count(),0);
   let details=screen.locator('#gx3-current .gx3-service-list > li').filter({hasText:'Prime Video'});
   if(!await details.count()){
    await screen.locator('#gx3-account-summary').click();
    details=screen.locator('#gx3-other p').filter({hasText:'Prime Video'});
   }
   assert.equal(await details.count(),1);
   if(pack)assert.ok(amounts(await meta.innerText()).includes(expected),await meta.innerText());
   else{assert.match(await details.innerText(),/Próximo cobro/);assert.match(await meta.innerText(),/Renovación de paquete/);}
   if(b2){
    const range=screen.locator('#gx3-all');
    await range.click();
    await screen.locator('#gx3-current .gx3-all-group').first().waitFor();
    await screen.locator('#gx3-account-summary').click();
    const accountPackage=screen.locator('#gx3-other p').filter({hasText:'Prime Video'});
    assert.deepEqual(amounts(await accountPackage.innerText()),[pack]);
    await range.click();
   }
   if(ordinary){
    assert.match(await screen.locator('#gx3-hero .gx3-due').innerText(),/Pago de servicios/);
    await screen.locator('#gx3-proof').click();
    await index.locator('#payment-modal[aria-hidden="false"]').waitFor();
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
