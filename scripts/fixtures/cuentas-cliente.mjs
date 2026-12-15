import { financialDay as today } from './reloj-financiero.mjs';

const uuid = n => '00000000-0000-4000-8000-' + String(n).padStart(12,'0');
export const clientId = uuid(1);
const source = 'supabase:goxion_hibrido_contrato_unico_v1';
const period = today.slice(0,7) + '-01';
const offset = days => new Date(Date.parse(today + 'T12:00:00Z') + days * 86400000).toISOString().slice(0,10);
export const future = offset(5);

export const accounts = [
  {key:'mensual', ordinary:5000},
  {key:'varios', ordinary:12000, multiple:true},
  {key:'al-corriente', ordinary:0, settled:true},
  {key:'vencido', ordinary:5500, overdue:true},
  {key:'prorroga', ordinary:5000, extension:true},
  {key:'revision', ordinary:5000, review:true},
  {key:'abono-mensual', ordinary:3000, partial:true},
  {key:'sin-lectura', ordinary:0, invalid:true, unavailable:true},
  {key:'abono-paquete', name:'paquete por liquidar', ordinary:0, pack:5900, due:5900},
  {key:'mixto', name:'mensualidad y paquete', ordinary:5000, pack:9900, due:14900},
  {key:'b2-mixto', name:'B2 con saldo futuro', ordinary:10000, ordinaryDue:4000, pack:9900, due:13900},
  {key:'b2-futuro', ordinary:6000, ordinaryDue:0, pack:9900},
  {key:'b2-sin-exigible', name:'B2 sin importe exigible verificado', ordinary:10000, ordinaryDue:4000, pack:9900, invalid:true, missingDue:true},
  {key:'b2-cotizacion-distinta', ordinary:10000, ordinaryDue:4000, pack:9900, quoteMismatch:true},
  {key:'cubierto', name:'paquete cubierto', ordinary:0, pack:0, due:0},
  {key:'incoherente', name:'lectura contradictoria', ordinary:0, pack:5900, invalid:true},
  {key:'combo', ordinary:0, pack:24785, combo:true},
  {key:'b2-periodos', ordinary:16170, ordinaryDue:11270, periods:2, pack:9900},
  {key:'prorroga-mixta', ordinary:5000, pack:9900, extension:true},
  {key:'vencido-mixto', ordinary:5500, pack:9900, overdue:true},
  {key:'revision-mixta', ordinary:5000, pack:9900, review:true},
];

