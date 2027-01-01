import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
const corsHeaders={"Access-Control-Allow-Origin":"*","Access-Control-Allow-Headers":"authorization, x-client-info, apikey, content-type, x-client-token","Access-Control-Allow-Methods":"GET, POST, OPTIONS"};
const SECRETOS:Record<string,string>={pedidos:"GOXION_PEDIDOS_WEBHOOK",soporte:"GOXION_SOPORTE_WEBHOOK",logins:"GOXION_LOGINS_WEBHOOK",pagos:"GOXION_PAGOS_WEBHOOK"};
function respuesta(body:Record<string,unknown>,status=200){return new Response(JSON.stringify(body),{status,headers:{...corsHeaders,"Content-Type":"application/json"}})}
// En aceptación nunca se envían datos a los canales externos.
const espejo=Deno.env.get("SUPABASE_URL")==="https://nsvybyvvdpdgbgtvydfb.supabase.co";
function interno(cat:string){
 return espejo||["pedidos","logins","soporte","pagos"].includes(cat)||(Deno.env.get("GX_ADMIN_CATEGORIAS")||"").split(",").map(s=>s.trim()).includes(cat);
}
function webhook(cat:string){if(interno(cat))return null;const s=SECRETOS[cat];return s?(Deno.env.get(s)||null):null}
function payloadSeguro(o:unknown){const p=o&&typeof o==="object"?{...(o as Record<string,unknown>)}:{};p.allowed_mentions={parse:[]};return p}
async function hashTexto(t:string){const d=await crypto.subtle.digest("SHA-256",new TextEncoder().encode(t));return Array.from(new Uint8Array(d)).map(b=>b.toString(16).padStart(2,"0")).join("")}
async function permitirPedido(req:Request,sb:any){const ip=(req.headers.get("cf-connecting-ip")||req.headers.get("x-forwarded-for")||"desconocido").split(",")[0].trim();const h=await hashTexto(ip),desde=new Date(Date.now()-15*60*1000).toISOString();const {count,error}=await sb.from("notificaciones_publicas_rate_limit").select("id",{count:"exact",head:true}).eq("ip_hash",h).eq("categoria","pedidos").gte("creado_en",desde);if(error)throw error;if((count??0)>=5)return false;const x=await sb.from("notificaciones_publicas_rate_limit").insert({ip_hash:h,categoria:"pedidos"});if(x.error)throw x.error;return true}
async function sesion(url:string,token:string,key:string){if(!token)return null;try{const r=await fetch(`${url}/functions/v1/mi-espacio`,{method:"POST",headers:{"Content-Type":"application/json","X-Client-Token":token,"Authorization":`Bearer ${key}`,apikey:key},body:"{}"});if(!r.ok)return null;const j=await r.json().catch(()=>({}));return j?.ok===true&&j?.cliente?.id?j.cliente:null}catch{return null}}
async function registrar(sb:any,cat:string,titulo:string,mensaje:string,cli:any,referencia=""){const q=await sb.from("notificaciones_admin").insert({cliente_id:cli?.id||null,cliente_nombre:cli?.nombre||null,tipo:cat,titulo,mensaje,referencia:String(referencia||(interno(cat)?"":cli?.folio)||"").slice(0,160)||null,leida:false});if(q.error)throw q.error}
// F0: integrate into notificar-goxion after session verification, only multipart pagos.
// No client-supplied amount, identity or notification content is trusted.
// F3: exact delta against notificar-goxion v8. The existing monthly path is unchanged.
// In the multipart pagos branch, call this decoder ONLY if alcance_mixto is present.
function alcanceMixto(form:FormData){
  const raw=form.get("alcance_mixto");
  if(typeof raw!=="string"||raw.length>32768)return null;
  let s:any;try{s=JSON.parse(raw)}catch{return null}
  if(!s||typeof s!=="object"||!/^\d{4}-(0[1-9]|1[0-2])-01$/.test(String(s.periodo||""))||
    !Number.isSafeInteger(s.monto_centavos)||s.monto_centavos<1||s.monto_centavos>1000000000||
    !Array.isArray(s.seleccion)||s.seleccion.length<1||s.seleccion.length>100||
    s.seleccion.some((a:any)=>!a||!["mensual","prepago"].includes(a.origen_tipo)||
      !/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(String(a.origen_id||""))))return null;
  return {periodo:s.periodo,monto_centavos:s.monto_centavos,seleccion:s.seleccion.map((a:any)=>({origen_tipo:a.origen_tipo,origen_id:a.origen_id}))};
}

