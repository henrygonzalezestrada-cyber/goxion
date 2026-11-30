// Sólo se llama después de validar la sesión, el cliente piloto y sus términos.
export async function reanudarPiloto(supabase, ronda, clienteId, tareas, solicitud) {
  const mismoCiclo = Number(ronda.cupon_ciclo) === solicitud.cupon_ciclo;
  const mismaVersion = Number(ronda.misiones_version) === solicitud.misiones_version;
  const pendiente = ronda.cupon_reclamado_ciclo != null && Number(ronda.cupon_reclamado_ciclo) < Number(ronda.cupon_ciclo);
  if (!mismoCiclo || !mismaVersion || !pendiente || ronda.tareas !== tareas || Number(ronda.descuento) !== 20) {
    return {ok:false, error:"Cambió la ronda del piloto. Vuelve a revisar la misión."};
  }
  if (ronda.misiones_activas === true) {
    return {ok:true, ya_activa:true, misiones_version:ronda.misiones_version, cupon_ciclo:ronda.cupon_ciclo};
  }
  // Mi Espacio identifica el progreso por versión. El cupón conserva su ciclo.
  const {data, error} = await supabase.from("gamificacion").update({misiones_activas:true})
    .eq("id", ronda.id).eq("cliente_id", clienteId).eq("misiones_activas", false)
    .eq("tareas", tareas).eq("descuento", 20).eq("misiones_version", ronda.misiones_version)
    .eq("cupon_ciclo", ronda.cupon_ciclo).eq("cupon_reclamado_ciclo", ronda.cupon_reclamado_ciclo)
    .select("misiones_version,cupon_ciclo").maybeSingle();
  if (error) throw error;
  if (!data) return {ok:false, error:"La ronda cambió mientras la revisabas. Vuelve a abrir la selección."};
  return {ok:true, reanudada:true, ...data};
}
