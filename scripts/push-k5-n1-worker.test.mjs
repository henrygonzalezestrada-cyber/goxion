import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import vm from 'node:vm';
const read=name=>readFileSync(new URL('../'+name,import.meta.url),'utf8');
const base='https://henrygonzalezestrada-cyber.github.io/goxion/';
function fixture(entry) {
 const listeners={},shown=[],opened=[],focused=[],navigated=[];
 const wrong={url:base+'index.html',navigate:async url=>navigated.push(url),focus:async()=>focused.push('wrong')};
 const tabs=[wrong];
 const self={location:{href:base+entry},registration:{showNotification:async(title,options)=>shown.push({title,options})},
  clients:{claim:async()=>{},matchAll:async()=>tabs,openWindow:async url=>opened.push(url)},skipWaiting:async()=>{},
  addEventListener:(name,fn)=>{listeners[name]=fn}};
 const ctx=vm.createContext({self,URL,Error,importScripts:path=>{assert.equal(path,'./goxion-push-worker.js');vm.runInContext(read('goxion-push-worker.js'),ctx)}});
 vm.runInContext(read(entry),ctx);
 const event=async(name,props={})=>{let waiting;listeners[name]({...props,waitUntil:p=>waiting=p});await waiting};
 return {listeners,shown,opened,focused,navigated,tabs,event};
}
test('official and pilot retain separate install IDs and scopes; neither intercepts private pages',()=>{
 const official=JSON.parse(read('goxion-push.webmanifest')),pilot=JSON.parse(read('goxion-push-pilot.webmanifest'));
 assert.deepEqual([official.id,official.scope,official.start_url],Array(3).fill('./ayuda.html'));
 assert.equal(official.name,'GOXION');assert.equal(official.short_name,'GOXION');
 assert.notEqual(pilot.id,official.id);assert.equal(pilot.name,'GOXION · Piloto');
 assert(read('ayuda.html').includes('goxion-push.webmanifest'));
 assert.equal((read('ayuda.html').match(/24-push-piloto\.js/g)||[]).length,1);
 assert.deepEqual(official.icons.map(x=>x.sizes),['192x192','512x512']);
 for(const name of ['goxion-push-sw.js','goxion-push-pilot-sw.js'])assert(!('fetch' in fixture(name).listeners));
});
test('lock screen text and notification click cannot be overridden; exact official or pilot route',async()=>{
 for(const [worker,route] of [['goxion-push-sw.js','ayuda.html'],['goxion-push-pilot-sw.js','ayuda-espejo-feed-v2.html']]){
  const f=fixture(worker);
  await f.event('push',{data:{json:()=>({title:'private balance',body:'private value',tag:'bad',url:'https://evil.invalid/'})}});
  assert.equal(f.shown[0].title,'GOXION · Tienes un aviso');
  assert.equal(f.shown[0].options.body,'Abre Mi Espacio para consultar la información.');
  assert.equal(f.shown[0].options.tag,'gx-push-notice');
  let closed=0;
  await f.event('notificationclick',{notification:{close:()=>closed++,data:{url:'https://evil.invalid/'}}});
  assert.equal(closed,1);assert.deepEqual(f.opened,[base+route+'?push=1']);
  f.tabs.push({url:base+route+'?foo=1',navigate:async url=>f.navigated.push(url),focus:async()=>f.focused.push('right')});
  await f.event('notificationclick',{notification:{close:()=>{}}});
  assert.deepEqual(f.navigated,[base+route+'?push=1']);assert.deepEqual(f.focused,['right']);
 }
});