async function enviarComprobanteMensual(sb:any,cli:any,file:FormDataEntryValue|null,url:string,scope:any=null){
  if(!(file instanceof File)||!file.size)return respuesta({ok:false,codigo:"COMPROBANTE_ARCHIVO_INVALIDO",error:"Selecciona un comprobante válido."},400);
  const privado=(interno("pagos")||Deno.env.get("GOXION_COMPROBANTE_PRIVADO")==="1");
  if(privado&&file.size>10485760)return respuesta({ok:false,error:"Máximo 10 MB."},400);
  const bytes=await file.arrayBuffer();
  const header=new Uint8Array(bytes,0,Math.min(16,bytes.byteLength));
  const starts=(...a:number[])=>a.every((v,i)=>header[i]===v);
  const mime=starts(255,216,255)?"image/jpeg":starts(137,80,78,71,13,10,26,10)?"image/png":
    starts(82,73,70,70)&&String.fromCharCode(...header.slice(8,12))==="WEBP"?"image/webp":
    starts(37,80,68,70,45)?"application/pdf":"";
  if(privado&&!mime)return respuesta({ok:false,error:"Selecciona JPG, PNG, WebP o PDF."},400);
  const hash=Array.from(new Uint8Array(await crypto.subtle.digest("SHA-256",bytes))).map(b=>b.toString(16).padStart(2,"0")).join("");
  const ini=scope?await sb.rpc("goxion_comprobante_mensual_iniciar_mixto_v1",{p_cliente:cli.id,p_hash:hash,p_periodo:scope.periodo,p_seleccion:scope.seleccion,p_monto_centavos:scope.monto_centavos}):await sb.rpc("goxion_comprobante_mensual_iniciar_v1",{p_cliente:cli.id,p_hash:hash});
  if(ini.error)return respuesta({ok:false,codigo:ini.error.message,error:"No fue posible confirmar el saldo del comprobante."},409);
  const x=ini.data;
  if(x?.ok!==true)return respuesta({ok:false,codigo:x?.codigo||"COMPROBANTE_NO_CONFIRMADO",error:"El comprobante requiere conciliación. No lo envíes nuevamente.",reporte_id:x?.id},409);
  if(x.repetido===true)return respuesta({ok:true,repetido:true,reporte_id:x.id});
  const resolver=async(estado:string,ref:string|null,codigo:string|null)=>sb.rpc("goxion_comprobante_mensual_resolver_v1",{p_cliente:cli.id,p_id:x.id,p_estado:estado,p_ref:ref,p_codigo:codigo});
  if(privado){
    const path=cli.id+"/"+x.id+"/"+hash;
    try{
      const put=await sb.storage.from("goxion-mensual-privado").upload(path,bytes,{contentType:mime,upsert:false,cacheControl:"0"});
      if(put.error){
        if([400,413,415,422].includes(Number(put.error.statusCode))){
          await resolver("rechazado",null,"ARCHIVO_RECHAZADO");
          return respuesta({ok:false,error:"Archivo rechazado. Verifica el formato y vuelve a intentar."},422);
        }
        throw put.error;
      }
      const fin=await resolver("confirmado","privado:"+x.id,null);
      if(fin.data?.ok!==true)throw Error("No confirmado");
      return respuesta({ok:true,reporte_id:x.id});
    }catch{
      await resolver("incierto",null,"PRIVADO_POR_VERIFICAR");
      return respuesta({ok:false,codigo:"COMPROBANTE_ENTREGA_POR_CONCILIAR",reporte_id:x.id,error:"El equipo debe verificar la recepción. Conserva tu referencia."},503);
    }
  }
  const fd=new FormData();
  const nombre="comprobante-"+file.name.replace(/[^a-zA-Z0-9._-]/g,"_").slice(-80);
  fd.append("file",file,nombre);
  fd.append("payload_json",JSON.stringify(payloadSeguro({embeds:[{
    title:"Comprobante recibido desde GOXION",
    description:"Cliente: "+String(cli.nombre||"").slice(0,200)+"\nFolio: "+String(cli.folio||"").slice(0,100)+"\nPeriodo: "+x.periodo+"\nImporte esperado: $"+(x.monto_centavos/100).toFixed(2)+" MXN\nReferencia: "+x.id,
    color:65437,image:{url:"attachment://"+nombre}
  }]})));
  try{
    const target=new URL(url);target.searchParams.set("wait","true");
    const r=await fetch(target,{method:"POST",body:fd,signal:AbortSignal.timeout(20000)});
    if(!r.ok){
      const definitivo=r.status>=400&&r.status<500&&r.status!==408;
      await resolver(definitivo?"rechazado":"incierto",null,"DISCORD_HTTP_"+r.status);
      return respuesta({ok:false,codigo:definitivo?"COMPROBANTE_ENVIO_RECHAZADO":"COMPROBANTE_ENTREGA_POR_CONCILIAR",error:definitivo?"El archivo no fue aceptado; puedes reintentar.":"La entrega requiere conciliación.",reporte_id:x.id},definitivo?422:503);
    }
    const delivered=await r.json().catch(()=>null);
    if(!/^[0-9]{10,25}$/.test(String(delivered?.id||""))){
      await resolver("incierto",null,"DISCORD_SIN_CONFIRMACION");
      return respuesta({ok:false,codigo:"COMPROBANTE_ENTREGA_POR_CONCILIAR",reporte_id:x.id},503);
    }
    const fin=await resolver("confirmado",String(delivered.id),null);
    if(fin.error||fin.data?.ok!==true){
      await resolver("incierto",null,"CONFIRMACION_INTERNA_PENDIENTE");
      return respuesta({ok:false,codigo:"COMPROBANTE_ENTREGA_POR_CONCILIAR",reporte_id:x.id},503);
    }
    return respuesta({ok:true,reporte_id:x.id});
  }catch(_){
    await resolver("incierto",null,"ENTREGA_SIN_CONFIRMACION");
    return respuesta({ok:false,codigo:"COMPROBANTE_ENTREGA_POR_CONCILIAR",reporte_id:x.id},503);
  }
}

