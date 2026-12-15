// Comparación sin red. Cada edición recibe exactamente la misma cuenta y hora.
import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import { mkdir, writeFile } from 'node:fs/promises';
import { resolve, sep } from 'node:path';
import { fileURLToPath } from 'node:url';
import { chromium, webkit } from 'playwright';
import { accounts, accountReads, clientId, future } from './fixtures/cuentas-cliente.mjs';
import { financialInstant, financialDay } from './fixtures/reloj-financiero.mjs';

if (!process.env.GOXION_OFICIAL) throw Error('Indica en GOXION_OFICIAL el checkout de la versión publicada.');
const candidate = fileURLToPath(new URL('../',import.meta.url));
const official = resolve(process.env.GOXION_OFICIAL);
assert.notEqual(resolve(candidate),official);
const engine = process.env.INDEX3_BROWSER === 'webkit' ? webkit : chromium;
const output = process.env.GOXION_EVIDENCIA;
if (output) await mkdir(output,{recursive:true});
const browser = await engine.launch();
const origin = 'http://127.0.0.1:18776';
const headers = {'access-control-allow-origin':'*','access-control-allow-methods':'GET, POST, OPTIONS','access-control-allow-headers':'*'};
const hash = b => createHash('sha256').update(b).digest('hex');
const result = [];
const failures = [];
const officialFocus = new Map();
const layout = {
  index:['#gx3-screen','.gx3-top','#gx3-hero','#gx3-current','#gx3-other','#gx3-support'],
  ayuda:['#gxi-shell','#focus','#focus-title','#focus-meta','#focus-action','#gxs-list']
};
const styleKeys = ['fontFamily','fontSize','fontWeight','lineHeight','padding','margin','borderRadius','backdropFilter','transitionProperty','transitionDuration','animationName'];
const money = cents => new Intl.NumberFormat('es-MX',{style:'currency',currency:'MXN'}).format(cents/100);

