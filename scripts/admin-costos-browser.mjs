import assert from 'node:assert/strict';
import {readFileSync,mkdirSync} from 'node:fs';
import {runInNewContext} from 'node:vm';
import {spawn} from 'node:child_process';
import {chromium,webkit} from 'playwright';
const src=readFileSync('panel-admin/app.js','utf8');
const helper=src.slice(src.indexOf('function gxFinCostoVista('),src.indexOf('function wt(y){'));
const vm={};runInNewContext(helper,vm);
const calc=(...args)=>JSON.parse(JSON.stringify(vm.gxFinCostoVista(...args)));
assert.deepEqual(calc('1200','1','12',3),{unidad:100,total:300});
assert.deepEqual(calc('119','1','1',3),{unidad:119,total:357});
assert.deepEqual(calc('1000','0.5','12',2),{unidad:41.67,total:83.34});
assert.deepEqual(calc('99','1','1',0),{unidad:99,total:0});
for(const args of [['','1','1',3],['99','','1',3],['99','1','1',null],['99','1','3',3],['-1','1','1',3]])assert.equal(vm.gxFinCostoVista(...args),null);
const bt=process.env.INDEX3_BROWSER==='webkit'?webkit:chromium;
const browser=await bt.launch({headless:true,args:bt===chromium?['--no-sandbox']:[]});
const origin='http://127.0.0.1:8894';
const server=spawn(process.execPath,['scripts/serve-preview.mjs'],{env:{...process.env,PORT:'8894'},stdio:'ignore'});
for(let i=0;i<90;i++){try{if((await fetch(origin+'/admin.html')).ok)break}catch{}await new Promise(r=>setTimeout(r,120))}
const today=new Intl.DateTimeFormat('sv-SE',{timeZone:'America/Mexico_City',year:'numeric',month:'2-digit',day:'2-digit'}).format(new Date());
const id='00000000-0000-4000-8000-000000000001',svc='00000000-0000-4000-8000-000000000002';
try{
 for(const width of [320,390]){
  const page=await browser.newPage({viewport:{width,height:844},reducedMotion:'reduce',serviceWorkers:'block'});
  const writes=[],errors=[],unexpected=[];
  let platform={id:svc,nombre:'Plataforma QA',cuentas:3,moneda:'MXN',importe_original:1200,periodicidad_meses:12,tipo_cambio_mxn:1,tipo_cambio_fecha:today,vencimiento:null,vencimiento_confirmado:false,mercado_mensual_mxn:null,costo_mensual_mxn:100,costo_mensual_base_mxn:100,costo_total_mxn:300};
  const statement={ok:true,cliente_id:id,periodo:today.slice(0,7)+'-01',estado:'pendiente',codigo:'GLOBAL_VERIFICADO',fuente_saldo:'global_legacy',fuente_financiera:'supabase:goxion_hibrido_contrato_unico_v1',contrato_financiero:{modo:'oficial',motor:'hibrido',version:'2.0',contabilidad:'global_legacy'},publicable:true,total_actual:45,total_pendiente_centavos:4500,subtotal:45,desglose:[]};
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
   if(endpoint==='admin-datos')return json({ok:true,estado_financiero_fuente:'supabase:goxion_hibrido_contrato_unico_v1',estados_financieros:[statement],clientes:[{id,nombre:'Perfil QA',folio:'QA-1',estado:'pendiente',dia_pago:15}],cliente_servicios:[],catalogo:[{id:svc,nombre:'Plataforma QA',precio:45,cuentas:3}],promociones_activas:[],notificaciones:[],pagos:[]});
   if(endpoint==='acciones-financieras'){
    if(action==='finanzas_actualizar_divisas')return json({ok:true,resultado:{ok:true,estado:'actualizado',tasas:[]}});
    if(action==='finanzas_resumen')return json({ok:true,resultado:{ok:true,mes:data.mes,fecha_snapshot:today,plataformas:[platform],movimientos:[],ingresos_registrados_centavos:0,egresos_registrados_centavos:0,flujo_registrado_centavos:0,mora_identificada_centavos:0,incobrables_registrados_centavos:0,saldo_actual_centavos:4500,saldo_vencido_actual_centavos:0,ingreso_mensual_proyectado_mxn:45,costo_mensual_proyectado_mxn:platform.costo_total_mxn,margen_bruto_proyectado_mxn:45-platform.costo_total_mxn,ingreso_asignado_mxn:45,ingreso_sin_asignar_mxn:0,divisas:[]}});
    if(action==='finanzas_configurar_costo'){
     writes.push(data);
     const cost=calc(data.importe_original,data.tipo_cambio_mxn,data.periodicidad_meses,platform.cuentas);
     platform={...platform,...data,costo_mensual_mxn:cost.unidad,costo_mensual_base_mxn:cost.unidad,costo_total_mxn:cost.total};
     return json({ok:true,resultado:{ok:true,costo_mensual_mxn:cost.unidad}});
    }
    if(/^(finanzas_registrar|admin_registrar|b2_aprobar|acreditar)/.test(action||'')){unexpected.push(action);return json({ok:false,error:'Escritura no autorizada'},400)}
   }
   return json({ok:true,clientes:[],periodos:[],solicitudes:[],estados:[],tratos:[],reportes:[],notificaciones:[],comprobantes:[],revision:[],resultado:{ok:true}});
  });
  await page.goto(origin+'/admin.html',{waitUntil:'domcontentloaded'});
  await page.getByLabel('Usuario',{exact:true}).fill('operador-local');await page.getByLabel('Contraseña',{exact:true}).fill('sin-acceso-real');await page.getByRole('button',{name:'Entrar al Admin'}).click();
  await page.locator('a[href="#gestion/finanzas"]:visible').first().click();
  const row=page.locator('[data-cost-row="'+svc+'"]');await row.waitFor();
  assert.match(await row.innerText(),/3 cuentas madre/);assert.match(await row.innerText(),/300/);
  await row.getByRole('button',{name:'Editar costo'}).click();
  const dlg=page.locator('[data-cost-editor]');await dlg.waitFor();
  const metric=dlg.locator('[data-cost-estimate]');
  assert.match(await metric.innerText(),/300/);
  assert.equal(await dlg.getByLabel('Tipo de cambio (MXN por unidad)',{exact:true}).isVisible(),false);
  assert.equal(await dlg.getByLabel('Próxima renovación (opcional)',{exact:true}).isVisible(),false);
  assert.equal(await dlg.locator('details').getAttribute('open'),null);
  await dlg.getByLabel('Periodicidad',{exact:true}).selectOption('1');await dlg.getByLabel('Importe por cuenta',{exact:true}).fill('119');
  assert.match(await metric.innerText(),/357/);
  await dlg.getByLabel('Moneda',{exact:true}).selectOption('TRY');
  assert.equal(await dlg.getByRole('button',{name:'Guardar costo'}).isEnabled(),false);
  await dlg.getByLabel('Tipo de cambio (MXN por unidad)',{exact:true}).fill('0.5');assert.match(await metric.innerText(),/178\.50/);
  await dlg.getByLabel('Moneda',{exact:true}).selectOption('MXN');assert.match(await metric.innerText(),/357/);
  mkdirSync('artifacts/admin-costos',{recursive:true});
  await page.screenshot({path:'artifacts/admin-costos/'+bt.name()+'-'+width+'.png'});
  await dlg.getByRole('button',{name:'Guardar costo'}).click();await dlg.waitFor({state:'hidden'});
  assert.equal(writes.length,1);assert.equal(writes[0].vencimiento,null);assert.equal(writes[0].vencimiento_confirmado,false);assert.equal(writes[0].confirmado,true);assert.equal(writes[0].importe_original,119);assert.equal(writes[0].periodicidad_meses,1);assert.equal(Object.hasOwn(writes[0],'cuentas'),false);
  assert.match(await row.innerText(),/357/);
  assert.deepEqual(unexpected,[]);assert.deepEqual(errors,[]);
  console.log(bt.name()+' '+width+'px: costo anual/mensual, divisa, cantidad, fecha opcional, no egreso PASS');await page.close();
 }
}finally{await browser.close();server.kill()}
