import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import { renderDocument } from "./pdf.mjs";
const cors={
 "Access-Control-Allow-Origin":"*",
 "Access-Control-Allow-Headers":"authorization, x-client-info, apikey, content-type, x-client-token, x-admin-token",
 "Access-Control-Allow-Methods":"POST, OPTIONS",
 "Cache-Control":"no-store",
 "X-Content-Type-Options":"nosniff"
};
const res=(data:Record<string,unknown>,status=200)=>new Response(JSON.stringify(data),{status,headers:{...cors,"Content-Type":"application/json"}});
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
function b64(s:string){return Uint8Array.from(atob(s.replace(/-/g,"+").replace(/_/g,"/").padEnd(Math.ceil(s.length/4)*4,"=")),c=>c.charCodeAt(0))}
async function auth(token:string,secret:string,role:string){
 if(!secret||token.length>8192||!/^[-\w]+\.[-\w]+$/.test(token))return null;
 try{
   const [body,signature]=token.split(".");
   const key=await crypto.subtle.importKey("raw",new TextEncoder().encode(secret),{name:"HMAC",hash:"SHA-256"},false,["verify"]);
   if(!await crypto.subtle.verify("HMAC",key,b64(signature),new TextEncoder().encode(body)))return null;
   const p=JSON.parse(new TextDecoder().decode(b64(body)));
   if(p?.role!==role||!Number.isFinite(Number(p.exp))||Number(p.exp)<=Date.now()/1000)return null;
   if(role==="goxion_client"&&!uuid.test(p.cliente_id||""))return null;
   return p;
 }catch{return null}
}
Deno.serve(async(req:Request)=>{
 if(req.method==="OPTIONS")return new Response(null,{status:204,headers:cors});
 if(req.method!=="POST")return res({ok:false,error:"Método no permitido"},405);
 try{
   const url=Deno.env.get("SUPABASE_URL")||"",key=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")||"";
   if(!url||!key) return res({ok:false,error:"Servicio no disponible"},503);
   const admin=await auth(req.headers.get("X-Admin-Token")||"",Deno.env.get("ADMIN_SESSION_SECRET")||"","goxion_admin");
   const client=await auth(req.headers.get("X-Client-Token")||"",key,"goxion_client");
   if(!admin&&!client)return res({ok:false,error:"Sesión inválida o expirada"},401);
   if(Number(req.headers.get("content-length")||0)>1500000)return res({ok:false,error:"Archivo demasiado grande"},413);
   const raw=await req.text();if(raw.length>1500000)return res({ok:false,error:"Archivo demasiado grande"},413);
   let body;try{body=JSON.parse(raw)}catch{return res({ok:false,error:"Solicitud inválida"},400)}
   const action=body?.accion,d=body?.datos;
   const sb=createClient(url,key,{auth:{persistSession:false,autoRefreshToken:false}});
   if(action==="verificar"){
     if(!admin)return res({ok:false,error:"Se requiere una sesión administrativa"},403);
     if(typeof d?.pdf_base64!=="string"||d.pdf_base64.length>1400000||!/^[A-Za-z0-9+/=]+$/.test(d.pdf_base64))return res({ok:false,error:"PDF inválido"},400);
     let bytes;try{bytes=b64(d.pdf_base64)}catch{return res({ok:false,error:"PDF inválido"},400)}
     if(bytes.length<100||bytes.length>1000000||new TextDecoder().decode(bytes.slice(0,5))!=="%PDF-")return res({ok:true,valido:false});
     const digest=Array.from(new Uint8Array(await crypto.subtle.digest("SHA-256",bytes)),n=>n.toString(16).padStart(2,"0")).join("");
     const {data,error}=await sb.rpc("goxion_documentos_verificar_v1",{p_sha256:digest});
     if(error)throw error;
     return res({ok:true,...data});
   }
   if(!client)return res({ok:false,error:"Se requiere una sesión de cliente"},403);
   // Identity is taken exclusively from the signed session, never from the request.
   const cid=client.cliente_id;
   if(action==="catalogo"){
     const {data,error}=await sb.rpc("goxion_documentos_catalogo_v1",{p_cliente:cid});
     if(error)throw error;
     return res({ok:true,cliente_id:cid,...data});
   }
   if(action!=="emitir"||!["receipt","statement"].includes(d?.tipo)||typeof d?.ref!=="string"||d.ref.length>100)return res({ok:false,error:"Solicitud inválida"},400);
   const {data:doc,error}=await sb.rpc("goxion_documentos_preparar_v1",{p_cliente:cid,p_tipo:d.tipo,p_ref:d.ref});
   if(error||!doc?.id)return res({ok:false,error:"Documento no disponible para esta cuenta"},422);
   if(doc.pdf_base64)return res({ok:true,cliente_id:cid,id:doc.id,pdf_base64:doc.pdf_base64.replace(/\s/g,"")});
   const pdf=renderDocument(doc);
   const {data:issued,error:finalError}=await sb.rpc("goxion_documentos_finalizar_v1",{p_cliente:cid,p_id:doc.id,p_pdf_base64:btoa(pdf)});
   if(finalError||!issued?.pdf_base64)throw Error("No se pudo registrar");
   return res({ok:true,cliente_id:cid,id:issued.id,pdf_base64:issued.pdf_base64.replace(/\s/g,"")});
 }catch{return res({ok:false,error:"No se pudo consultar el servicio de documentos. Intenta otra vez."},503)}
});