async function render(root,account,width,surface,edition) {
  const height = width===320?568:width===768?1024:844;
  const context = await browser.newContext({viewport:{width,height},deviceScaleFactor:1,isMobile:true,hasTouch:true,
    timezoneId:'Asia/Tokyo',reducedMotion:'reduce',serviceWorkers:'block',locale:'es-MX'});
  const errors = [];
  const read = accountReads(account);
  const b2 = account.ordinaryDue!==undefined;
  const page = await context.newPage();
  page.setDefaultTimeout(9000);
  try {
    await context.clock.setFixedTime(financialInstant);
    await context.addInitScript(()=>{
      localStorage.setItem('goxion_client_token','cuenta-ficticia');
      window.supabase={};
      window.GOXION_REALTIME={connect(){},disconnect(){},getStatus(){return 'SUBSCRIBED'}};
    });
    await context.routeWebSocket('**/*',ws=>ws.close());
    await context.route('**/*',async route=>{
      const req=route.request(),url=new URL(req.url());
      if(url.origin===origin&&url.pathname==='/qa-poppins-300.woff')return route.fulfill({path:resolve(candidate,'scripts/fixtures/poppins-300.woff'),headers});
      if(url.origin===origin){
        const file=resolve(root,'.'+decodeURIComponent(url.pathname));
        if(!file.startsWith(resolve(root)+sep))return route.abort();
        try{return await route.fulfill({path:file});}catch{return route.fulfill({status:404,body:''});}
      }
      if(url.hostname==='fonts.googleapis.com'){
        const weights=[300,400,500,600,700,800];
        const css=weights.map(w=>"@font-face {font-family:Poppins;font-style:normal;font-weight:"+w+";src:url("+(w===300?origin+"/qa-poppins-300.woff) format('woff')":origin+"/fonts/poppins-"+w+".woff2) format('woff2')")+"}").join('\n');
        return route.fulfill({contentType:'text/css',headers,body:css});
      }
      if(req.method()==='OPTIONS')return route.fulfill({status:204,headers});
      if(url.pathname.startsWith('/rest/v1/'))return route.fulfill({json:[],headers});
      if(account.unavailable&&['estado-financiero','estado-cuenta-beta'].includes(url.pathname.split('/').at(-1)))return route.fulfill({status:503,json:{ok:false},headers});
      if(url.pathname.startsWith('/functions/v1/'))return route.fulfill({json:read(url.pathname.split('/').at(-1),req.postDataJSON()||{}),headers});
      return route.abort();
    });
    page.on('pageerror',e=>errors.push(e.message));
    const path=surface==='ayuda'?'/ayuda.html':b2?'/preview/integracion-b2/index.html?f3=1&cliente=qa-prepago':'/index.html?cliente=qa-prepago';
    await page.goto(origin+path,{waitUntil:'domcontentloaded'});
    if(surface==='ayuda')await page.waitForFunction(id=>window.GOXION_V2_CLIENT_ID===id&&document.querySelector('#focus')?.dataset.state,clientId);
    else await page.locator('#gx3-screen[data-read-state]:not([data-read-state="loading"]) #gx3-hero').waitFor();
    await page.evaluate(async()=>{await document.fonts.ready;await new Promise(r=>requestAnimationFrame(()=>requestAnimationFrame(r)));});
    await page.waitForTimeout(800); // Termina la entrada del encabezado en ambos motores.
    const details=await page.evaluate(({selectors,keys,surface})=>{
      const get=s=>document.querySelector(s);
      const data=selectors.map(selector=>{
        const el=get(selector);
        if(!el)return null;
        const s=getComputedStyle(el),r=el.getBoundingClientRect();
        return {box:[r.x,r.y,r.width,r.height].map(v=>Math.round(v*2)/2),style:keys.map(k=>s[k])};
      });
      const shell=get(surface==='index'?'#gx3-screen':'#gxi-shell');
      const focus=get('#focus');
      const bottom=focus?.querySelector(':scope > .focus-bottom');
      const visible=e=>e.getClientRects().length&&getComputedStyle(e).visibility!=='hidden';
      const overflow=[...shell.querySelectorAll('button,summary,a,li,strong,h1,h2,p')].filter(visible).filter(e=>{
        const r=e.getBoundingClientRect();
        return r.left < -1 || r.right > innerWidth+1;
      }).map(e=>e.id||e.className);
      return {data,overflow,width:document.documentElement.scrollWidth,viewport:innerWidth,
        tree:[...shell.children].map(e=>e.id||e.classList[0]),
        heading:get('#gx3-pay-title')?.textContent||focus?.dataset.state,
        amount:get('#gx3-hero .gx3-amount')?.textContent||'',due:get('#gx3-hero .gx3-due')?.textContent||'',
        state:get('#gx3-screen')?.dataset.readState,focus:get('#focus-meta')?.textContent,
        bottomExtras:bottom?[...bottom.childNodes].filter(n=>n.nodeType===3?n.textContent.trim():n.nodeType===1&&visible(n)&&!n.matches('.focus-action,.gx-state-bubbles')).map(n=>n.textContent.trim()):[],
        href:get('#gx3-exit')?.getAttribute('href'),action:get('#gx3-proof')?.textContent||'',
        font:document.fonts.check('500 16px Poppins'),
        styles:[...document.querySelectorAll('link[rel="stylesheet"]')].map(e=>new URL(e.href).pathname)};
    },{selectors:layout[surface],keys:styleKeys,surface});
    assert.ok(details.font,'Poppins');
    assert.ok(details.width<=width+1&&details.viewport===width,JSON.stringify([details.width,details.viewport,width]));
    assert.deepEqual(details.overflow,[],surface+' elementos fuera de pantalla');
    assert.deepEqual(errors,[]);
    const png=await page.screenshot({animations:'disabled',scale:'css'});
    if(output)await writeFile(resolve(output,[engine.name(),width,account.key,surface,edition].join('-')+'.png'),png);
    if(surface==='index'&&edition==='candidato'){
      assert.equal(details.href,'./ayuda.html');
      if(account.review||account.invalid||account.quoteMismatch)assert.equal(details.action,'');
      if(account.invalid||account.quoteMismatch){assert.equal(details.heading,'Saldo sin verificar');assert.equal(details.amount,'');}
      else if(account.review){assert.equal(details.heading,'Comprobante en revisión');assert.equal(details.amount,'');}
      else if(account.settled||account.pack===0){assert.match(details.due,/\$0.00/);}
      else {
        assert.ok(details.amount.includes(money((account.ordinaryDue??account.ordinary)+(account.pack||0))),details.amount);
        if(b2&&account.ordinaryDue===0){assert.match(details.due,/Servicios/);assert.ok(details.due.includes(String(Number(future.slice(8)))));}
        if(account.extension){assert.equal(details.heading,'Prórroga activa');assert.match(details.due,new RegExp(Number(future.slice(8))+' de diciembre'));}
        if(account.overdue)assert.equal(details.heading,'Pago vencido');
        if(account.partial)assert.equal(details.heading,'Saldo pendiente');
      }
      assert.equal(!!details.action,!account.review&&!account.invalid&&!account.quoteMismatch&&account.ordinary>0&&account.periods!==2);
      if(b2&&!account.invalid&&!account.quoteMismatch&&account.ordinaryDue>0){
        const dayState=await page.evaluate(today=>{
          const model=window.GOXION_INDEX3.paymentModel;
          return model.groupState(model.groups().find(g=>g.fecha===today));
        },financialDay);
        assert.equal(dayState,'Vence hoy');
      }
      if(account.periods===2){
        const choices=page.locator('#gx3-current [data-gx3-select]');
        assert.equal(await choices.count(),3);
        await choices.last().click();
        assert.match(await page.locator('#gx3-hero .gx3-amount').textContent(),/49\.00/);
        await page.locator('#gx3-proof').click();
        await page.locator('#payment-modal[aria-hidden="false"]').waitFor();
        assert.match(await page.locator('#gx3-proof-amount').textContent(),/49\.00/);
      }
    }
    if(surface==='ayuda'&&edition==='candidato'){
      const state=account.invalid?'sync':account.review?'review':account.partial||account.quoteMismatch?'incomplete':account.overdue||account.periods===2?'overdue':
        account.extension?'extension':account.settled||account.pack===0?'clear':'soon';
      assert.equal(details.heading,state);
      if(account.extension){assert.match(details.focus,new RegExp(future.slice(8)+'/12'));assert.deepEqual(details.bottomExtras,[],'No agregar texto ni bloques bajo el CTA de prórroga');}
    }
    if(account.key==='mensual'){
      await page.emulateMedia({reducedMotion:'no-preference'});
      const control=page.locator(surface==='index'?'#gx3-account-summary':'#gxs-list .gxs-trigger').first();
      await control.click();
      await page.waitForFunction(surface=>surface==='index'?document.querySelector('#gx3-other')?.open:document.querySelector('#gxs-list .gxs-trigger')?.getAttribute('aria-expanded')==='true',surface);
      details.motion=await control.evaluate(el=>[getComputedStyle(el).transitionDuration,el.querySelectorAll('svg').length,document.querySelectorAll('#state-path,#gx3-screen [data-gx3-disclosure]').length]);
    }
    return {...details,png:hash(png)};
  }finally{await context.close();}
}

