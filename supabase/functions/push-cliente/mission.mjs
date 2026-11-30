// K4b: reserved two-task pilot, server-owned progress. No reward or financial write.
import {decode} from "./policy.mjs";
export const PILOT_TASKS="Activa tus avisos [PUSH_PILOTO_ACTIVAR]\nComparte tu experiencia [PUSH_PILOTO_FEEDBACK]";
const encoder=new TextEncoder();
const encode=bytes=>btoa(String.fromCharCode(...bytes)).replace(/\+/g,"-").replace(/\//g,"_").replace(/=+$/,"");
const check=r=>{if(r.error)throw Error("mission database");return r.data};
export async function pilotRound(sb,cid){
 const g=check(await sb.from("gamificacion").select("misiones_activas,descuento,tareas,misiones_version,cupon_ciclo,cupon_reclamado_ciclo").eq("cliente_id",cid).maybeSingle());
 return g?.misiones_activas===true&&g.tareas===PILOT_TASKS&&Number(g.descuento)===20&&Number(g.cupon_reclamado_ciclo)<Number(g.cupon_ciclo)?{version:Number(g.misiones_version),cycle:Number(g.cupon_ciclo)}:null;
}
export async function markPilot(sb,cid,round,index,origin){
 if(!round)return false;
 const line=PILOT_TASKS.split("\n")[index];
 if(!line||!(index===0&&origin==="push_activacion"||index===1&&["push_feedback_si","push_feedback_no"].includes(origin)))throw Error("mission");
 const row={cliente_id:cid,misiones_version:round.version,mision_index:index,mision_key:line,tipo:line.match(/\[([^\]]+)\]$/)[1],origen:origin};
 const inserted=check(await sb.from("cliente_misiones_progreso").upsert(row,{onConflict:"cliente_id,misiones_version,mision_index",ignoreDuplicates:true}).select("mision_index"));
 return Array.isArray(inserted)&&inserted.length>0;
}
// Official marks only through the private, atomic campaign RPC.
export async function officialRound(sb,cid){
 const r=check(await sb.rpc("goxion_push_campaign_state",{p_cliente_id:cid}));
 return r?.active===true?{version:Number(r.version),cycle:Number(r.cycle),campaignId:r.campaignId}:null;
}
export async function markOfficial(sb,cid,round,index,origin,deviceId=null){
 if(!round?.campaignId)return false;
 return check(await sb.rpc("goxion_push_campaign_mark",{p_cliente_id:cid,p_campaign:round.campaignId,p_version:round.version,p_cycle:round.cycle,p_index:index,p_origin:origin,p_device:deviceId}))===true;
}
export async function signTest(secret,cid,deviceId,round,now=Date.now()){
 const p=encode(encoder.encode(JSON.stringify({role:"goxion_push_test_receipt",cid,deviceId,version:round.version,cycle:round.cycle,...(round.campaignId?{campaignId:round.campaignId}:{}),exp:Math.floor(now/1000)+7*86400})));
 const key=await crypto.subtle.importKey("raw",encoder.encode(secret),{name:"HMAC",hash:"SHA-256"},false,["sign"]);
 return p+"."+encode(new Uint8Array(await crypto.subtle.sign("HMAC",key,encoder.encode(p))));
}
export async function verifyTest(secret,receipt,cid,deviceId,round,now=Date.now()){
 if(!round||typeof receipt!=="string"||receipt.length>2048||!/^[-_A-Za-z0-9]+\.[-_A-Za-z0-9]+$/.test(receipt))return false;
 try{
  const [p,s]=receipt.split("."),key=await crypto.subtle.importKey("raw",encoder.encode(secret),{name:"HMAC",hash:"SHA-256"},false,["verify"]);
  if(!await crypto.subtle.verify("HMAC",key,decode(s),encoder.encode(p)))return false;
  const j=JSON.parse(new TextDecoder().decode(decode(p)));
  return j.role==="goxion_push_test_receipt"&&j.cid===cid&&j.deviceId===deviceId&&j.version===round.version&&j.cycle===round.cycle&&j.campaignId===round.campaignId&&Number.isFinite(j.exp)&&j.exp>now/1000;
 }catch{return false}
}
