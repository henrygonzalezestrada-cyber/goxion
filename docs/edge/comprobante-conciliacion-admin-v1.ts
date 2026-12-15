    // F0: verify the exact Discord message via the configured webhook.
    // No payment accreditation and no resend are performed here.
    if(action==="admin_confirmar_entrega_comprobante"){
      const cliente=String(data.cliente_id||""),reporte=String(data.reporte_id||""),ref=String(data.mensaje_id||"");
      const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
      if(!uuid.test(cliente)||!uuid.test(reporte)||!/^[0-9]{10,25}$/.test(ref))
        return json({ok:false,codigo:"COMPROBANTE_DATOS_INVALIDOS",error:"Revisa la referencia del mensaje recibido."},400);
      const prior=await sb.from("goxion_comprobantes_mensuales_envios_v1").select("id,estado,referencia_externa").eq("id",reporte).eq("cliente_id",cliente).maybeSingle();
      if(prior.error)throw prior.error;
      if(!prior.data)return json({ok:false,codigo:"COMPROBANTE_ENVIO_INVALIDO",error:"No se encontró el reporte."},404);
      if(!["incierto","enviando","confirmado"].includes(prior.data.estado))return json({ok:false,error:"Este reporte no requiere confirmación de entrega."},409);
      const raw=Deno.env.get("GOXION_PAGOS_WEBHOOK");
      if(!raw)return json({ok:false,error:"Canal de comprobantes no disponible."},503);
      const target=new URL(raw);
      if(target.protocol!=="https:"||!["discord.com","discordapp.com"].includes(target.hostname)||!/^\/api(?:\/v[0-9]+)?\/webhooks\/[0-9]+\/[^/]+\/?$/.test(target.pathname))
        return json({ok:false,error:"Canal de comprobantes no disponible."},503);
      target.pathname=target.pathname.replace(/\/$/,"")+"/messages/"+ref;
      target.searchParams.delete("wait");
      const external=await fetch(target,{method:"GET",redirect:"error",signal:AbortSignal.timeout(10000)}).catch(()=>null);
      const proof=external?.ok?await external.json().catch(()=>null):null;
      const description=String(proof?.embeds?.[0]?.description||"");
      if(String(proof?.id||"")!==ref||!description.split("\n").includes("Referencia: "+reporte)||!Array.isArray(proof?.attachments)||!proof.attachments.some((a:any)=>Number(a?.size)>0))
        return json({ok:false,codigo:"COMPROBANTE_NO_VERIFICADO",error:"El mensaje no acredita la recepción de este reporte. No se modificó el pago."},409);
      const result=await sb.rpc("goxion_admin_confirmar_entrega_comprobante_v1",{p_cliente:cliente,p_reporte:reporte,p_ref:ref});
      if(result.error||result.data?.ok!==true)return json({ok:false,codigo:"COMPROBANTE_NO_CONCILIADO",error:"La entrega no pudo conciliarse con el estado actual. Revisa la ficha."},409);
      return json({ok:true,accion:action,resultado:result.data,operation_id:operationId});
    }

