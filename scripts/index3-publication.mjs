// Read-only post-publish verification. No login, payments, or document issuance.
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {createHash} from 'node:crypto';
const base='https://henrygonzalezestrada-cyber.github.io/goxion/';
const files=['index.html','preview/integracion-b2/index.html','assets/css/index3.css','assets/js/index/index3-ui.js','logos/netflix.PNG','logos/disney.PNG','logos/hbo-max.PNG','logos/prime-video.PNG','logos/youtube.PNG','logos/crunchyroll.PNG','logos/vix.PNG','logos/google-one.PNG','logos/microsoft.PNG','assets/js/index/index3-documents.js','assets/js/index/index3-account-tools.js','admin.html','panel-admin/app.js','panel-admin/documents-verifier.js'];
const hash=bytes=>createHash('sha256').update(bytes).digest('hex');
const expected=new Map(files.map(path=>[path,hash(readFileSync(path))]));
const endpoint='https://hmpevcwodcgbkviarfic.supabase.co/functions/v1/documentos-cuenta';
const denied=await fetch(endpoint,{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({accion:'catalogo',datos:{}}),signal:AbortSignal.timeout(15000)});
assert.equal(denied.status,401,'server denies guest without issuing anything');
console.log('Production document endpoint: guest denied HTTP 401');
let remaining=[...files];
for(let attempt=0;attempt<40&&remaining.length;attempt++){
 const checks=await Promise.all(remaining.map(async path=>{
  try{
   const url=new URL(path,base);url.searchParams.set('release',process.env.GITHUB_SHA||'manual');url.searchParams.set('attempt',String(attempt));
   const response=await fetch(url,{cache:'no-store',signal:AbortSignal.timeout(15000)});
   if(!response.ok)return path;
   const actual=hash(Buffer.from(await response.arrayBuffer()));
   if(actual!==expected.get(path))return path;
   console.log('Published exact bytes:',path,actual);return null;
  }catch{return path}
 }));
 remaining=checks.filter(Boolean);
 if(remaining.length){console.log('Waiting for Pages:',remaining.join(', '));await new Promise(r=>setTimeout(r,10000))}
}
assert.deepEqual(remaining,[],'public files must match this release commit');console.log('Index / B2 / Admin publication verified');