try{
  const widths=process.env.GOXION_ANCHOS?.split(',').map(Number)||[390,320,768];
  for(const width of widths){
    const selected=width===390?accounts:accounts.filter(s=>['varios','mixto','b2-periodos','combo'].includes(s.key));
    for(const account of selected){
      for(const surface of ['ayuda','index']){
        const label=engine.name()+' '+width+' '+account.key+' '+surface;
        try{
          const [a,b]=await Promise.all([render(official,account,width,surface,'oficial'),render(candidate,account,width,surface,'candidato')]);
          assert.deepEqual(b.styles,a.styles);
          assert.deepEqual(b.data[0]?.style,a.data[0]?.style);
          if(surface==='ayuda'){
            officialFocus.set(width+'|'+a.heading,a.data[1]?.style);
            // Mi Espacio ya tiene una forma de cristal propia de cada estado.
            // Un saldo recién reconocido puede pasar de «al corriente» a «pendiente».
            const reference=officialFocus.get(width+'|'+b.heading);
            if(reference)assert.deepEqual(b.data[1]?.style,reference);
            else if(a.heading===b.heading)assert.deepEqual(b.data[1]?.style,a.data[1]?.style);
          }else assert.deepEqual(b.data[1]?.style,a.data[1]?.style);
          assert.deepEqual(b.motion,a.motion);
          const ordinary=account.pack===undefined;
          if(ordinary){assert.deepEqual(b.tree,a.tree);assert.deepEqual(b.data,a.data);assert.equal(b.heading,a.heading);}
          const geom=JSON.stringify(a.data.map(x=>x?.box))===JSON.stringify(b.data.map(x=>x?.box));
          const samePixels=a.png===b.png;
          console.log(label+(samePixels?' · píxeles iguales':' · imagen distinta')+(geom?' · geometría igual':' · geometría adaptada'));
          result.push({width,case:account.key,surface,samePixels,geometry:geom,official:a.png,candidate:b.png,heading:b.heading,amount:b.amount});
        }catch(e){failures.push(label+': '+e.message);console.error(label+' · ERROR '+e.message);}
      }
    }
  }
  if(output)await writeFile(resolve(output,engine.name()+'.json'),JSON.stringify(result,null,2));
  assert.deepEqual(failures,[]);
} finally {await browser.close();}
