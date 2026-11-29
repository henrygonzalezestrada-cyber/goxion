import { actualizarDivisas } from "./finanzas-divisas.mjs";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2.116.0";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-admin-token, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

function json(body: Record<string, unknown>, status = 200, extra: Record<string, string> = {}) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...cors, "Content-Type": "application/json", "Cache-Control": "no-store", ...extra },
  });
}

function decodePart(value: string) {
  const base64 = value.replace(/-/g, "+").replace(/_/g, "/").padEnd(Math.ceil(value.length / 4) * 4, "=");
  const binary = atob(base64);
  return Uint8Array.from(binary, (c) => c.charCodeAt(0));
}

async function validAdmin(req: Request, secret: string) {
  const token = (req.headers.get("X-Admin-Token") || "").trim();
  const parts = token.split(".");
  if (parts.length !== 2) return { ok: false, token: "" };

  const key = await crypto.subtle.importKey(
    "raw",
    new TextEncoder().encode(secret),
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["verify"],
  );

  const verified = await crypto.subtle.verify(
    "HMAC",
    key,
    decodePart(parts[1]),
    new TextEncoder().encode(parts[0]),
  );
  if (!verified) return { ok: false, token: "" };

  try {
    const payload = JSON.parse(new TextDecoder().decode(decodePart(parts[0])));
    const now = Math.floor(Date.now() / 1000);
    return {
      ok: payload?.role === "goxion_admin" && Number(payload?.exp || 0) > now,
      token,
    };
  } catch {
    return { ok: false, token: "" };
  }
}

async function readJson(response: Response) {
  const text = await response.text();
  let body: any = {};
  try { body = text ? JSON.parse(text) : {}; } catch {}
  return { text, body };
}

async function callFunction(
  url: string,
  name: string,
  action: string,
  data: Record<string, unknown>,
  adminToken: string,
) {
  const response = await fetch(`${url}/functions/v1/${name}`, {
    method: "POST",
    headers: {
      "Content-Type": "application/json",
      "X-Admin-Token": adminToken,
    },
    body: JSON.stringify({ accion: action, datos: data }),
  });
  const parsed = await readJson(response);
  return { response, ...parsed };
}

async function financialState(sb: any, clienteId: string) {
  if (!clienteId) return { data: null, error: null };
  return sb.rpc("goxion_estado_financiero", { p_cliente_id: clienteId });
}

function month(value: unknown) {
  const raw = String(value || "").trim();
  const m = raw.match(/^(\d{4})-(0[1-9]|1[0-2])(?:-\d{2})?$/);
  return m ? `${m[1]}-${m[2]}-01` : null;
}

function todayMx() {
  return new Intl.DateTimeFormat("en-CA", {
    timeZone: "America/Mexico_City",
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
  }).format(new Date());
}

function parseDateOnly(value: unknown) {
  const raw=String(value||"").trim();
  return /^\d{4}-\d{2}-\d{2}$/.test(raw) ? raw : null;
}

