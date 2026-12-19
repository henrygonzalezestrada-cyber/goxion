import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import http from 'node:http';
import {chromium,webkit} from 'playwright';
const root=process.cwd(), base='preview/transicion-cuenta/';
const read=p=>fs.readFileSync(path.join(root,p),'utf8');
for(const file of ['ayuda.html','ayuda-espejo-feed-v2.html']){
 const source=read(file);
 assert.match(source,/data-gx-account-transition="source"/);
 assert.match(source,/transicion-cuenta\/account-transition\.js/);
 assert.doesNotMatch(source,/18-b2-index-ruta-oficial\.js/);
 assert.equal(source.includes('data-gx-account-surface="official"'),file==='ayuda.html');
}
for(const file of ['index.html','preview/integracion-b2/index.html','index-espejo-transicion.html',base+'preview/integracion-b2/index.html']){
 const html=read(file);
 assert.match(html,/data-gx-account-transition="index"/);
 assert.doesNotMatch(html,/role="status">Preparando tu estado de cuenta/);
 if(file!=='index.html')assert.match(html,/noindex,nofollow/);
 assert.equal(html.includes('data-gx-account-surface="official"'),file==='index.html'||file==='preview/integracion-b2/index.html');
}
let mode='oficial', calls=0, delay=700;
const sourceFixture='<!doctype html><html data-gx-account-transition="source"><head><link rel="stylesheet" href="/'+base+'account-transition.css"></head><body style="background:#15151a"><button id="focus-action" onclick="irAlTicket()" style="width:140px;height:44px">Ver mi cuenta</button><script>window.goxionCurrentClientKey="qa-fixture";window.GOXION_CORE={getClientToken:()=>"test-only",endpoint:()=>"/regime"};</script><script src="/'+base+'account-transition.js"></script></body></html>';
const server=http.createServer((req,res)=>{
 const pathname=new URL(req.url,'http://localhost').pathname.slice(1);
 if(pathname==='ayuda-espejo-feed-v2.html'||pathname==='ayuda.html'){res.setHeader('Content-Type','text/html');return res.end(pathname==='ayuda.html'?sourceFixture.replace('data-gx-account-transition="source"','data-gx-account-transition="source" data-gx-account-surface="official"'):sourceFixture)}
 if(pathname==='regime'){
  calls++;const current=mode;return setTimeout(()=>{res.setHeader('Content-Type','application/json');res.end(JSON.stringify(current==='failed'?{ok:false}:{ok:true,modo:current}))},delay);
 }
 if(pathname===base+'account-transition.js'||pathname===base+'account-transition.css'||pathname==='index.html'||pathname==='preview/integracion-b2/index.html'||pathname==='index-espejo-transicion.html'||pathname===base+'preview/integracion-b2/index.html'||pathname==='assets/css/index3.css'){
  res.setHeader('Content-Type',pathname.endsWith('.css')?'text/css':pathname.endsWith('.js')?'text/javascript':'text/html');
  try{return res.end(read(pathname))}catch{return res.end('')}
 }
 // Serve an isolated verified data-ready event in the real destination HTML; no live client calls.
 if(pathname.endsWith('/index3-motion.js')){res.setHeader('Content-Type','text/javascript');return res.end('setTimeout(()=>{const n=document.createElement("div");n.id="gx3-screen";n.innerHTML=\'<a href="./ayuda.html" id="gx3-exit">Volver</a><strong>Cuenta verificada (fixture)</strong>\';document.getElementById("app").append(n);document.documentElement.classList.add("gx3-shell-ready")},700)')}
 res.setHeader('Content-Type',pathname.endsWith('.css')?'text/css':'text/javascript');res.end('');
});
await new Promise(r=>server.listen(0,'127.0.0.1',r));
const url='http://127.0.0.1:'+server.address().port;
const engine=process.env.GX_BROWSER==='webkit'?webkit:chromium;
const browser=await engine.launch(engine===webkit?{headless:true}:{headless:true,executablePath:process.env.CHROMIUM_PATH||undefined,args:['--no-sandbox']});
try{
 for(const official of [false,true]){
 mode='oficial';calls=0;
 const source=official?'ayuda.html':'ayuda-espejo-feed-v2.html';
 const monthly=official?'index.html':'index-espejo-transicion.html';
 const multi=official?'preview/integracion-b2/index.html':base+'preview/integracion-b2/index.html';
 const context=await browser.newContext({viewport:{width:390,height:844},isMobile:true,hasTouch:true});
 const page=await context.newPage();
 await page.route('**/*',route=>route.request().url().startsWith(url)?route.continue():route.abort());
 const go=()=>page.goto(url+'/'+source);
 await go();
 const button=page.locator('#focus-action');
 await button.click();
 assert.equal(await button.getAttribute('aria-busy'),'true');
 await page.evaluate(()=>irAlTicket());
 await page.waitForURL('**/'+monthly+'?*');
 assert.equal(calls,1,'double tap must not repeat lookup');
 assert.equal(await page.locator('.gx-account-arrival-status').isVisible(),true);
 assert.equal(await page.locator('.gx-account-arrival-status').innerText(),'');
 await page.waitForSelector('#gx3-screen');
 assert.equal(await page.locator('.gx-account-arrival').isVisible(),false);
 assert.equal(new URL(await page.locator('#gx3-exit').getAttribute('href'),page.url()).pathname,'/'+source);
 await page.locator('#gx3-exit').click();
 await page.waitForURL('**/'+source);
 assert.equal(await button.isEnabled(),true);
 mode='b2_multifecha';await button.click();
 await page.waitForURL('**/'+multi+'?*');
 assert.equal(new URL(page.url()).searchParams.get('f3'),'1');
 assert.equal(new URL(page.url()).searchParams.get('cliente'),'qa-fixture');
 await page.waitForSelector('#gx3-screen');
 await page.locator('#gx3-exit').click();
 await page.waitForURL('**/'+source);
 mode='failed';await button.click();
 await page.waitForSelector('.gx-account-notice');
 assert.match(await page.locator('.gx-account-notice').innerText(),/reintentar/);
 assert.equal(await button.isEnabled(),true);
 assert.equal(new URL(page.url()).pathname,'/'+source);
 mode='b2_sin_estado_cobrable';await button.click();
 await page.waitForSelector('.gx-account-notice');
 assert.match(await page.locator('.gx-account-notice').innerText(),/soporte/);
 assert.equal(await button.isEnabled(),true);
 await page.evaluate(()=>sessionStorage.clear());
 mode='failed';await button.click();await page.waitForURL('**/'+monthly+'?*');
 await page.waitForSelector('#gx3-screen');
 assert.equal(await page.locator('.gx-account-arrival').isVisible(),false);
 await context.close();
 console.log(engine.name()+' '+source+' OK: CTA inmediato, doble toque, ruta mensual y B2, loader sin texto, aparición y vuelta, caída B2 sin cobro mensual, calendario no cobrable y fallback mensual verificado.');
 }
}finally{await browser.close();await new Promise(r=>server.close(r))}