async function soportePrivado(sb:any,cli:any,form:FormData){
 const file=form.get("file");
 if(!(file instanceof File)||!file.size||file.size>10485760)return respuesta({ok:false,error:"Adjunta una imagen o PDF de hasta 10 MB."},400);
 const bytes=await file.arrayBuffer();
  const header=new Uint8Array(bytes,0,Math.min(16,bytes.byteLength));
  const starts=(...a:number[])=>a.every((v,i)=>header[i]===v);
  const mime=starts(255,216,255)?"image/jpeg":starts(137,80,78,71,13,10,26,10)?"image/png":
    starts(82,73,70,70)&&String.fromCharCode(...header.slice(8,12))==="WEBP"?"image/webp":
    starts(37,80,68,70,45)?"application/pdf":"";

 if(!mime)return respuesta({ok:false,error:"Selecciona JPG, PNG, WebP o PDF."},400);
 const recent=await sb.from("notificaciones_admin").select("id",{count:"exact",head:true}).eq("cliente_id",cli.id).eq("tipo","soporte").like("referencia","adjunto:%").gte("created_at",new Date(Date.now()-900000).toISOString());
 if(recent.error)throw recent.error;
 if(recent.count>=5)return respuesta({ok:false,error:"Intenta nuevamente en unos minutos."},429);
 const id=crypto.randomUUID(),path=cli.id+"/"+id;
 const bucket=sb.storage.from("goxion-soporte-privado");
 const result=await bucket.upload(path,bytes,{contentType:mime,upsert:false,cacheControl:"0"});
 if(result.error)return respuesta({ok:false,error:"No se pudo guardar el archivo."},503);
 let mensaje=String(form.get("mensaje")||"");
 try{mensaje=String(JSON.parse(String(form.get("payload_json")))?.embeds?.[0]?.description||mensaje)}catch{}
 const aviso=await sb.from("notificaciones_admin").insert({id,cliente_id:cli.id,cliente_nombre:cli.nombre||null,tipo:"soporte",titulo:"Archivo de soporte",mensaje:mensaje.trim().slice(0,2000)||"Revisa el adjunto.",referencia:"adjunto:"+id,leida:false});
 if(aviso.error){await bucket.remove([path]);throw aviso.error}
 return respuesta({ok:true,referencia:"adjunto:"+id});
}
Deno.serve(async(req)=>{if(req.method==="OPTIONS")return new Response("ok",{headers:corsHeaders});if(req.method==="GET")return respuesta({ok:true,configurados:Object.fromEntries(Object.entries(SECRETOS).map(([c,s])=>[c,interno(c)||Boolean(Deno.env.get(s))]))});if(req.method!=="POST")return respuesta({ok:false,error:"Método no permitido"},405);try{const u=Deno.env.get("SUPABASE_URL"),k=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");if(!u||!k)throw new Error("Configuración interna incompleta");const sb=createClient(u,k,{auth:{persistSession:false,autoRefreshToken:false}});const ct=req.headers.get("content-type")||"";
if(ct.includes("multipart/form-data")){const form=await req.formData();const cat=String(form.get("categoria")||"pagos");if(!Object.hasOwn(SECRETOS,cat)||cat==="pedidos")return respuesta({ok:false,error:"Categoría inválida"},400);const token=req.headers.get("X-Client-Token")||"";const cli=await sesion(u,token,k);if(!cli)return respuesta({ok:false,error:"Sesión de cliente inválida o expirada"},401);if(interno(cat)&&cat==="soporte")return await soportePrivado(sb,cli,form);if(interno(cat)&&cat!=="pagos")return respuesta({ok:false,error:"Los adjuntos de soporte aún requieren el canal anterior. Envía la consulta sin archivo."},409);
const url=webhook(cat)||"";if(!url&&!(cat==="pagos"&&(interno("pagos")||Deno.env.get("GOXION_COMPROBANTE_PRIVADO")==="1")))return respuesta({ok:false,error:`Webhook ${cat} no configurado`},503);if(cat==="pagos"){if(form.has("alcance_mixto")){const scope=alcanceMixto(form);if(!scope)return respuesta({ok:false,codigo:"COMPROBANTE_ALCANCE_INVALIDO",error:"Revisa los conceptos del pago."},400);return await enviarComprobanteMensual(sb,cli,form.get("file"),url,scope)}return await enviarComprobanteMensual(sb,cli,form.get("file"),url);}const outbound=new FormData();const file=form.get("file"),raw=form.get("payload_json");if(file instanceof File)outbound.append("file",file,file.name);let payload:Record<string,unknown>={};if(raw){try{payload=JSON.parse(String(raw))}catch{}}outbound.append("payload_json",JSON.stringify(payloadSeguro(payload)));const r=await fetch(url,{method:"POST",body:outbound});if(!r.ok)throw new Error(`Discord HTTP ${r.status}`);const emb=(payload as any)?.embeds?.[0]||{};await registrar(sb,cat,String(emb.title||"Comprobante recibido"),String(emb.description||"El cliente realizó una acción."),cli);return respuesta({ok:true});}
const body=await req.json();const cat=String(body?.categoria||"");if(!Object.hasOwn(SECRETOS,cat))return respuesta({ok:false,error:"Categoría inválida"},400);let cli=null;const token=req.headers.get("X-Client-Token")||String(body?.session_token||"");if(cat==="pedidos"){
  if(token){
    cli=await sesion(u,token,k);
    if(!cli)return respuesta({ok:false,error:"Sesión de cliente inválida o expirada"},401);
    if(cli?.id){
      const guard=await sb.rpc("goxion_legal_estado_acceso",{p_cliente_id:String(cli.id)});
      if(guard.error)throw guard.error;
      if(guard.data?.bloquea_operaciones===true)return respuesta({ok:false,codigo:"TERMINOS_RECHAZADOS",
        error:"No puedes solicitar nuevos servicios hasta aceptar los términos vigentes."},409);
    }
  }
  if(!(await permitirPedido(req,sb)))return respuesta({ok:false,error:"Demasiadas solicitudes. Intenta nuevamente en unos minutos."},429);
}else{cli=await sesion(u,token,k);if(!cli)return respuesta({ok:false,error:"Sesión de cliente inválida o expirada"},401)}const titulo=String(body?.titulo||"GOXION").slice(0,150),mensaje=String(body?.mensaje||"").slice(0,3000),referencia=String(body?.referencia||"").slice(0,160),colorHex=String(body?.colorHex||"00f2fe").replace("#","").slice(0,6),color=parseInt(colorHex,16)||62078;if(cat==="pedidos"){
  if(!referencia.trim()||String(body?.referencia||"").length>160||!mensaje.trim()||String(body?.mensaje||"").length>3000)
    return respuesta({ok:false,error:"Verifica la referencia y la extensión del pedido."},400);
  const saved=await sb.rpc("goxion_recibir_pedido_v1",{ref:referencia,cliente:cli?.id??null,nombre:cli?.nombre??null,titulo,detalle:mensaje});
  if(saved.error)throw saved.error;
  if(saved.data===false)return respuesta({ok:true,duplicate:true,referencia});
  if(saved.data!==true)throw new Error("Pedido no confirmado");
  if(interno(cat)){
    const result=await sb.from("goxion_pedidos_v1").update({entrega:"enviada"}).eq("referencia",referencia);
    if(result.error)console.warn("Pedido registrado en Admin con transporte pendiente");
    return respuesta({ok:true,referencia,canal:"admin"});
  }
  // Solo el primer intento genera aviso externo. No deshacer la recepción por un fallo de transporte.
  let sent=false;
  try{
    const target=webhook(cat);
    if(target){
      const data=payloadSeguro({embeds:[{title:titulo,description:mensaje,color,timestamp:new Date().toISOString(),footer:{text:"GOXION System"}}]});
      sent=(await fetch(target,{method:"POST",headers:{"Content-Type":"application/json"},body:JSON.stringify(data),signal:AbortSignal.timeout(3500)})).ok;
    }
  }catch{sent=false}
  try{
    const tracked=await sb.from("goxion_pedidos_v1").update({entrega:sent?"enviada":"fallida"}).eq("referencia",referencia);
    if(tracked.error)console.warn("Pedido guardado sin confirmar transporte");
  }catch{console.warn("Transporte sin confirmar")}
  return respuesta({ok:true,referencia});
}
if(cat==="logins"&&/nuevo inicio de sesi[oó]n/i.test(titulo))return respuesta({ok:true,canal:"admin"});
if(interno(cat)){
 await registrar(sb,cat,titulo,mensaje,cli,referencia);
 return respuesta({ok:true,referencia:referencia||null,canal:"admin"});
}
const url=webhook(cat);if(!url)return respuesta({ok:false,error:`Webhook ${cat} no configurado`},503);const payload=payloadSeguro({embeds:[{title:titulo,description:mensaje,color,timestamp:new Date().toISOString(),footer:{text:"GOXION System"}}]});const r=await fetch(url,{method:"POST",headers:{"Content-Type":"application/json"},body:JSON.stringify(payload)});if(!r.ok)throw new Error(`Discord HTTP ${r.status}`);await registrar(sb,cat,titulo,mensaje,cli,referencia);return respuesta({ok:true,referencia:referencia||null});}catch(e){console.error(e);return respuesta({ok:false,error:"No fue posible enviar la notificación"},500)}});