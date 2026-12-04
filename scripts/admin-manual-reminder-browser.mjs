// Uses the real Admin entry but intercepts all external traffic. No live session or sends.
import assert from 'node:assert/strict';
import {chromium} from 'playwright';
import fs from 'node:fs';
import path from 'node:path';
const id='00000000-0000-4000-8000-000000000001';
const fixture='https://qa-admin.test';
const period=new Intl.DateTimeFormat('sv-SE',{timeZone:'America/Mexico_City',year:'numeric',month:'2-digit'}).format(new Date());
const dayOffset=days=>new Intl.DateTimeFormat('sv-SE',{timeZone:'America/Mexico_City',year:'numeric',month:'2-digit',day:'2-digit'}).format(new Date(Date.now()+86400000*days));
const old=dayOffset(-10);
(async()=>{
const browser=await chromium.launch({executablePath:process.env.GX_CHROMIUM_PATH||undefined,headless:true});
try{
 for(const mode of ['global','b2','no-phone','failure','timeout','review']){
  const page=await browser.newPage({viewport:{width:mode==='no-phone'?320:390,height:844},reducedMotion:'reduce',serviceWorkers:'block'});
  await page.addInitScript(()=>{window.supabase={};window.GOXION_REALTIME={connect(){},disconnect(){},getStatus(){return 'SUBSCRIBED';}};});
  const reads=[];let outbound=[],frameFail=mode==='failure'||mode==='timeout',invalid=[];
  const interceptWhatsApp=async r=>{outbound.push(new URL(r.request().url()));return r.fulfill({status:200,contentType:'text/html; charset=utf-8',body:'<p>Simulación local; WhatsApp no recibió la solicitud.</p>'});};
  await page.context().route('https://wa.me/**',interceptWhatsApp);
  await page.context().route('https://api.whatsapp.com/**',interceptWhatsApp);
  await page.routeWebSocket('**/*',s=>s.close());
  await page.route('**/*',async r=>{
   const req=r.request(),url=new URL(req.url());
   if(url.origin===fixture){
    const file=path.resolve(process.cwd(),'.'+url.pathname);
    if(!file.startsWith(process.cwd()+'/')||!fs.existsSync(file))return r.abort();
    const mime={'.html':'text/html','.js':'application/javascript','.css':'text/css','.svg':'image/svg','.png':'image/png'};
    return r.fulfill({path:file,contentType:mime[path.extname(file)]});
   }
   if(['wa.me','api.whatsapp.com'].includes(url.hostname))return interceptWhatsApp(r);
   if(!url.hostname.endsWith('.supabase.co'))return r.abort();
   const headers={'Access-Control-Allow-Origin':'*','Access-Control-Allow-Headers':'content-type,x-admin-token,authorization,apikey','Access-Control-Allow-Methods':'POST,OPTIONS'};
   if(req.method()==='OPTIONS')return r.fulfill({status:204,headers});
   const endpoint=url.pathname.split('/').at(-1), body=req.postDataJSON()||{}, action=body.accion;
   const isTask=req.frame().url().includes('panel-task=reminder');
   const token=req.headers()['x-admin-token'];
   reads.push({endpoint,action,id:body.datos?.cliente_id,token,isTask});
   const b2=mode==='b2'||mode==='review';
   const account={cliente_id:id,periodo:period,estado:'vencido',total_actual:199,dias_atraso:4,subtotal:199,desglose:[{concepto:'Saldo',monto:199}]};
   const root={clientes:[{id,nombre:'Cliente de prueba',folio:'QA-01',estado:'pendiente',periodo_pendiente:period+'-01',dia_pago:1,telefono_normalizado:mode==='no-phone'?'':'525500000000'}],cliente_servicios:[],catalogo:[],notificaciones:[],pagos:[]};
   let json={ok:true,clientes:[],solicitudes:[],activaciones:[],servicios:[],cuentas:[],accesos:[],credenciales:[],entregas:[],promociones:[],opiniones:[],resumen:{},estados:[],periodos:[],tratos:[],reportes:[],calificaciones:[]};
   let status=200;
   if(endpoint==='login-admin')json={ok:true,token:'qa-reminder-session'};
   if(endpoint==='admin-datos')json={ok:true,...root};
   if(action==='listar_admin')json={ok:true,estados:[account]};
   if(action==='comparar_admin')json={ok:true,estados:[]};
   if(action==='b2_listar_prorrogas'&&isTask&&frameFail){
     if(mode==='timeout'){
       await new Promise(resolve=>setTimeout(resolve,8000));
       return r.abort().catch(()=>{});
     }
     status=503;json={ok:false,error:'No mostrar trazas del servidor'};}
   if(action==='b2_listar_comprobantes')json={ok:true,modo:b2?'b2_multifecha':'global',comprobantes:mode==='review'?[{estado:'reportado'}]:[]};
   if(action==='b2_cotizar_ciclo')json={ok:true,resultado:{ok:true,periodo:period,cargos:[
    {vence:old,total_centavos:7900,base_centavos:7900},{vence:dayOffset(10),total_centavos:12000,base_centavos:12000}
   ]}};
   if(isTask && /aprobar|enviar|marcar|guardar|actualizar|registrar/.test(action||''))invalid.push(action);
   return r.fulfill({headers,status,json});
  });
  await page.goto(fixture+'/admin.html');
  await page.getByLabel('Usuario',{exact:true}).fill('prueba');
  await page.getByLabel('Contraseña',{exact:true}).fill('sin-acceso-real');
  await page.getByRole('button',{name:'Entrar al Admin'}).click();
  await page.locator('a[href="#clientes"]:visible').first().click();
  await page.locator('[data-client="'+id+'"]').first().click();
  const dialog=page.getByRole('dialog');
  await dialog.locator('[data-feature="reminder"]').first().click({timeout:8000});
  if(mode==='failure'||mode==='timeout'){
    await dialog.getByText(mode==='timeout'?'La consulta del cobro tardó demasiado.':'No se pudieron verificar los datos del cobro.',{exact:false}).waitFor({timeout:12500});
    assert.equal(await dialog.getByRole('link',{name:/WhatsApp/}).count(),0);
    frameFail=false;
    await dialog.getByRole('button',{name:'Volver a consultar'}).click();
  }
  if(mode==='review'){
    await dialog.getByText('Este cliente no tiene un cobro que requiera recordatorio ahora.',{exact:false}).waitFor({timeout:8000});
    assert.equal(await dialog.getByRole('link',{name:/WhatsApp/}).count(),0);
  }else{
    const link=dialog.getByRole('link',{name:mode==='no-phone'?'Elegir contacto en WhatsApp':'Abrir WhatsApp',exact:true});
    await link.waitFor({timeout:12000});
    const href=new URL(await link.getAttribute('href'));
    assert.equal(href.hostname,mode==='no-phone'?'api.whatsapp.com':'wa.me');
    if(mode!=='no-phone')assert.equal(href.pathname,'/525500000000');
    assert(href.searchParams.get('text').includes(mode==='b2'?'$79.00':'$199.00'));
    if(mode==='b2')assert(!href.searchParams.get('text').includes('$199.00'));
    assert.equal(await dialog.locator('iframe').count(),0);
    assert.equal(await dialog.evaluate(d=>d.scrollWidth<=window.innerWidth),true);
    assert.equal(await page.evaluate(()=>localStorage.getItem('GOXION_ADMIN_TOKEN')),null);
    if(mode==='global'){
      const [tab]=await Promise.all([page.context().waitForEvent('page'),link.click()]);
      await tab.getByText('Simulación local;', {exact:false}).waitFor({timeout:8000});
      assert.equal(outbound[0]?.href,href.href);
      await tab.close();
    }
  }
  const selected=reads.filter(x=>x.isTask&&['b2_listar_prorrogas','b2_listar_comprobantes','b2_cotizar_ciclo'].includes(x.action));
  assert(selected.some(x=>x.action==='b2_listar_prorrogas'));
  assert(selected.every(x=>x.id===id&&x.token==='qa-reminder-session'));
  assert.equal(invalid.length,0);assert.equal(outbound.length,mode==='global'?1:0);
  console.log('PASS',mode);
  await page.close();
 }
}finally{await browser.close()}
})().catch(e=>{console.error(e);process.exitCode=1});
