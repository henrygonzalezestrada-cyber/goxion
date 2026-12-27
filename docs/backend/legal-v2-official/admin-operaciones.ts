import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import bcrypt from "npm:bcryptjs@2.4.3";

const cors={
  "Access-Control-Allow-Origin":"*",
  "Access-Control-Allow-Headers":"authorization, x-admin-token, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods":"POST, OPTIONS"
};
function res(body:Record<string,unknown>,status=200){return new Response(JSON.stringify(body),{status,headers:{...cors,"Content-Type":"application/json"}})}
function b64b(t:string){const b=t.replace(/-/g,"+").replace(/_/g,"/").padEnd(Math.ceil(t.length/4)*4,"=");const x=atob(b);return Uint8Array.from(x,c=>c.charCodeAt(0))}
async function auth(req:Request){
  const token=(req.headers.get("X-Admin-Token")||"").trim(),p=token.split(".");
  if(token.length>8192||p.length!==2||!p.every(x=>/^[A-Za-z0-9_-]+$/.test(x)))return false;
  const s=Deno.env.get("ADMIN_SESSION_SECRET"); if(!s)throw new Error("ADMIN_SESSION_SECRET no configurado");
  try{
    const key=await crypto.subtle.importKey("raw",new TextEncoder().encode(s),{name:"HMAC",hash:"SHA-256"},false,["verify"]);
    if(!(await crypto.subtle.verify("HMAC",key,b64b(p[1]),new TextEncoder().encode(p[0]))))return false;
    const j=JSON.parse(new TextDecoder().decode(b64b(p[0])));
    return j?.role==="goxion_admin"&&Number.isFinite(Number(j.exp))&&Number(j.exp)>Math.floor(Date.now()/1000);
  }catch{return false}
}
const num=(v:unknown,d=0)=>Number.isFinite(Number(v))?Number(v):d;
const clamp3=(v:unknown)=>Math.max(0,Math.min(3,Math.trunc(num(v,0))));
function mesesAuto(fecha:string|null|undefined){
  if(!fecha)return 0;
  const ini=new Date(`${fecha}T12:00:00`); if(Number.isNaN(ini.getTime()))return 0;
  const hoy=new Date(); let m=(hoy.getFullYear()-ini.getFullYear())*12+(hoy.getMonth()-ini.getMonth());
  if(hoy.getDate()<ini.getDate())m--; return clamp3(m);
}
function randomPin(){const buf=new Uint32Array(1); crypto.getRandomValues(buf); return String(1000+(buf[0]%9000));}
function pinTrivial(pin:string){return new Set(["0000","1111","2222","3333","4444","5555","6666","7777","8888","9999","1234","4321","2580"]).has(pin);}
async function pinDisponible(sb:any,pin:string,excludeId=""){
  const q=await sb.from("clientes").select("id,codigo_hash").not("codigo_hash","is",null); if(q.error)throw q.error;
  for(const row of q.data||[]){if(excludeId && String(row.id)===excludeId)continue; const hash=String(row.codigo_hash||""); if(hash && bcrypt.compareSync(pin,hash))return false;} return true;
}

