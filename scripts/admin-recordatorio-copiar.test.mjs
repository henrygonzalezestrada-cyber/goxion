import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {runInNewContext} from 'node:vm';
const source=readFileSync(new URL('../panel-admin/app.js',import.meta.url),'utf8');
const start=source.indexOf('function Kc('),end=source.indexOf('var I=',start);
const render=runInNewContext(source.slice(source.indexOf('async function gxCopyDraft('),source.indexOf('import {mountDocumentVerifier'))+source.slice(start,end)+';Kc');
const draft='Hola, te comparto tu aviso de cobro.';
function setup(phone,{current=true,fail=false}={}){
 const writes=[],feedback=[],selection=[];
 const doc={
  createElement(tag){return {tag,ownerDocument:doc,isConnected:true,focus(){},scrollIntoView(){},on:{},setAttribute(k,v){this[k]=v},addEventListener(k,fn){this.on[k]=fn}}},
  createRange(){return {selectNodeContents:n=>selection.push(n.textContent)}},
  defaultView:{
   navigator:{clipboard:{writeText:async s=>{if(fail)throw Error('denied');writes.push(s)}}},
   getSelection:()=>({removeAllRanges(){},addRange(){}})
  }
 };
 const e={ownerDocument:doc,replaceChildren(...children){this.children=children}};
 render(e,{message:draft,phone},()=>current,s=>feedback.push(s));
 return {e,writes,feedback,selection,button:e.children.find(n=>n.tag==='button'),
  link:e.children.find(n=>n.tag==='a'),status:e.children.find(n=>n.role==='status')};
}
for(const phone of [undefined,'','123']){
 const f=setup(phone);
 assert.equal(f.link,undefined);
 await f.button.on.click();
 assert.deepEqual(f.writes,[draft]);
 assert.equal(f.status.textContent,'Mensaje copiado.');
 assert.deepEqual(f.feedback,[]);
}
const f=setup('525512345678');
assert.equal(f.link.href,'https://wa.me/525512345678?text='+encodeURIComponent(draft));
assert.equal(f.link.target,'_blank');
await f.button.on.click();assert.deepEqual(f.writes,[draft]);
const stale=setup('525512345678',{current:false});let prevented=false;
stale.link.on.click({preventDefault(){prevented=true}});
await stale.button.on.click();assert.equal(prevented,true);
assert.equal(stale.writes.length,0);assert.equal(stale.feedback.length,2);
const denied=setup('',{fail:true});
await denied.button.on.click();assert.deepEqual(denied.selection,[draft]);
assert.match(denied.status.textContent,/Mantén presionado el mensaje y elige Copiar/);assert.deepEqual(denied.feedback,[]);
console.log('Admin recordatorios: copiar y abrir WhatsApp verificados en seis escenarios sintéticos');
