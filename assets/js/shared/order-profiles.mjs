// Shared by the future order handler and the two interfaces.
// Assign policy keys from trusted catalog data, never infer them from display names.
const lengths=new Map([["netflix",4],["disney-plus",4],["hbo-max-adult",4],["prime-video",5]]);
export function pinDigits(policy) {
  if (!lengths.has(policy)) throw new RangeError("Falta configurar el tipo de perfil");
  return lengths.get(policy);
}
// units contains only protected profiles. Each unit has its own stable id.
// Return field errors only. Never copy PINs into response objects or logs.
export function validateProfiles(units, profiles) {
  const expected=new Set();
  const errors=[];
  for (const {id,policy} of units) {
    if (typeof id!=="string" || !id.trim() || expected.has(id)) throw new RangeError("Identificador de acceso inválido");
    expected.add(id);
    const digits=pinDigits(policy);
    const profile=profiles.get(id);
    if (typeof profile?.name!=="string" || !profile.name.trim()) errors.push({id,field:"name"});
    if (typeof profile?.pin!=="string" || profile.pin.length!==digits || /[^0-9]/.test(profile.pin)) errors.push({id,field:"pin",digits});
  }
  for(const id of profiles.keys()) if(!expected.has(id)) throw new RangeError("Perfil fuera del pedido");
  return errors;
}
export function receiptText(firstResponseWindow) {
  const estimate=firstResponseWindow?.trim();
  return "Recibimos tu solicitud. Nuestro equipo revisará la disponibilidad y preparará tu perfil si hay cupo. "+
    (estimate ? "Tiempo estimado para la primera respuesta: "+estimate+"." : "Te avisaremos cuando revisemos tu pedido.");
}
