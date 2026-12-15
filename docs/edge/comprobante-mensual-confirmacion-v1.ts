// F0: integrate into notificar-goxion after session verification, only multipart pagos.
// No client-supplied amount, identity or notification content is trusted.
async function enviarComprobanteMensual(sb:any,cli:any,file:FormDataEntryValue|null,url:string){
  if(!(file instanceof File)||!file.size)return respuesta({ok:false,codigo:"COMPROBANTE_ARCHIVO_INVALIDO",error:"Selecciona un comprobante válido."},400);
  const bytes=await file.arrayBuffer();
  const hash=Array.from(new Uint8Array(await crypto.subtle.digest("SHA-256",bytes))).map(b=>b.toString(16).padStart(2,"0")).join("");
  const ini=await sb.rpc("goxion_comprobante_mensual_iniciar_v1",{p_cliente:cli.id,p_hash:hash});
  if(ini.error)return respuesta({ok:false,codigo:ini.error.message,error:"No fue posible confirmar el saldo del comprobante."},409);
  const x=ini.data;
  if(x?.ok!==true)return respuesta({ok:false,codigo:x?.codigo||"COMPROBANTE_NO_CONFIRMADO",error:"El comprobante requiere conciliación. No lo envíes nuevamente.",reporte_id:x?.id},409);
  if(x.repetido===true)return respuesta({ok:true,repetido:true,reporte_id:x.id});
  const resolver=async(estado:string,ref:string|null,codigo:string|null)=>sb.rpc("goxion_comprobante_mensual_resolver_v1",{p_cliente:cli.id,p_id:x.id,p_estado:estado,p_ref:ref,p_codigo:codigo});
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