function addDays(dateText: string, days: number) {
  const d=new Date(dateText+"T12:00:00Z");
  d.setUTCDate(d.getUTCDate()+days);
  return d.toISOString().slice(0,10);
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return json({ ok: false, error: "Método no permitido" }, 405);

  const operationId = crypto.randomUUID();

  try {
    const url = Deno.env.get("SUPABASE_URL");
    const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
    const adminSecret = Deno.env.get("ADMIN_SESSION_SECRET");
    if (!url || !serviceKey || !adminSecret)
      throw new Error("Configuración interna incompleta");
    const sb = createClient(url, serviceKey, {
      auth: { persistSession: false, autoRefreshToken: false }
    });

    const auth = await validAdmin(req, adminSecret);
    if (!auth.ok) {
      return json({ ok: false, error: "Sesión administrativa inválida o expirada", operation_id: operationId }, 401);
    }

    const payload = await req.json().catch(() => ({}));
    const action = String(payload?.accion || "").trim();
    const data = payload?.datos && typeof payload.datos === "object" ? payload.datos : {};
    // No nuevas renovaciones tras rechazo. Sí se pueden conciliar comprobantes
    // existentes ANTES del rechazo y repetir una operación ya confirmada.
    if(["aprobar_pago","registrar_pago_parcial"].includes(action)&&data?.cliente_id){
      const target=String(data.cliente_id);
      const legal=await sb.rpc("goxion_legal_estado_acceso",{p_cliente_id:target});
      if(legal.error)throw legal.error;
      if(legal.data?.bloquea_operaciones===true){
        const latest=await sb.from("goxion_legal_decisiones")
          .select("decision,registrado_en").eq("cliente_id",target).eq("version","2.0")
          .order("secuencia",{ascending:false}).limit(1).maybeSingle();
        if(latest.error)throw latest.error;
        const rejectedAt=latest.data?.decision==="rechazado"?Date.parse(latest.data.registrado_en):NaN;
        let previouslyPending=false;
        if(action==="aprobar_pago"){
          const [c,prior]=await Promise.all([
            sb.from("clientes").select("pago_en_revision,pago_revision_updated_at")
              .eq("id",target).single(),
            sb.from("goxion_aprobaciones_pago_operaciones").select("operation_id")
              .eq("cliente_id",target).eq("operation_id",String(data?.clave_idempotencia||operationId))
              .maybeSingle()
          ]);
          if(c.error||prior.error)throw c.error||prior.error;
          previouslyPending=Boolean(prior.data) ||
            (c.data?.pago_en_revision===true&&Number.isFinite(rejectedAt)&&
             Date.parse(c.data?.pago_revision_updated_at||"")<=rejectedAt);
        }
        if(action==="b2_aprobar_comprobante"){
          const proof=await sb.from("goxion_b2_comprobantes")
            .select("estado,creado_en,aprobado_operation_id")
            .eq("cliente_id",target).eq("id",String(data?.reporte_id||"")).maybeSingle();
          if(proof.error)throw proof.error;
          previouslyPending=Boolean(proof.data)&&(
            proof.data?.aprobado_operation_id===String(data?.clave_idempotencia||"") ||
            (proof.data?.estado==="reportado"&&Number.isFinite(rejectedAt)&&
             Date.parse(proof.data.creado_en)<=rejectedAt)
          );
        }
        if(!previouslyPending)
          return json({ok:false,codigo:"TERMINOS_RECHAZADOS",
            error:"No es posible iniciar una renovación o un pago nuevo tras rechazar los términos. Solo se concilian evidencias anteriores al rechazo."},409);
      }
    }

    // Solo piloto: impedir nuevos contratos/beneficios aun desde rutas de Admin.
    // Conciliaciones, revisión de pagos y bajas NO están bloqueadas.
    if(["promocion_adquirir","promocion_asignar","beneficio_crear","pactar_fecha_pago"].includes(action)){
      let target=String(data?.cliente_id||"");
      if(action==="promocion_asignar"&&data?.cliente_servicio_id){
        const own=await sb.from("cliente_servicios").select("cliente_id")
          .eq("id",String(data.cliente_servicio_id)).maybeSingle();
        if(own.error)throw own.error;
        target=String(own.data?.cliente_id||"");
      }
      if(Boolean(target)){
        const guard=await sb.rpc("goxion_legal_estado_acceso",{p_cliente_id:target});
        if(guard.error)throw guard.error;
        if(guard.data?.bloquea_operaciones===true)
          return json({ok:false,codigo:"TERMINOS_RECHAZADOS",
            error:"Cliente Prueba rechazó los términos. No se permiten contratos, renovaciones ni beneficios nuevos."},409);
      }
    }

    // El cliente ya se creó arriba para validar la sesión privada de QA.

    // B2: imputación exclusivamente SOMBRA de un pago YA APROBADO.
    // No modifica pagos, parciales, saldos, cobertura, mora ni lealtad.
    // Autorización por X-Admin-Token al principio del gateway.
    // B2: validar todo el calendario del cliente ANTES de materializar
    // obligaciones de prueba. La escritura requiere confirmación administrativa
    // explícita y nunca genera deuda/pago/cupón real.
    if (action === "preparar_obligaciones_sombra") {
      const clienteId=String(data?.cliente_id||"").trim();
      const periodo=String(data?.periodo||"").trim();
      const confirmar=data?.confirmar_materializacion===true;
      const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;
      if(!uuid.test(clienteId)||!/^\d{4}-(0[1-9]|1[0-2])-01$/.test(periodo)){
        return json({ok:false,error:"Cliente y primer día del período requeridos",
          codigo:"CALENDARIO_NO_VALIDADO",cobrable:false},400);
      }
      const prepared=await sb.rpc("goxion_preparar_obligaciones_calendario_sombra",{
        p_cliente_id:clienteId,p_periodo:periodo,p_solo_validar:!confirmar
      });
      if(prepared.error)return json({ok:false,error:prepared.error.message,
        codigo:"CALENDARIO_NO_VALIDADO",cobrable:false},409);
      return json({ok:true,accion:action,resultado:prepared.data,
        modo:"obligaciones_sombra_no_cobrables",acreditada_oficial:false,
        cobrable:false,operation_id:operationId});
    }

    // B2: confirmar asignación EN SOMBRA, nunca acreditar en cuenta oficial.
    // Solo sesión administrativa, nunca X-Client-Token.
    if (action === "confirmar_imputacion_sombra") {
      const imputacionId=String(data?.imputacion_id||"").trim();
      const clave=String(data?.clave_confirmacion||"").trim();
      const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;
      if(!uuid.test(imputacionId)||!uuid.test(clave)){
        return json({ok:false,error:"Imputación y clave válidas requeridas",
          codigo:"IMPUTACION_NO_VALIDADA",acreditada_oficial:false},400);
      }
      const result=await sb.rpc("goxion_confirmar_imputacion_sombra",{
        p_imputacion_id:imputacionId,p_clave_confirmacion:clave
      });
      if(result.error)return json({ok:false,
        error:result.error.message||"No se pudo confirmar la imputación",
        codigo:"IMPUTACION_NO_VALIDADA",acreditada_oficial:false},409);
      return json({ok:true,accion:action,
        contrato:"goxion-b2-shadow-v2",resultado:result.data,
        modo:"asignacion_sombra_sin_cobro",acreditada_oficial:false,
        cobrable:false,operation_id:clave});
    }
    if (action === "resumen_obligacion_sombra") {
      const obligacionId=String(data?.obligacion_id||"").trim();
      const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;
      if(!uuid.test(obligacionId)){
        return json({ok:false,error:"Obligación inválida",acreditada_oficial:false},400);
      }
      const result=await sb.rpc("goxion_resumen_imputacion_sombra",{
        p_obligacion_id:obligacionId
      });
      if(result.error)return json({ok:false,error:result.error.message||"Error de conciliación",
        acreditada_oficial:false},409);
      return json({ok:true,accion:action,resultado:result.data,
        modo:"informativo_no_cobrable",acreditada_oficial:false,cobrable:false});
    }

    if (action === "preparar_imputacion_sombra") {
      const obligacionId=String(data?.obligacion_id||"").trim();
      const pagoId=String(data?.pago_id||"").trim();
      const clave=String(data?.clave_idempotencia||"").trim();
      const monto=Number(data?.monto_centavos);
      const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;
      if(!uuid.test(obligacionId)||!uuid.test(pagoId)||!uuid.test(clave)||
        !Number.isSafeInteger(monto)||monto<=0||monto>1_000_000_000){
        return json({ok:false,error:"Se requiere obligación, pago aprobado, importe en centavos y clave válida",
          operation_id:operationId},400);
      }
      const result=await sb.rpc("goxion_preparar_imputacion_sombra",{
        p_obligacion_id:obligacionId,p_pago_id:pagoId,
        p_monto_centavos:monto,p_clave_idempotencia:clave
      });
      if(result.error){
        return json({ok:false,
          error:result.error.message||"No se pudo preparar la imputación",
          codigo:"IMPUTACION_NO_VALIDADA",operation_id:clave,
          acreditada:false},409);
      }
      return json({ok:true,accion:action,operation_id:clave,
        contrato:"goxion-b2-shadow-v1",resultado:result.data,
        modo:"propuesta_sin_acreditacion",acreditada:false,cobrable:false});
    }

    // K6.2: el proveedor externo solo recibe pares de monedas, tras validar Admin.
    if (action === "finanzas_actualizar_divisas") {
      const resultado = await actualizarDivisas(sb);
      return json({ok:true,accion:action,resultado,operation_id:operationId});
    }

    // K6: Admin autentica una sola vez, el RPC valida saldo y registra efectos.
    if (["admin_cotizar_pago_externo","admin_registrar_pago_externo","finanzas_resumen","finanzas_registrar_movimiento","finanzas_configurar_costo"].includes(action)) {
      const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{12}$/i;
      const date=/^\d{4}-(0[1-9]|1[0-2])-(0[1-9]|[12]\d|3[01])$/;
      const first=/^\d{4}-(0[1-9]|1[0-2])-01$/;
      const cliente=String(data.cliente_id||"");
      const key=String(data.operation_id||"");
      const amount=Number(data.monto_centavos);
      const validAmount=Number.isSafeInteger(amount)&&amount>0&&amount<=1000000000;
      let rpc="",args:Record<string,unknown>={};
      if(action==="admin_cotizar_pago_externo"){
        if(!uuid.test(cliente))return json({ok:false,codigo:"FIN_DATOS_INVALIDOS",error:"Selecciona un cliente válido."},400);
        rpc="goxion_admin_cotizar_pago_externo_v1";args={p_cliente_id:cliente};
      } else if(action==="admin_registrar_pago_externo"){
        if(!uuid.test(cliente)||!uuid.test(key)||!first.test(String(data.periodo||""))||!date.test(String(data.fecha_pago||""))||
           !validAmount||data.confirmado!==true||String(data.evidencia_nota||"").trim().length<8||
           String(data.evidencia_nota||"").trim().length>240)
          return json({ok:false,codigo:"FIN_DATOS_INVALIDOS",error:"Confirma cliente, periodo, importe, fecha y referencia del comprobante."},400);
        rpc="goxion_admin_pago_externo_v1";args={p_cliente_id:cliente,p_periodo:data.periodo,p_monto_centavos:amount,
          p_fecha_pago:data.fecha_pago,p_evidencia_nota:String(data.evidencia_nota).trim(),p_operation_id:key,p_confirmado:true};
      } else if(action==="finanzas_resumen"){
        if(!first.test(String(data.mes||"")))return json({ok:false,codigo:"FIN_MES_INVALIDO",error:"Selecciona un mes válido."},400);
        rpc="goxion_finanzas_resumen_divisas_v1";args={p_mes:data.mes};
      } else if(action==="finanzas_configurar_costo"){
        const servicio=String(data.servicio_id||"");
        const currency=String(data.moneda||"");
        const original=Number(data.importe_original),periodicity=Number(data.periodicidad_meses),rate=Number(data.tipo_cambio_mxn);
        const market=data.mercado_mensual_mxn===null||data.mercado_mensual_mxn===undefined?null:Number(data.mercado_mensual_mxn);
        if(!uuid.test(servicio)||!["MXN","TRY","INR","ARS"].includes(currency)||!Number.isFinite(original)||original<0||
          ![1,12].includes(periodicity)||!Number.isFinite(rate)||rate<=0||!date.test(String(data.tipo_cambio_fecha||""))||
          (data.vencimiento&&!date.test(String(data.vencimiento)))||(market!==null&&(!Number.isFinite(market)||market<0||!date.test(String(data.mercado_revisado||""))))||data.confirmado!==true)
          return json({ok:false,codigo:"FIN_COSTO_INVALIDO",error:"Revisa moneda, importe, periodicidad y fechas."},400);
        rpc="goxion_finanzas_configurar_costo_v1";args={p_servicio_id:servicio,p_moneda:currency,p_importe_original:original,
          p_periodicidad_meses:periodicity,p_tipo_cambio_mxn:rate,p_tipo_cambio_fecha:data.tipo_cambio_fecha,
          p_vencimiento:data.vencimiento||null,p_vencimiento_confirmado:data.vencimiento_confirmado===true,
          p_mercado_mensual_mxn:market,p_mercado_plan:data.mercado_plan||null,p_mercado_fuente:data.mercado_fuente||null,
          p_mercado_revisado:data.mercado_revisado||null,p_confirmado:true};
      } else {
        const tipo=String(data.tipo||"");const servicio=String(data.servicio_id||"");
        if(!uuid.test(key)||!date.test(String(data.fecha||""))||!validAmount||!["egreso","incobrable"].includes(tipo)||
          data.confirmado!==true||(tipo==="incobrable"&&!uuid.test(cliente))||(tipo==="egreso"&&cliente)||
          (servicio&&!uuid.test(servicio))||(tipo==="incobrable"&&servicio)||
          String(data.concepto||"").trim().length<3||String(data.concepto||"").trim().length>240)
          return json({ok:false,codigo:"FIN_DATOS_INVALIDOS",error:"Revisa concepto, fecha, importe y confirmación."},400);
        rpc="goxion_finanzas_registrar_movimiento_v1";args={p_operation_id:key,p_tipo:tipo,p_fecha:data.fecha,p_servicio_id:servicio||null,p_cliente_id:cliente||null,p_monto_centavos:amount,p_concepto:String(data.concepto).trim(),p_confirmado:true};
      }
      const result=await sb.rpc(rpc,args);
      if(result.error||result.data?.ok!==true){
        const raw=String(result.error?.message||"");
        const codes:Record<string,string>={
          FIN_COMPROBANTE_EN_REVISION:"Ya hay un comprobante en revisión. Acredítalo desde la ruta normal.",
          FIN_SIN_SALDO_COBRABLE:"No hay saldo pendiente conciliado para acreditar.",
          FIN_SALDO_O_PERIODO_DESACTUALIZADO:"El importe o periodo cambió; vuelve a consultar antes de confirmar.",
          FIN_TERMINOS_RECHAZADOS:"Los términos rechazados impiden una renovación nueva.",
          FIN_CLIENTE_NO_HABILITADO:"La cuenta no está habilitada. Revisa su estado.",
          FIN_CLAVE_REUTILIZADA:"La operación ya se usó con datos distintos. Consulta el historial.",
          FIN_PAGO_EXTERNO_DATOS_INVALIDOS:"Revisa los datos del pago y la fecha de recepción.",
          FIN_MOVIMIENTO_INVALIDO:"Revisa los datos del movimiento.",
          FIN_COSTO_INVALIDO:"Revisa moneda, importe, tipo de cambio, vigencia y fuente."
        };
        const code=Object.keys(codes).find(k=>raw.includes(k))||"FIN_CONCILIACION_REQUERIDA";
        console.warn("[finanzas-admin]",{action,code,operation_id:key||operationId});
        return json({ok:false,codigo:code,error:codes[code]||"No fue posible conciliar esta operación. Actualiza la ficha y revisa el historial antes de reintentar.",operation_id:key||operationId},409);
      }
      return json({ok:true,accion:action,resultado:result.data,operation_id:key||operationId});
    }

    if (action === "aprobar_pago") {
      const clienteId = String(data?.cliente_id || "").trim();
      const monto = Number(data?.monto ?? 0);
      const puntual = data?.puntual !== false;
      const notas = String(data?.notas || "Aprobado desde Admin");
      const periodoEsperado = String(data?.periodo_esperado || "").trim().slice(0, 7);

      if (!clienteId || !Number.isFinite(monto) || !/^\d{4}-(0[1-9]|1[0-2])$/.test(periodoEsperado)) {
        return json({ ok: false, error: "Cliente, monto o periodo esperado inválido", operation_id: operationId }, 400);
      }

      const before = await financialState(sb, clienteId);
      if (before.error) {
        return json({
          ok: false,
          error: "No fue posible validar el estado financiero previo.",
          operation_id: operationId,
        }, 409);
      }

      const periodoActual = String(before.data?.periodo || "").slice(0, 7);
      // Si el período ya avanzó, SOLO una clave idempotente puede llegar a
      // SQL y demostrar que se trata de la misma operación ya confirmada.
      if (periodoActual !== periodoEsperado &&
          !/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(
            String(data?.clave_idempotencia||"").trim())) {
        return json({
          ok: false,
          error: "El periodo de cobro cambió antes de aprobar el pago. Recarga la ficha antes de continuar.",
          operation_id: operationId,
          codigo: "PERIODO_DESACTUALIZADO",
          periodo_esperado: periodoEsperado,
          periodo_actual: periodoActual,
        }, 409);
      }

      const suppliedKey=String(data?.clave_idempotencia||"").trim();
      const uuidPattern=/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;
      if(suppliedKey&&!uuidPattern.test(suppliedKey))
        return json({ok:false,codigo:"CLAVE_INVALIDA",error:"Clave de operación inválida"},400);
      const effectiveId=suppliedKey||operationId;
      const montoCentavos=Math.round(monto*100);
      if(!uuidPattern.test(clienteId)||!Number.isSafeInteger(montoCentavos)||
         montoCentavos<=0||Math.abs(monto*100-montoCentavos)>0.00001)
        return json({ok:false,codigo:"MONTO_INVALIDO",error:"Importe de pago inválido"},400);
      // El SQL V6 bloquea el cliente, comprueba período, saldo, recibo y
      // avanza la mensualidad en UNA transacción, sin downstream periodo-cobro.
      const applied=await sb.rpc("goxion_motor_admin_mensual_v1",{
        p_cliente_id:clienteId,p_periodo:periodoEsperado+"-01",
        p_operation_id:effectiveId,p_monto_centavos:montoCentavos,
        p_saldo_restante_centavos:null,p_puntual:puntual,
        p_nota:notas,p_actor:"admin:b2-gateway"
      });
      if(applied.error||applied.data?.ok!==true)
        return json({ok:false,codigo:"MOTOR_UNICO_APROBACION_FALLIDA",
          error:applied.error?.message||"El motor único no confirmó el pago",
          operation_id:effectiveId},409);
      const after=await financialState(sb,clienteId);
      return json({ok:true,accion:action,operation_id:effectiveId,
        contrato:"goxion-motor-unico-v1",
        resultado:applied.data,estado_anterior:before.data||null,
        estado_financiero:after.error?null:(after.data||null),
        estado_financiero_error:after.error?"No fue posible refrescar el saldo":null
      });
    }

    if (action === "trato_justo_guardar") {
      const clienteId = String(data?.cliente_id || "").trim();
      const servicioId = String(data?.cliente_servicio_id || "").trim();
      const periodo = month(data?.periodo);
      const dias = Math.max(1, Math.min(10, Math.trunc(Number(data?.dias_falla || 1))));
      const motivo = String(data?.motivo || "Falla técnica").trim() || "Falla técnica";

      if (!clienteId || !servicioId || !periodo) {
        return json({ ok: false, error: "Cliente, servicio o periodo inválido", operation_id: operationId }, 400);
      }

      const before = await financialState(sb, clienteId);
      if (before.error) {
        return json({ ok: false, error: "No fue posible validar el estado financiero previo.", operation_id: operationId }, 409);
      }

      const downstream = await callFunction(url, "trato-justo", "guardar_compensacion", {
        cliente_id: clienteId,
        cliente_servicio_id: servicioId,
        periodo,
        dias_falla: dias,
        motivo,
      }, auth.token);

      if (!downstream.response.ok || downstream.body?.ok !== true) {
        return json({
          ok: false,
          error: downstream.body?.error || downstream.text || "No fue posible guardar Trato Justo.",
          operation_id: operationId,
          etapa: "trato-justo",
        }, downstream.response.status || 500);
      }

      const after = await financialState(sb, clienteId);
      return json({
        ok: true,
        accion: action,
        operation_id: operationId,
        contrato: "goxion-financial-actions-v1",
        version: "1.1",
        resultado: downstream.body,
        estado_anterior: before.data || null,
        estado_financiero: after.error ? null : (after.data || null),
        estado_financiero_error: after.error ? "No fue posible refrescar el estado después de guardar." : null,
      });
    }

    if (action === "trato_justo_eliminar") {
      const id = String(data?.id || "").trim();
      if (!id) return json({ ok: false, error: "Falta compensación", operation_id: operationId }, 400);

      const lookup = await sb.from("trato_justo_compensaciones").select("id,cliente_id").eq("id", id).maybeSingle();
      if (lookup.error || !lookup.data?.cliente_id) {
        return json({ ok: false, error: "Compensación inexistente", operation_id: operationId }, 404);
      }
      const clienteId = String(lookup.data.cliente_id);
      const before = await financialState(sb, clienteId);

      const downstream = await callFunction(url, "trato-justo", "eliminar_compensacion", { id }, auth.token);
      if (!downstream.response.ok || downstream.body?.ok !== true) {
        return json({
          ok: false,
          error: downstream.body?.error || downstream.text || "No fue posible eliminar Trato Justo.",
          operation_id: operationId,
          etapa: "trato-justo",
        }, downstream.response.status || 500);
      }

      const after = await financialState(sb, clienteId);
      return json({
        ok: true,
        accion: action,
        operation_id: operationId,
        contrato: "goxion-financial-actions-v1",
        version: "1.1",
        resultado: downstream.body,
        estado_anterior: before.error ? null : (before.data || null),
        estado_financiero: after.error ? null : (after.data || null),
        estado_financiero_error: after.error ? "No fue posible refrescar el estado después de eliminar." : null,
      });
    }

    if (action === "trato_justo_masivo") {
      const clienteIds = Array.isArray(data?.cliente_ids)
        ? [...new Set(data.cliente_ids.map((x: unknown) => String(x || "").trim()).filter(Boolean))]
        : [];
      const servicioId = String(data?.servicio_id || "").trim();
      const servicioNombre = String(data?.servicio_nombre || "").trim();
      const periodo = month(data?.periodo);
      const dias = Math.max(1, Math.min(10, Math.trunc(Number(data?.dias_falla || 1))));
      const motivo = String(data?.motivo || "Falla técnica").trim() || "Falla técnica";

      if (!clienteIds.length || (!servicioId && !servicioNombre) || !periodo) {
        return json({ ok: false, error: "Clientes, servicio o periodo inválido", operation_id: operationId }, 400);
      }
      if (clienteIds.length > 200) {
        return json({ ok: false, error: "Demasiados clientes en una sola operación", operation_id: operationId }, 400);
      }

      const downstream = await callFunction(url, "trato-justo", "guardar_compensaciones_masivas", {
        cliente_ids: clienteIds,
        servicio_id: servicioId,
        servicio_nombre: servicioNombre,
        periodo,
        dias_falla: dias,
        motivo,
      }, auth.token);

      if (!downstream.response.ok || downstream.body?.ok !== true) {
        return json({
          ok: false,
          error: downstream.body?.error || downstream.text || "No fue posible aplicar Trato Justo masivo.",
          operation_id: operationId,
          etapa: "trato-justo",
        }, downstream.response.status || 500);
      }

      return json({
        ok: true,
        accion: action,
        operation_id: operationId,
        contrato: "goxion-financial-actions-v1",
        version: "1.1",
        resultado: downstream.body,
      });
    }


    if (action === "beneficio_crear") {
      const clienteId=String(data?.cliente_id||"").trim();
      const concepto=String(data?.concepto||"Descuento programado").trim().slice(0,140);
      const tipo=String(data?.tipo||"monto")==="porcentaje"?"porcentaje":"monto";
      const valor=Math.round(Number(data?.valor||0)*100)/100;
      const periodosTotal=Math.trunc(Number(data?.periodos_total||1));
      const periodoInicio=month(data?.periodo_inicio);
      if(!clienteId||!concepto||!(valor>0)||!periodoInicio||periodosTotal<1||periodosTotal>36){
        return json({ok:false,error:"Datos de beneficio inválidos",operation_id:operationId},400);
      }
      const before=await financialState(sb,clienteId);
      const downstream=await callFunction(url,"beneficios-admin-beta","crear_manual",{
        cliente_id:clienteId,concepto,tipo,valor,periodo_inicio:periodoInicio,periodos_total:periodosTotal
      },auth.token);
      if(!downstream.response.ok||downstream.body?.ok!==true){
        return json({ok:false,error:downstream.body?.error||downstream.text||"No fue posible crear el beneficio.",operation_id:operationId,etapa:"beneficios-admin-beta"},downstream.response.status||500);
      }
      const after=await financialState(sb,clienteId);
      return json({ok:true,accion:action,operation_id:operationId,contrato:"goxion-financial-actions-v1",version:"1.2",resultado:downstream.body,estado_anterior:before.error?null:(before.data||null),estado_financiero:after.error?null:(after.data||null)});
    }

    if (action === "beneficio_cancelar" || action === "beneficio_eliminar") {
      const id=String(data?.id||"").trim();
      if(!id)return json({ok:false,error:"Falta beneficio",operation_id:operationId},400);
      const lookup=await sb.from("beneficios_programados").select("id,cliente_id").eq("id",id).maybeSingle();
      if(lookup.error||!lookup.data?.cliente_id)return json({ok:false,error:"Beneficio inexistente",operation_id:operationId},404);
      const clienteId=String(lookup.data.cliente_id);
      const before=await financialState(sb,clienteId);
      const downstream=await callFunction(url,"beneficios-admin-beta",action==="beneficio_cancelar"?"cancelar":"eliminar",{id},auth.token);
      if(!downstream.response.ok||downstream.body?.ok!==true){
        return json({ok:false,error:downstream.body?.error||downstream.text||"No fue posible actualizar el beneficio.",operation_id:operationId,etapa:"beneficios-admin-beta"},downstream.response.status||500);
      }
      const after=await financialState(sb,clienteId);
      return json({ok:true,accion:action,operation_id:operationId,contrato:"goxion-financial-actions-v1",version:"1.2",resultado:downstream.body,estado_anterior:before.error?null:(before.data||null),estado_financiero:after.error?null:(after.data||null)});
    }

    if (action === "promocion_guardar" || action === "promocion_estado" || action === "promocion_eliminar") {
      const downstreamAction=action==="promocion_guardar"?"guardar":(action==="promocion_estado"?"cambiar_estado":"eliminar");
      const downstream=await callFunction(url,"promociones-admin-beta",downstreamAction,data,auth.token);
      if(!downstream.response.ok||downstream.body?.ok!==true){
        return json({ok:false,error:downstream.body?.error||downstream.text||"No fue posible actualizar la promoción.",operation_id:operationId,etapa:"promociones-admin-beta"},downstream.response.status||500);
      }
      return json({ok:true,accion:action,operation_id:operationId,contrato:"goxion-financial-actions-v1",version:"1.2",resultado:downstream.body});
    }

    if (action === "promocion_adquirir") {
      const clienteId=String(data?.cliente_id||"").trim();
      const promocionId=String(data?.promocion_id||"").trim();
      const periodoInicio=month(data?.periodo_inicio);
      const origen=String(data?.origen||"admin").trim().slice(0,40)||"admin";
      if(!clienteId||!promocionId){
        return json({ok:false,error:"Cliente o promoción inválida",operation_id:operationId},400);
      }

      const before=await financialState(sb,clienteId);
      if(before.error){
        return json({ok:false,error:"No fue posible validar el estado financiero previo.",operation_id:operationId},409);
      }

      const eligibility=await sb.rpc("goxion_promocion_elegibilidad",{
        p_cliente_id:clienteId,
        p_promocion_id:promocionId
      });
      if(eligibility.error)throw eligibility.error;
      if(eligibility.data?.elegible!==true){
        return json({
          ok:false,
          error:eligibility.data?.motivo||"Cliente no elegible para esta promoción",
          codigo:eligibility.data?.codigo||"NO_ELEGIBLE",
          elegibilidad:eligibility.data||null,
          operation_id:operationId
        },409);
      }

      const acquired=await sb.rpc("goxion_adquirir_promocion",{
        p_cliente_id:clienteId,
        p_promocion_id:promocionId,
        p_periodo_inicio:periodoInicio,
        p_operation_id:operationId,
        p_origen:origen
      });
      if(acquired.error){
        return json({ok:false,error:acquired.error.message||"No fue posible adquirir la promoción.",operation_id:operationId},409);
      }

      const after=await financialState(sb,clienteId);
      return json({
        ok:true,
        accion:action,
        operation_id:operationId,
        contrato:"goxion-financial-actions-v1",
        version:"1.2",
        resultado:{adquisicion:acquired.data,elegibilidad:eligibility.data},
        estado_anterior:before.data||null,
        estado_financiero:after.error?null:(after.data||null),
        estado_financiero_error:after.error?"No fue posible refrescar el estado después de adquirir la promoción.":null
      });
    }

    if (action === "promocion_cancelar_adquisicion") {
      const id=String(data?.id||"").trim();
      const motivo=String(data?.motivo||"Cancelada manualmente").trim().slice(0,240);
      if(!id)return json({ok:false,error:"Falta adquisición",operation_id:operationId},400);

      const lookup=await sb.from("promocion_adquisiciones")
        .select("id,cliente_id,estado")
        .eq("id",id)
        .maybeSingle();
      if(lookup.error||!lookup.data?.cliente_id){
        return json({ok:false,error:"Adquisición inexistente",operation_id:operationId},404);
      }
      const clienteId=String(lookup.data.cliente_id);
      const before=await financialState(sb,clienteId);

      const cancelled=await sb.rpc("goxion_cancelar_adquisicion_promocional",{
        p_adquisicion_id:id,
        p_motivo:motivo||"Cancelada manualmente"
      });
      if(cancelled.error)throw cancelled.error;

      const after=await financialState(sb,clienteId);
      return json({
        ok:true,
        accion:action,
        operation_id:operationId,
        contrato:"goxion-financial-actions-v1",
        version:"1.2",
        resultado:{adquisicion:cancelled.data},
        estado_anterior:before.error?null:(before.data||null),
        estado_financiero:after.error?null:(after.data||null)
      });
    }

    if (action === "promocion_asignar") {
      const clienteServicioId=String(data?.cliente_servicio_id||"").trim();
      const promocionId=String(data?.promocion_id||"").trim();
      if(!clienteServicioId||!promocionId)return json({ok:false,error:"Servicio o promoción inválida",operation_id:operationId},400);

      const cs=await sb.from("cliente_servicios").select("id,cliente_id,servicio_id,monto,activo").eq("id",clienteServicioId).maybeSingle();
      if(cs.error||!cs.data||cs.data.activo!==true)return json({ok:false,error:"Servicio del cliente inexistente o inactivo",operation_id:operationId},404);
      const promo=await sb.from("promociones_catalogo").select("id,servicio_id,mecanica,precio_promocional,duracion_periodos,activa,inicio,fin").eq("id",promocionId).maybeSingle();
      if(promo.error||!promo.data||promo.data.activa!==true)return json({ok:false,error:"Promoción inexistente o inactiva",operation_id:operationId},404);
      if(String(cs.data.servicio_id||"")!==String(promo.data.servicio_id||""))return json({ok:false,error:"La promoción no corresponde a este servicio",operation_id:operationId},409);

      const client=await sb.from("clientes").select("id,periodo_pendiente").eq("id",cs.data.cliente_id).maybeSingle();
      if(client.error||!client.data)return json({ok:false,error:"Cliente inexistente",operation_id:operationId},404);
      const requested=month(data?.periodo_inicio);
      const promoStart=month(promo.data.inicio);
      let periodoInicio=requested||String(client.data.periodo_pendiente).slice(0,10);
      if(promoStart&&promoStart>periodoInicio)periodoInicio=promoStart;

      await sb.from("cliente_servicio_promociones")
        .update({activo:false,updated_at:new Date().toISOString()})
        .eq("cliente_servicio_id",clienteServicioId).eq("activo",true);

      const inserted=await sb.from("cliente_servicio_promociones").insert({
        cliente_servicio_id:clienteServicioId,
        promocion_id:promocionId,
        precio_normal_snapshot:Number(cs.data.monto||0),
        precio_promocional:["precio_fijo","combo"].includes(String(promo.data.mecanica||""))
          ?Math.round((Number(promo.data.precio_promocional||0)/Math.max(1,Number(promo.data.duracion_periodos||1)))*100)/100
          :Number(promo.data.precio_promocional||0),
        periodos_totales:Number(promo.data.duracion_periodos||1),
        periodos_consumidos:0,
        periodo_inicio:periodoInicio,
        activo:true,
        updated_at:new Date().toISOString()
      }).select().single();
      if(inserted.error)throw inserted.error;

      const after=await financialState(sb,String(cs.data.cliente_id));
      return json({ok:true,accion:action,operation_id:operationId,contrato:"goxion-financial-actions-v1",version:"1.2",resultado:{asignacion:inserted.data},estado_financiero:after.error?null:(after.data||null)});
    }

    if (action === "promocion_quitar_asignacion") {
      const id=String(data?.id||"").trim();
      if(!id)return json({ok:false,error:"Falta asignación",operation_id:operationId},400);
      const lookup=await sb.from("cliente_servicio_promociones").select("id,cliente_servicio_id").eq("id",id).maybeSingle();
      if(lookup.error||!lookup.data)return json({ok:false,error:"Asignación inexistente",operation_id:operationId},404);
      const cs=await sb.from("cliente_servicios").select("cliente_id").eq("id",lookup.data.cliente_servicio_id).maybeSingle();
      const q=await sb.from("cliente_servicio_promociones").update({activo:false,updated_at:new Date().toISOString()}).eq("id",id);
      if(q.error)throw q.error;
      const after=cs.data?.cliente_id?await financialState(sb,String(cs.data.cliente_id)):{data:null,error:null};
      return json({ok:true,accion:action,operation_id:operationId,contrato:"goxion-financial-actions-v1",version:"1.2",resultado:{desactivada:true},estado_financiero:after.error?null:(after.data||null)});
    }

    if (action === "registrar_pago_parcial") {
      const clienteId=String(data?.cliente_id||"").trim();
      const periodoEsperado=String(data?.periodo_esperado||"").trim().slice(0,7);
      const saldoRaw=Number(data?.saldo_restante);
      const saldoCentavos=Math.round(saldoRaw*100);
      const notas=String(data?.notas||"Pago parcial registrado").trim().slice(0,300);
      const clave=String(data?.clave_idempotencia||"").trim();
      if(!clienteId||!/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(clienteId)||
         !/^\d{4}-(0[1-9]|1[0-2])$/.test(periodoEsperado)||
         !Number.isFinite(saldoRaw)||saldoCentavos<=0||
         Math.abs(saldoRaw*100-saldoCentavos)>1e-5){
        return json({ok:false,error:"Cliente, periodo o saldo restante inválido",operation_id:operationId},400);
      }
      if(clave&&!/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(clave)){
        return json({ok:false,error:"Clave idempotente inválida",operation_id:operationId},400);
      }
      const effectiveId=clave||operationId;
      // Lectura previa solo para compatibilidad de respuesta; la RPC vuelve a
      // calcular y verifica período/saldo bajo bloqueo en UNA transacción SQL.
      const before=await financialState(sb,clienteId);
      if(before.error)return json({ok:false,error:"No fue posible validar el estado financiero previo.",operation_id:effectiveId},409);
      const applied=await sb.rpc("goxion_motor_admin_mensual_v1",{
        p_cliente_id:clienteId,p_periodo:periodoEsperado+"-01",
        p_operation_id:effectiveId,p_monto_centavos:null,
        p_saldo_restante_centavos:saldoCentavos,
        p_puntual:true,p_nota:notas,p_actor:"admin:b2-gateway"
      });
      if(applied.error||applied.data?.ok!==true){
        const msg=String(applied.error?.message||"");
        const periodo=msg.includes("PERIODO_DESACTUALIZADO");
        const saldo=!periodo&&msg.includes("DESACTUALIZADO");
        return json({ok:false,
          error:periodo?"El período cambió. Actualiza la ficha.":
            saldo?"El importe cambió. Actualiza el saldo antes de cobrar.":
            msg||"El motor único no confirmó el abono.",
          codigo:periodo?"PERIODO_DESACTUALIZADO":
            saldo?"SALDO_DESACTUALIZADO":"PARCIAL_NO_APLICADO",
          operation_id:effectiveId},409);
      }
      const after=await financialState(sb,clienteId);
      return json({ok:true,accion:action,operation_id:effectiveId,
        contrato:"goxion-financial-actions-v1",version:"1.3",
        resultado:{pago_parcial:applied.data?.pago_parcial,
          monto_pagado:applied.data?.monto_pagado,
          saldo_restante:applied.data?.saldo_restante,
          repetida:applied.data?.repetida===true},
        estado_anterior:before.data||null,
        estado_financiero:after.error?null:(after.data||null),
        estado_financiero_error:after.error?"No se pudo refrescar el estado después de guardar.":null
      });
    }

        if (action === "pactar_fecha_pago") {
      const clienteId=String(data?.cliente_id||"").trim();
      const periodoEsperado=String(data?.periodo_esperado||"").trim().slice(0,7);
      const fechaPactada=parseDateOnly(data?.fecha_pactada);
      const motivo=String(data?.motivo||"Acuerdo de pago").trim().slice(0,300)||"Acuerdo de pago";
      if(!clienteId||!/^\d{4}-(0[1-9]|1[0-2])$/.test(periodoEsperado)||!fechaPactada){
        return json({ok:false,error:"Cliente, periodo o fecha pactada inválida",operation_id:operationId},400);
      }
      const before=await financialState(sb,clienteId);
      if(before.error)return json({ok:false,error:"No fue posible validar el estado financiero previo.",operation_id:operationId},409);
      if(String(before.data?.periodo||"").slice(0,7)!==periodoEsperado)return json({ok:false,error:"El periodo cambió. Recarga la ficha antes de continuar.",codigo:"PERIODO_DESACTUALIZADO",operation_id:operationId},409);
      if(before.data?.esta_pagado_periodo===true)return json({ok:false,error:"Este periodo ya está pagado.",operation_id:operationId},409);
      const original=String(before.data?.fecha_corte_original||before.data?.fecha_corte||"").slice(0,10);
      if(!original||fechaPactada<original||fechaPactada>addDays(original,31)){
        return json({ok:false,error:"La fecha pactada debe ser igual o posterior al corte original y no exceder 31 días.",operation_id:operationId,fecha_original:original},400);
      }
      const periodo=String(before.data?.periodo||"").slice(0,10);
      const upsert=await sb.from("acuerdos_cobro").upsert({
        cliente_id:clienteId,periodo,fecha_original:original,fecha_pactada:fechaPactada,motivo,
        activo:true,estado:"activo",operation_id:operationId,updated_at:new Date().toISOString()
      },{onConflict:"cliente_id,periodo"}).select().single();
      if(upsert.error)throw upsert.error;
      const after=await financialState(sb,clienteId);
      return json({ok:true,accion:action,operation_id:operationId,contrato:"goxion-financial-actions-v1",version:"1.2",resultado:{acuerdo:upsert.data},estado_anterior:before.data||null,estado_financiero:after.error?null:(after.data||null)});
    }

    if (action === "cancelar_fecha_pactada") {
      const clienteId=String(data?.cliente_id||"").trim();
      const periodoEsperado=String(data?.periodo_esperado||"").trim().slice(0,7);
      if(!clienteId||!/^\d{4}-(0[1-9]|1[0-2])$/.test(periodoEsperado))return json({ok:false,error:"Cliente o periodo inválido",operation_id:operationId},400);
      const before=await financialState(sb,clienteId);
      if(before.error)return json({ok:false,error:"No fue posible validar el estado financiero previo.",operation_id:operationId},409);
      if(String(before.data?.periodo||"").slice(0,7)!==periodoEsperado)return json({ok:false,error:"El periodo cambió. Recarga la ficha antes de continuar.",codigo:"PERIODO_DESACTUALIZADO",operation_id:operationId},409);
      const periodo=String(before.data?.periodo||"").slice(0,10);
      const q=await sb.from("acuerdos_cobro").update({activo:false,estado:"cancelado",updated_at:new Date().toISOString()}).eq("cliente_id",clienteId).eq("periodo",periodo).eq("activo",true);
      if(q.error)throw q.error;
      const after=await financialState(sb,clienteId);
      return json({ok:true,accion:action,operation_id:operationId,contrato:"goxion-financial-actions-v1",version:"1.2",resultado:{cancelado:true},estado_anterior:before.data||null,estado_financiero:after.error?null:(after.data||null)});
    }

    return json({
      ok: false,
      error: `Acción financiera no reconocida: ${action}`,
      operation_id: operationId,
    }, 400);
  } catch (error) {
    console.error("acciones-financieras", operationId, error);
    return json({
      ok: false,
      error: error instanceof Error ? error.message : "No fue posible procesar la acción financiera",
      operation_id: operationId,
    }, 500);
  }
});