export function accountReads(scenario) {
  const {ordinary, ordinaryDue, pack = 0} = scenario;
  const hasPackage = scenario.pack !== undefined;
  const b2 = ordinaryDue !== undefined;
  const oldPeriod = '2026-11-01';
  const settled = ordinary === 0;
  const dueDate = scenario.overdue ? offset(-3) : today;
  const status = settled ? 'pagado' : scenario.overdue ? 'vencido' : 'pendiente';
  const client = {id:clientId, clave:'qa-prepago', nombre:'Cuenta de prueba', folio:'QA-P',
    estado:status, dia_pago:12, periodo_pendiente:period, pago_en_revision:!!scenario.review};
  if (scenario.partial) client.pago_revision_estado = 'incompleto';
  const service = (n,nombre,monto) => ({id:uuid(n), cliente_id:clientId, servicio_id:uuid(n+10), nombre,monto,activo:true});
  const contracts = [];
  if (ordinary || !hasPackage) contracts.push(service(3,'Netflix Premium',scenario.multiple?50:scenario.partial||settled?50:ordinary/100));
  if (scenario.multiple) contracts.push(service(9,'Disney+ Premium',70));
  if (hasPackage) contracts.push(service(4,'Prime Video',45));
  if (scenario.combo) contracts.push(service(5,'Microsoft 365',99));
  const months = scenario.combo ? 5 : 3;
  const renewal = new Date(today+'T12:00:00Z');
  renewal.setUTCMonth(renewal.getUTCMonth()+months);
  const coverage = renewal.toISOString().slice(0,10);
  const row = {adquisicion_id:uuid(8),cliente_id:clientId,contratos:scenario.combo?[uuid(4),uuid(5)]:[uuid(4)],
    nombre:scenario.combo?'Combo Estudio':'Prime Video',fecha_contratacion:today,meses_por_paquete:months,
    precio_paquete_centavos:scenario.combo?24785:9900,exigible_hoy_centavos:pack,
    cobertura_pagada_hasta:pack?null:coverage,proximo_cobro:pack?today:coverage};
  const mode = b2 ? 'obligaciones_b2' : 'global_legacy';
  const accountPeriod = scenario.periods===2 ? oldPeriod : period;
  const state = {ok:true,publicable:true,codigo:b2?'B2_VERIFICADO':'GLOBAL_VERIFICADO',cliente_id:clientId,
    fuente_saldo:mode,fuente_financiera:source,contrato_financiero:{modo:'oficial',version:'2.0',motor:'hibrido',contabilidad:mode},
    periodo:accountPeriod,fecha_calculo:today,fecha_corte:dueDate,estado:status,esta_pagado_periodo:settled,
    total_actual:ordinary/100,total_pendiente_centavos:ordinary,subtotal:ordinary/100,pago_en_revision:!!scenario.review,
    desglose:[],prepagos:hasPackage?[row]:[],total_ordinario_centavos:ordinary,total_con_prepagos_centavos:ordinary+pack+(scenario.invalid&&!scenario.missingDue?1:0),
    total_prepago_pendiente_centavos:pack};
  const agreement = scenario.extension ? {activo:true,estado:'aprobado',fecha_pactada:future} : null;
  if (agreement) Object.assign(state,{acuerdo_cobro:agreement,prorroga_confirmada:true,fecha_pactada:future,prorroga:{acuerdo:agreement}});
  if (scenario.partial) Object.assign(state,{pago_incompleto:true,subtotal:50,desglose:[{tipo:'subtotal',concepto:'Subtotal',monto:50},{tipo:'abono',concepto:'Abono acreditado',monto:-20},{tipo:'total',concepto:'Pendiente',monto:30}]});
  const charge = (n,centavos,vence,cycle,mes,fee=0) => ({cargo_id:uuid(20+n),ciclo_id:uuid(cycle),cliente_servicio_id:uuid(3),acceso_id:uuid(25+n),periodo:mes,
    servicio:'Netflix Premium',ordinal:n+1,vence,total_centavos:centavos,base_centavos:centavos-fee,principal_centavos:centavos-fee,
    mora_centavos:fee,descuento_centavos:0,abono_pagado_centavos:0,pagado:false});
  const cargos = !b2?[]:scenario.periods===2?[charge(0,6370,'2026-11-30',19,oldPeriod,1470),charge(1,4900,today,18,period),charge(2,4900,future,18,period)]:
    [charge(0,ordinaryDue,today,19,period),charge(1,ordinary-ordinaryDue,future,19,period)].filter(r=>r.total_centavos>0);
  if (b2) Object.assign(state,{modo_cobro:'b2',periodos_abiertos:scenario.periods||1,total_exigible_centavos:ordinaryDue,obligaciones:cargos});
  if(scenario.missingDue)delete state.total_exigible_centavos;
  const quote = {ok:true,cliente_id:clientId,ciclo_id:uuid(19),periodo:accountPeriod,cobrable:true,periodos_abiertos:scenario.periods||1,
    permite_pago_total:scenario.periods!==2,total_pendiente_centavos:ordinary,total_exigible_centavos:scenario.quoteMismatch?ordinary:ordinaryDue,cargos};
  const payments = scenario.settled||scenario.partial ? [{id:uuid(97),fecha:today,periodo:period,estado:scenario.partial?'abono':'pagado',monto:scenario.partial?20:50}] : [];
  const legacy = {...state};
  for (const key of ['prepagos','total_con_prepagos_centavos','total_ordinario_centavos','total_prepago_pendiente_centavos']) delete legacy[key];
  return (path,body) => {
    switch(path) {
      case 'login-admin': return {ok:true,token:'admin-local'};
      case 'admin-datos': return {ok:true,estado_financiero_fuente:source,estados_financieros:[state],clientes:[client],cliente_servicios:contracts,catalogo:[],pagos:payments,notificaciones:[]};
      case 'mi-espacio': return {ok:true,cliente:client,servicios:contracts,pagos:payments,catalogo:[],notificaciones:[]};
      case 'estado-financiero': return {ok:true,estado_financiero:scenario.unavailable?null:state};
      case 'estado-cuenta-beta': return {ok:true,estado_cuenta:scenario.unavailable?null:legacy};
      case 'estado-financiero-b2-beta': return {ok:true,modo:b2?'b2_multifecha':'global',calendario_financiero:b2&&body.accion==='mi_estado'?quote:null,acuerdo:agreement,fecha_servidor:today,puede_solicitar:false};
      case 'periodo-cobro': return {ok:true,periodo_pendiente:accountPeriod};
      default: return {ok:true,estado:'vigente',solicitudes:[],clientes:[],periodos:[],notificaciones:[],estados:[],compensaciones:[],reportes:[],accesos:[],entregas:[],novedades:[],movimientos:[],resultado:{ok:true}};
    }
  };
}
