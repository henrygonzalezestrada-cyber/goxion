import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type, x-client-token",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

function respuesta(body: Record<string, unknown>, status = 200) {
  return new Response(JSON.stringify(body), { status, headers: { ...corsHeaders, "Content-Type": "application/json" } });
}

function base64Url(data: Uint8Array) {
  let binary = "";
  for (const byte of data) binary += String.fromCharCode(byte);
  return btoa(binary).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/g, "");
}

async function firmar(texto: string, secreto: string) {
  const key = await crypto.subtle.importKey("raw", new TextEncoder().encode(secreto), { name: "HMAC", hash: "SHA-256" }, false, ["sign"]);
  const sig = await crypto.subtle.sign("HMAC", key, new TextEncoder().encode(texto));
  return base64Url(new Uint8Array(sig));
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "POST") return respuesta({ ok: false, error: "Método no permitido" }, 405);

  try {
    const { nombre, pin } = await req.json();
    const identificador = String(nombre ?? "").trim().toLowerCase();
    const codigo = String(pin ?? "").trim();

    if (!identificador || !/^\d{4}$/.test(codigo)) {
      return respuesta({ ok: false, error: "Nombre o PIN incorrecto" }, 400);
    }

    const supabaseUrl = Deno.env.get("SUPABASE_URL");
    const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
    if (!supabaseUrl || !serviceRoleKey) throw new Error("Configuración interna incompleta");

    const supabase = createClient(supabaseUrl, serviceRoleKey, { auth: { persistSession: false, autoRefreshToken: false } });
    const desde = new Date(Date.now() - 15 * 60 * 1000).toISOString();
    const { count, error: intentosError } = await supabase.from("intentos_login").select("*", { count: "exact", head: true }).eq("identificador", identificador).eq("exitoso", false).gte("creado_en", desde);
    if (intentosError) throw intentosError;
    if ((count ?? 0) >= 5) return respuesta({ ok: false, error: "Demasiados intentos. Intenta nuevamente en unos minutos." }, 429);

    const { data, error } = await supabase.rpc("validar_login_goxion", { p_identificador: identificador, p_pin: codigo });
    if (error) throw error;
    const cliente = Array.isArray(data) ? data[0] : data;

    if (!cliente) {
      await supabase.from("intentos_login").insert({ identificador, exitoso: false });
      return respuesta({ ok: false, error: "Nombre o PIN incorrecto" }, 401);
    }

    if (String(cliente.estado || "").toLowerCase() === "suspendido") {
      await supabase.from("intentos_login").insert({ identificador, exitoso: true });
      return respuesta({ ok: false, error: "Tu espacio se encuentra suspendido. Contacta a soporte para reactivarlo." }, 403);
    }

    await supabase.from("intentos_login").insert({ identificador, exitoso: true });

    const ahora = Math.floor(Date.now() / 1000);
    const payload = { role: "goxion_client", cliente_id: cliente.id, clave: cliente.clave, iat: ahora, exp: ahora + 30 * 24 * 60 * 60 };
    const encoded = base64Url(new TextEncoder().encode(JSON.stringify(payload)));
    const firma = await firmar(encoded, serviceRoleKey);
    const session_token = `${encoded}.${firma}`;

    // No bloquear el acceso si la bandeja está temporalmente indisponible.
    try {
      const aviso = await supabase.from("notificaciones_admin").insert({
        cliente_id:cliente.id, cliente_nombre:cliente.nombre, tipo:"acceso_confirmado", titulo:"Nuevo inicio de sesión",
        mensaje:"Acceso confirmado en Mi Espacio.", leida:false
      });
      if(aviso.error)console.warn("No se pudo guardar el aviso de acceso");
    } catch {console.warn("Bandeja temporalmente no disponible")}
    return respuesta({ ok: true, session_token, expires_in: 2592000, cliente: { id: cliente.id, clave: cliente.clave, folio: cliente.folio, nombre: cliente.nombre, estado: cliente.estado, dia_pago: cliente.dia_pago } });
  } catch (error) {
    console.error(error);
    return respuesta({ ok: false, error: "No fue posible procesar el acceso." }, 500);
  }
});