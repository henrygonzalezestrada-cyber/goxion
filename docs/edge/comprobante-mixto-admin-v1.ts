    // F3/F4: only authenticated Admin; existing canonical writer owns accreditation.
    if(["admin_consultar_comprobante_mixto","admin_aprobar_comprobante_mixto"].includes(action)){
      const cliente=String(data.cliente_id||""),reporte=String(data.reporte_id||"");
      const id=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
      if(!id.test(cliente)||!id.test(reporte))return json({ok:false,error:"Referencia de comprobante inválida."},400);
      if(action==="admin_consultar_comprobante_mixto"){
        const {data:row,error}=await sb.from("goxion_comprobantes_mensuales_envios_v1")
          .select("id,cliente_id,periodo,estado,monto_esperado_centavos,alcance_snapshot,aprobado_operation_id,resultado_aprobacion")
          .eq("id",reporte).eq("cliente_id",cliente).maybeSingle();
        if(error)throw error;
        if(!row||row.estado!=="confirmado"||!(Number(row.alcance_snapshot?.prepago_centavos)>0))
          return json({ok:false,error:"No hay un comprobante de paquete confirmado para esta referencia."},409);
        return json({ok:true,accion:action,resultado:{ok:true,reporte_id:row.id,cliente_id:row.cliente_id,periodo:row.periodo,
          monto_centavos:row.monto_esperado_centavos,alcance:row.alcance_snapshot,acreditado:!!row.aprobado_operation_id,
          resultado_aprobacion:row.resultado_aprobacion},operation_id:operationId});
      }
      const key=String(data.operation_id||""),fecha=String(data.fecha_pago||""),nota=String(data.evidencia_nota||"").trim();
      const cents=data.monto_centavos,assign=data.asignaciones??null;
      if(!id.test(key)||!/^\d{4}-\d{2}-\d{2}$/.test(fecha)||!Number.isSafeInteger(cents)||cents<1||cents>1000000000||
        nota.length<8||nota.length>190||data.confirmado!==true||
        (assign!==null&&(!Array.isArray(assign)||assign.length<1||assign.length>100)))
        return json({ok:false,error:"Revisa importe, fecha, asignaciones y confirmación del depósito."},400);
      const result=await sb.rpc("goxion_admin_aprobar_comprobante_mensual_mixto_v1",{
        p_cliente:cliente,p_reporte:reporte,p_operacion:key,p_monto_centavos:cents,p_fecha_pago:fecha,
        p_nota:nota,p_confirmado:true,p_asignaciones:assign});
      if(result.error||result.data?.ok!==true){
        const raw=String(result.error?.message||"");
        const messages:Record<string,string>={
          PREPAGO_ACTIVACION_PENDIENTE:"La activación de paquetes sigue pendiente.",
          FIN_ASIGNACIONES_INVALIDAS:"Las asignaciones no corresponden al alcance del comprobante.",
          FIN_CLAVE_REUTILIZADA:"La referencia de operación ya pertenece a otro pago.",
          COMPROBANTE_APROBACION_REQUIERE_CONCILIACION:"El estado del reporte cambió. Revisa su ficha.",
          FIN_TERMINOS_RECHAZADOS:"La cuenta requiere revisión de sus términos.",
          FIN_PAGO_NO_CONCILIADO:"El importe no coincide con la acreditación canónica."
        };
        return json({ok:false,codigo:Object.hasOwn(messages,raw)?raw:"COMPROBANTE_NO_CONCILIADO",
          error:messages[raw]||"No se confirmó la acreditación. No registres otro pago para el mismo comprobante.",operation_id:key},409);
      }
      return json({ok:true,accion:action,resultado:result.data,operation_id:key});
    }