Deno.serve(async(req)=>{
  if(req.method==="OPTIONS")return new Response("ok",{headers:cors});
  if(req.method!=="POST")return res({ok:false,error:"Método no permitido"},405);
  try{
    if(!(await auth(req)))return res({ok:false,error:"Sesión administrativa inválida o expirada"},401);
    const u=Deno.env.get("SUPABASE_URL"),k=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY"); if(!u||!k)throw new Error("Configuración incompleta");
    const sb=createClient(u,k,{auth:{persistSession:false,autoRefreshToken:false}});
    const body=await req.json(); const accion=String(body?.accion||""); const d=body?.datos||{}; const cid=String(d.cliente_id||"");
    if(["guardar_referido_inteligente","reiniciar_referido_inteligente",
        "ajustar_meses_referido","modo_automatico_referido"].includes(accion)&&Boolean(cid)){
      const g=await sb.rpc("goxion_legal_estado_acceso",{p_cliente_id:cid});
      if(g.error)throw g.error;
      if(g.data?.bloquea_operaciones===true)
        return res({ok:false,codigo:"TERMINOS_RECHAZADOS",
          error:"No se pueden asignar nuevos beneficios de referidos mientras permanezca rechazado el acuerdo."},409);
    }

    async function cliente(){const q=await sb.from("clientes").select("id,nombre,folio,pagos_puntuales,dia_pago,estado,pago_en_revision,pago_revision_estado").eq("id",cid).single(); if(q.error)throw q.error; return q.data;}
    async function notif(tipo:string,titulo:string,mensaje:string,c:any,referencia:string|null=null){const {error}=await sb.from("notificaciones_admin").insert({cliente_id:c?.id||null,cliente_nombre:c?.nombre||null,tipo,titulo,mensaje,referencia,leida:false}); if(error)console.error("No se pudo registrar notificación",error);}
    async function referidoActivo(){const q=await sb.from("referidos").select("*").eq("cliente_id",cid).eq("activo",true).order("created_at",{ascending:false}).limit(1).maybeSingle(); if(q.error)throw q.error; return q.data;}



    // Términos v2.0 · tareas oficiales. Siempre se recalcula el estado en SQL.
    if(accion==="listar_bajas_legales"){
      const [clients,decisions]=await Promise.all([
        sb.from("clientes").select("id,nombre,folio,estado").limit(500),
        sb.from("goxion_legal_decisiones")
          .select("id,cliente_id,decision,secuencia").eq("version","2.0")
          .order("secuencia",{ascending:false}).limit(2000)
      ]);
      if(clients.error||decisions.error)throw clients.error||decisions.error;
      if((clients.data||[]).length===500||(decisions.data||[]).length===2000)
        return res({ok:false,error:"La auditoría legal requiere paginación; no se tomaron decisiones"},503);

      const latest=new Map<string,any>();
      for(const d of decisions.data||[]){
        if(!latest.has(d.cliente_id))latest.set(d.cliente_id,d);
      }
      const rejected=(clients.data||[]).filter((c:any)=>latest.get(c.id)?.decision==="rechazado");
      const checks=await Promise.all(rejected.map(async(c:any)=>{
        const g=await sb.rpc("goxion_legal_estado_acceso",{p_cliente_id:c.id});
        if(g.error)throw g.error;
        return {cliente:c,estado:g.data};
      }));
      const pendientes:any[]=[],revision:any[]=[];
      for(const item of checks){
        const st=item.estado||{},c=item.cliente;
        if(st.fase==="revision_manual"){
          revision.push({cliente_id:c.id,cliente_nombre:c.nombre,folio:c.folio,
            estado:st,descripcion:"Cobertura pagada sin confirmar: no efectuar baja"});
        }
        if(st.baja_pendiente===true&&st.baja_confirmada!==true){
          pendientes.push({cliente_id:c.id,cliente_nombre:c.nombre,folio:c.folio,estado:st});
          const ins=await sb.from("notificaciones_admin").insert({
            cliente_id:c.id,cliente_nombre:c.nombre,tipo:"legal_baja_pendiente",
            titulo:"Términos rechazados · baja por revisar",
            mensaje:"Terminó la cobertura pagada de "+c.nombre+". Revisa sus servicios antes de dar de baja los accesos.",
            referencia:"legal-v2.0",leida:false
          });
          if(ins.error&&ins.error.code!=="23505")
            console.warn("Aviso legal no insertado",ins.error.code);
        }
      }
      // Si aceptó o su cobertura ya no está vencida, no mostrar alertas obsoletas.
      const active=new Set(pendientes.map((x:any)=>x.cliente_id));
      for(const c of clients.data||[]){
        if(active.has(c.id))continue;
        if(latest.has(c.id)){
          const cleared=await sb.from("notificaciones_admin").delete()
            .eq("cliente_id",c.id).eq("tipo","legal_baja_pendiente").eq("referencia","legal-v2.0");
          if(cleared.error)console.warn("No se limpió aviso anterior",cleared.error.code);
        }
      }
      return res({ok:true,politica:"legal-v2.0",clientes:pendientes,total:pendientes.length,
        revision,revision_total:revision.length});
    }

    if(accion==="confirmar_baja_legal"){
      const valid=/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;
      if(!valid.test(cid))return res({ok:false,error:"Cliente inválido"},400);
      if(d.confirmacion!=="FINALIZAR_SERVICIOS")
        return res({ok:false,error:"Confirma expresamente la baja de servicios"},400);
      // Esta RPC bloquea la fila del cliente y vuelve a verificar decisión, pagos y fechas.
      const final=await sb.rpc("goxion_legal_finalizar_servicios",{p_cliente_id:cid});
      if(final.error)return res({ok:false,error:final.error.message},409);
      if(!final.data?.ya_confirmada){
        const cl=await cliente();
        await notif("legal_baja_confirmada","Baja interna registrada",
          "Servicios desactivados en GOXION. Retira los accesos directamente desde las plataformas.",
          cl,"legal-v2.0");
        const marked=await sb.from("notificaciones_admin").update({leida:true})
          .eq("cliente_id",cid).eq("tipo","legal_baja_pendiente").eq("referencia","legal-v2.0");
        if(marked.error)console.warn("Aviso legal sin marcar",marked.error.code);
      }
      return res({ok:true,accion,resultado:final.data,
        externos:"Retiro en plataformas pendiente de tu gestión manual"});
    }

    // Alerta SOLO LECTURA para el operador: ninguna baja se ejecuta desde aquí.
    // La fecha de incumplimiento y el saldo pertenecen exclusivamente al cargo.
    if(accion==="listar_prorrogas_incumplidas"){
      const hoy=new Intl.DateTimeFormat("sv-SE",{timeZone:"America/Mexico_City",
        year:"numeric",month:"2-digit",day:"2-digit"}).format(new Date());
      const agreements=await sb.from("goxion_b2_prorrogas")
        .select("id,cliente_id,ciclo_id,cargo_id,fecha_original,fecha_pactada")
        .eq("estado","aprobada").lt("fecha_pactada",hoy)
        .order("fecha_pactada",{ascending:true}).limit(200);
      if(agreements.error)throw agreements.error;
      const pr=agreements.data||[];
      if(pr.length===200) return res({ok:false,error:"Demasiadas prórrogas: requiere revisión/paginación"},503);
      if(!pr.length)return res({ok:true,fecha_consulta:hoy,clientes:[],total_servicios:0});
      const ids=[...new Set(pr.map((x:any)=>x.cargo_id))];
      const customers=[...new Set(pr.map((x:any)=>x.cliente_id))];
      const cycles=[...new Set(pr.map((x:any)=>x.ciclo_id))];
      const [charges,people,reports]=await Promise.all([
        sb.from("goxion_b2_cargos")
          .select("id,cliente_id,ciclo_id,cliente_servicio_id,cliente_acceso_id,liquidado,principal_pendiente_centavos,mora_pendiente_centavos")
          .in("id",ids),
        sb.from("clientes").select("id,nombre,folio").in("id",customers),
        sb.from("goxion_b2_comprobantes")
          .select("cliente_id,ciclo_id,cargos_solicitados").in("ciclo_id",cycles)
          .eq("estado","reportado").limit(300)
      ]);
      if(charges.error||people.error||reports.error)
        throw charges.error||people.error||reports.error;
      if((reports.data||[]).length===300)
        return res({ok:false,error:"Comprobantes pendientes: consultar por cliente"},503);
      const byCharge=new Map((charges.data||[]).map((x:any)=>[x.id,x]));
      const byClient=new Map((people.data||[]).map((x:any)=>[x.id,x]));
      const pending=pr.filter((a:any)=>{
        const c=byCharge.get(a.cargo_id) as any;
        return c&&c.cliente_id===a.cliente_id&&c.ciclo_id===a.ciclo_id&&
          c.liquidado===false&&
          (Number(c.principal_pendiente_centavos||0)+
           Number(c.mora_pendiente_centavos||0))>0;
      });
      if(!pending.length)return res({ok:true,fecha_consulta:hoy,clientes:[],total_servicios:0});
      const serviceIds=[...new Set(pending.map((a:any)=>
        (byCharge.get(a.cargo_id) as any).cliente_servicio_id))];
      const accessIds=[...new Set(pending.map((a:any)=>
        (byCharge.get(a.cargo_id) as any).cliente_acceso_id))];
      const [services,accesses]=await Promise.all([
        sb.from("cliente_servicios").select("id,cliente_id,nombre,activo").in("id",serviceIds),
        sb.from("cliente_accesos").select("id,cliente_id,cliente_servicio_id,activo,ordinal").in("id",accessIds)
      ]);
      if(services.error||accesses.error)throw services.error||accesses.error;
      const byService=new Map((services.data||[]).map((x:any)=>[x.id,x]));
      const byAccess=new Map((accesses.data||[]).map((x:any)=>[x.id,x]));
      const grouped=new Map<string,any>();
      for(const a of pending){
        const c=byCharge.get(a.cargo_id) as any;
        const s=byService.get(c.cliente_servicio_id) as any;
        const access=byAccess.get(c.cliente_acceso_id) as any;
        const client=byClient.get(a.cliente_id) as any;
        // Sin acceso vigente, ya fue retirado: no solicitar otra baja.
        // Si las relaciones están incompletas, no inventar nombres ni servicios.
        if(!client||!s||!access||s.cliente_id!==a.cliente_id||
          access.cliente_id!==a.cliente_id||access.cliente_servicio_id!==s.id)
          return res({ok:false,error:"Relaciones B2 incompletas; revisar datos antes de actuar"},409);
        if(s.activo!==true||access.activo!==true)continue;
        const comprobante=(reports.data||[]).some((x:any)=>
          x.cliente_id===a.cliente_id&&x.ciclo_id===a.ciclo_id&&
          (!Array.isArray(x.cargos_solicitados)||x.cargos_solicitados.length===0||
           x.cargos_solicitados.includes(a.cargo_id)));
        if(!grouped.has(a.cliente_id)){
          grouped.set(a.cliente_id,{cliente_id:a.cliente_id,
            cliente_nombre:String(client.nombre||"Cliente"),folio:client.folio||null,
            servicios:[],requiere_revision:false});
        }
        const row=grouped.get(a.cliente_id);
        row.servicios.push({servicio_id:s.id,cargo_id:c.id,
          nombre:String(s.nombre||"Servicio"),ordinal:access.ordinal,
          fecha_pactada:a.fecha_pactada,acuerdo_id:a.id,
          estado:comprobante?"comprobante_en_revision":"pendiente_retiro_manual"});
        if(comprobante)row.requiere_revision=true;
      }
      const result=[...grouped.values()];
      return res({ok:true,fecha_consulta:hoy,clientes:result,
        total_servicios:result.reduce((n:number,c:any)=>n+c.servicios.length,0),
        aplicacion:"solo_lectura; retiro siempre manual"});
    }

    if(accion==="generar_pin_unico"){
      if(!cid)return res({ok:false,error:"Falta cliente_id"},400); const c=await cliente(); let pin="";
      for(let i=0;i<120;i++){const candidate=randomPin(); if(pinTrivial(candidate))continue; if(await pinDisponible(sb,candidate,"")){pin=candidate;break;}}
      if(!pin)return res({ok:false,error:"No fue posible generar un PIN disponible. Intenta nuevamente."},503);
      const codigo_hash=bcrypt.hashSync(pin,10); const q=await sb.from("clientes").update({codigo_hash}).eq("id",cid); if(q.error)throw q.error;
      await notif("pin_actualizado","PIN actualizado","Se generó un nuevo PIN administrativo para el cliente.",c,c.folio); return res({ok:true,accion,pin,unico:true});
    }

    if(accion==="cambiar_pin_unico"){
      if(!cid)return res({ok:false,error:"Falta cliente_id"},400); const pin=String(d.pin||"").trim();
      if(!/^\d{4}$/.test(pin))return res({ok:false,error:"El PIN debe tener exactamente 4 dígitos"},400);
      if(!(await pinDisponible(sb,pin,cid)))return res({ok:false,error:"Ese PIN ya está asignado a otro cliente. Elige uno diferente."},409);
      const c=await cliente(); const codigo_hash=bcrypt.hashSync(pin,10); const q=await sb.from("clientes").update({codigo_hash}).eq("id",cid); if(q.error)throw q.error;
      await notif("pin_actualizado","PIN actualizado","El PIN de acceso fue actualizado desde Administración.",c,c.folio); return res({ok:true,accion,pin,unico:true});
    }

    if(accion==="establecer_lealtad_masiva"){
      const ids=Array.isArray(d.cliente_ids)?[...new Set(d.cliente_ids.map(String).filter(Boolean))]:[];
      const valor=Math.max(0,Math.min(99,Math.trunc(num(d.valor,0))));
      const motivo=String(d.motivo||"Ajuste masivo de lealtad").trim().slice(0,180);
      if(!ids.length)return res({ok:false,error:"Selecciona al menos un cliente"},400);
      if(ids.length>250)return res({ok:false,error:"Demasiados clientes en una sola operación"},400);
      const q0=await sb.from("clientes").select("id,nombre,pagos_puntuales").in("id",ids); if(q0.error)throw q0.error;
      const encontrados=q0.data||[]; const cambiar=encontrados.filter((x:any)=>Number(x.pagos_puntuales||0)!==valor); const sinCambio=encontrados.length-cambiar.length;
      if(cambiar.length){const update=await sb.from("clientes").update({pagos_puntuales:valor}).in("id",cambiar.map((x:any)=>x.id)).select("id"); if(update.error)throw update.error;}
      const mensaje=`${encontrados.length} cliente${encontrados.length===1?"":"s"} seleccionado${encontrados.length===1?"":"s"} · ${cambiar.length} actualizado${cambiar.length===1?"":"s"} · ${sinCambio} sin cambio · valor final ${valor} pagos. Motivo: ${motivo}`;
      const n=await sb.from("notificaciones_admin").insert({cliente_id:null,cliente_nombre:null,tipo:"lealtad_masiva",titulo:"Lealtad masiva aplicada",mensaje,referencia:`lealtad:${valor}`,leida:false}); if(n.error)console.error("No se pudo registrar resumen de lealtad",n.error);
      return res({ok:true,accion,seleccionados:ids.length,encontrados:encontrados.length,actualizados:cambiar.length,sin_cambio:sinCambio,no_encontrados:ids.length-encontrados.length,valor,motivo});
    }

    if(accion==="pago_incompleto"||accion==="rechazar_pago"){
      if(!cid)return res({ok:false,error:"Falta cliente_id"},400); const c=await cliente(); const estado=accion==="pago_incompleto"?"incompleto":"rechazado";
      const msg=String(d.mensaje||(estado==="incompleto"?"El pago está incompleto.":"El comprobante fue rechazado.")); const faltante=Math.max(0,num(d.monto_faltante));
      const q=await sb.from("clientes").update({estado:"pendiente",pago_en_revision:false,pago_revision_estado:estado,pago_revision_mensaje:msg,pago_revision_monto_faltante:faltante,pago_revision_updated_at:new Date().toISOString()}).eq("id",cid); if(q.error)throw q.error;
      await notif(estado,estado==="incompleto"?"⚠️ Pago incompleto":"✕ Comprobante rechazado",msg,c,c.folio); return res({ok:true,accion,estado,monto_faltante:faltante});
    }

    if(accion==="aprobar_pago"){
      // Escritor obsoleto RETIRADO. Las operaciones oficiales de pago
      // solo se admiten por acciones-financieras y comprobantes B2.
      return res({ok:false,codigo:"MOTOR_UNICO_APROBACION_RETIRO",
        error:"Usa la aprobación financiera actual de Admin; esta ruta antigua no acredita pagos."},409);

      if(!cid)return res({ok:false,error:"Falta cliente_id"},400);
      const c=await cliente();
      const monto=num(d.monto);
      const puntual=d.puntual!==false;
      const hoy=new Date();
      const periodo=hoy.toLocaleDateString("es-MX",{month:"long",year:"numeric"});
      const fecha=hoy.toISOString().slice(0,10);
      const notas=String(d.notas||"");
      const {data:existente,error:findError}=await sb.from("pagos")
        .select("id,estado,monto,periodo,puntual,lealtad_efecto,racha_resultado")
        .eq("cliente_id",cid).eq("periodo",periodo).maybeSingle();
      if(findError)throw findError;

      const reutilizado=Boolean(existente?.id);
      const yaContabilizado=String(existente?.estado||"").toLowerCase()==="pagado";
      const actual=Math.max(0,Number(c.pagos_puntuales||0));
      const nuevaRacha=yaContabilizado?actual:(puntual?actual+1:0);
      const loyaltyEffect=yaContabilizado?"sin_cambio":(puntual?"sumo":"reinicio");

      if(existente?.id){
        const paymentUpdate:any={fecha,monto,estado:"pagado",notas};
        if(!yaContabilizado){
          paymentUpdate.puntual=puntual;
          paymentUpdate.lealtad_efecto=loyaltyEffect;
          paymentUpdate.racha_resultado=nuevaRacha;
        }
        const up=await sb.from("pagos").update(paymentUpdate).eq("id",existente.id);
        if(up.error)throw up.error;
      }else{
        const ins=await sb.from("pagos").insert({
          cliente_id:cid,fecha,periodo,monto,estado:"pagado",notas,
          puntual,lealtad_efecto:loyaltyEffect,racha_resultado:nuevaRacha
        });
        if(ins.error)throw ins.error;
      }

      const q=await sb.from("clientes").update({
        estado:"pagado",pago_en_revision:false,pagos_puntuales:nuevaRacha,descuento_fallas:0,
        pago_revision_estado:"aprobado",pago_revision_mensaje:null,pago_revision_monto_faltante:0,
        pago_revision_updated_at:new Date().toISOString()
      }).eq("id",cid);
      if(q.error)throw q.error;
      await notif("pago_aprobado","✓ Pago aprobado",
        yaContabilizado
          ? `Pago validado. El periodo ${periodo} ya estaba registrado, por lo que la lealtad no se duplicó.`
          : (puntual
              ? `Pago aprobado. Nueva racha: ${nuevaRacha}.`
              : "Pago aprobado fuera de fecha. La racha se reinició a 0."),
        c,c.folio
      );
      return res({
        ok:true,accion,pagos_puntuales:nuevaRacha,puntual,reutilizado,lealtad_duplicada:false,
        lealtad_efecto:yaContabilizado?(existente?.lealtad_efecto??null):loyaltyEffect,
        racha_resultado:yaContabilizado?(existente?.racha_resultado??null):nuevaRacha
      });
    }

    if(accion==="pedidos_admin"){
      let q=sb.from("goxion_pedidos_v1").select("referencia,cliente_id,revision_en,entregado_en,creado_en,solicitud,preparacion").order("creado_en",{ascending:false}).limit(100);
      if(cid)q=q.eq("cliente_id",cid);
      if(!d.historial)q=q.is("entregado_en",null);
      const r=await q;
      if(r.error)throw r.error;
      return res({ok:true,pedidos:r.data});
    }
    if(accion==="pedido_admin"){
      const r=await sb.rpc("goxion_pedido_admin_v2",{ref:d.referencia,accion:d.paso,datos:d.datos||{}});
      if(r.error){
        const errors:Record<string,string>={ACTUALIZAR_PEDIDO:"El pedido cambió. Vuelve a abrirlo.",RECOTIZAR:"El cupo o la tarifa cambiaron. Vuelve a consultar.",REVISAR_ACCESOS:"Selecciona los accesos activos de este pedido sin repetir entregas.",VERIFICAR_PROMOCION:"Comprueba que la promoción y su versión correspondan a los accesos.",CLIENTE_BLOQUEADO:"Revisa la suspensión o los términos del cliente.",OFERTA_ESPECIAL:"Revisa esta modalidad en Catálogo antes de preparar el servicio."};
        return res({ok:false,error:errors[r.error.message]||"Verifica la solicitud, el cliente y la vigencia de los servicios."},409);
      }
      return res({ok:true,pedido:r.data});
    }
    if(accion==="evidencia_mensual"){
      const q=await sb.from("goxion_comprobantes_mensuales_envios_v1").select("id,cliente_id,archivo_sha256,referencia_externa,estado,codigo").eq("id",d.reporte_id).eq("cliente_id",cid).single();
      const row=q.data;
      if(!row)return res({ok:false,error:"No se encontró el reporte."},404);
      const ref="privado:"+row.id;
      if(row.referencia_externa!==ref&&row.codigo!=="PRIVADO_POR_VERIFICAR")return res({ok:true,historico:true});
      const path=cid+"/"+row.id+"/"+row.archivo_sha256;
      const signed=await sb.storage.from("goxion-mensual-privado").createSignedUrl(path,90);
      if(!signed.data?.signedUrl)return res({ok:false,error:"Archivo pendiente de recuperación. No acredites sin comprobar el depósito."},409);
      if(d.conciliar===true&&row.estado==="incierto"){
        const fin=await sb.rpc("goxion_comprobante_mensual_resolver_v1",{p_cliente:cid,p_id:row.id,p_estado:"confirmado",p_ref:ref,p_codigo:null});
        if(!fin.data?.ok)return res({ok:false,error:"Revisa la recepción antes de continuar."},409);
      }
      return res({ok:true,url:signed.data.signedUrl});
    }
    if(accion==="tomar_pedido"){
      const ref=String(d.referencia||"");
      if(!ref.trim()||ref.length>160)return res({ok:false,error:"Referencia inválida"},400);
      const r=await sb.rpc("goxion_tomar_pedido_v1",{ref});
      if(r.error)throw r.error;
      return res({ok:true,tomado:r.data});
    }
    if(accion==="marcar_notificaciones_leidas"){const ids=Array.isArray(d.ids)?d.ids:[]; let q=sb.from("notificaciones_admin").update({leida:true}); if(ids.length)q=q.in("id",ids); else q=q.eq("leida",false); const r=await q; if(r.error)throw r.error; return res({ok:true});}
    if(accion==="eliminar_notificaciones"){const ids=Array.isArray(d.ids)?[...new Set(d.ids.map(String).filter(Boolean))]:[]; if(!ids.length)return res({ok:false,error:"No hay notificaciones para eliminar"},400); const q=await sb.from("notificaciones_admin").delete().in("id",ids).select("id"); if(q.error)throw q.error; return res({ok:true,accion,eliminadas:q.data?.length??0});}

    if(accion==="guardar_referido_inteligente"){
      if(!cid)return res({ok:false,error:"Falta cliente_id"},400);
      const servicios=Array.isArray(d.servicios)?[...new Set(d.servicios.map(String).map((x:string)=>x.trim()).filter(Boolean))]:[];
      const fechaInicio=String(d.fecha_inicio||new Date().toISOString().slice(0,10));
      const plataformas=servicios.length;
      const ex=await referidoActivo();
      const nombre=String(d.nombre??ex?.nombre??"").trim();
      const payload={cliente_id:cid,nombre,plataformas,servicios,fecha_inicio:fechaInicio,progreso_pausado:plataformas<2,activo:true};

      // Un referido inactivo con el mismo nombre puede existir por una
      // activación anterior. Reutilizarlo evita violar uq_referido_cliente_nombre
      // y conserva el historial en lugar de crear filas duplicadas.
      const prev=await sb.from("referidos")
        .select("*")
        .eq("cliente_id",cid)
        .eq("nombre",nombre)
        .order("created_at",{ascending:false})
        .limit(1)
        .maybeSingle();
      if(prev.error)throw prev.error;

      let r:any;
      if(ex?.id && prev.data?.id && String(prev.data.id)!==String(ex.id)){
        const off=await sb.from("referidos").update({activo:false}).eq("id",ex.id);
        if(off.error)throw off.error;
        r=await sb.from("referidos").update(payload).eq("id",prev.data.id).select().single();
      }else if(ex?.id){
        r=await sb.from("referidos").update(payload).eq("id",ex.id).select().single();
      }else if(prev.data?.id){
        r=await sb.from("referidos").update(payload).eq("id",prev.data.id).select().single();
      }else{
        r=await sb.from("referidos").insert(payload).select().single();
      }
      if(r.error)throw r.error;
      return res({ok:true,referido:r.data,servicios_total:servicios.length});
    }
    if(accion==="reiniciar_referido_inteligente"){
      if(!cid)return res({ok:false,error:"Falta cliente_id"},400); const r0=await referidoActivo(); if(!r0)return res({ok:false,error:"No hay referido activo"},404); const servicios=Array.isArray(r0.servicios)?r0.servicios:[]; const hoy=new Date().toISOString().slice(0,10);
      const r=await sb.from("referidos").update({fecha_inicio:hoy,meses:0,meses_override:null,beneficio_reclamado:false,beneficio_reclamado_at:null,progreso_pausado:servicios.length<2}).eq("id",r0.id).select().single(); if(r.error)throw r.error; return res({ok:true,referido:r.data,meses_efectivos:0});
    }
    if(accion==="eliminar_referido_inteligente"){if(!cid)return res({ok:false,error:"Falta cliente_id"},400); const r0=await referidoActivo(); if(!r0)return res({ok:true}); const q=await sb.from("referidos").update({activo:false}).eq("id",r0.id); if(q.error)throw q.error; return res({ok:true});}
    if(accion==="ajustar_meses_referido"){
      if(!cid)return res({ok:false,error:"Falta cliente_id"},400); const r0=await referidoActivo(); if(!r0)return res({ok:false,error:"No hay referido activo"},404);
      const base=r0.meses_override===null||r0.meses_override===undefined?mesesAuto(r0.fecha_inicio):clamp3(r0.meses_override); const nuevo=clamp3(base+num(d.delta)); const q=await sb.from("referidos").update({meses_override:nuevo,meses:nuevo}).eq("id",r0.id).select().single(); if(q.error)throw q.error; return res({ok:true,referido:q.data,meses_efectivos:nuevo,modo:"manual"});
    }
    if(accion==="modo_automatico_referido"){
      if(!cid)return res({ok:false,error:"Falta cliente_id"},400); const r0=await referidoActivo(); if(!r0)return res({ok:false,error:"No hay referido activo"},404); const efectivo=mesesAuto(r0.fecha_inicio); const q=await sb.from("referidos").update({meses_override:null,meses:efectivo}).eq("id",r0.id).select().single(); if(q.error)throw q.error; return res({ok:true,referido:q.data,meses_efectivos:efectivo,modo:"automatico"});
    }

    return res({ok:false,error:`Acción no reconocida: ${accion}`},400);
  }catch(e){console.error(e);const message=e instanceof Error?e.message:(e&&typeof e==="object"&&"message" in e?String((e as any).message):"No fue posible realizar la operación");return res({ok:false,error:message},500)}
});