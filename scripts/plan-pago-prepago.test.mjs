import assert from "node:assert/strict";
import {planPagoPrepago} from "../docs/edge/plan-pago-prepago-v1.mjs";
const id="11111111-1111-4111-8111-111111111111",vals=new Map([["11111111-1111-4111-8111-111111111111",4000],["22222222-2222-4222-8222-222222222222",4000],["33333333-3333-4333-8333-333333333333",2000],["44444444-4444-4444-8444-444444444444",9900]]);
const quote=async(periodo,sel)=>{let asignaciones=sel.map(s=>({...s,monto_centavos:vals.get(s.origen_id),saldo_esperado_centavos:vals.get(s.origen_id)}));let total=asignaciones.reduce((n,x)=>n+x.monto_centavos,0),pp=asignaciones.filter(x=>x.origen_tipo==="prepago").reduce((n,x)=>n+x.monto_centavos,0);return {ok:true,cliente_id:id,periodo,monto_centavos:total,prepago_centavos:pp,ordinario_centavos:total-pp,asignaciones}};
const cases=[
  {
    "name": "mensual $139",
    "v": {
      "ok": true,
      "publicable": true,
      "cliente_id": "11111111-1111-4111-8111-111111111111",
      "fecha_calculo": "2026-12-15",
      "periodo": "2026-12-01",
      "fuente_saldo": "global_legacy",
      "total_pendiente_centavos": 4000,
      "total_ordinario_centavos": 4000,
      "total_con_prepagos_centavos": 13900,
      "total_prepago_pendiente_centavos": 9900,
      "prepagos": [
        {
          "cliente_id": "11111111-1111-4111-8111-111111111111",
          "adquisicion_id": "44444444-4444-4444-8444-444444444444",
          "proximo_cobro": "2026-12-15",
          "exigible_hoy_centavos": 9900
        }
      ]
    }
  },
  {
    "name": "B2 excluye futuro",
    "v": {
      "ok": true,
      "publicable": true,
      "cliente_id": "11111111-1111-4111-8111-111111111111",
      "fecha_calculo": "2026-12-15",
      "periodo": "2026-12-01",
      "fuente_saldo": "obligaciones_b2",
      "total_pendiente_centavos": 6000,
      "total_ordinario_centavos": 6000,
      "total_con_prepagos_centavos": 15900,
      "total_prepago_pendiente_centavos": 9900,
      "prepagos": [
        {
          "cliente_id": "11111111-1111-4111-8111-111111111111",
          "adquisicion_id": "44444444-4444-4444-8444-444444444444",
          "proximo_cobro": "2026-12-15",
          "exigible_hoy_centavos": 9900
        }
      ],
      "total_exigible_centavos": 4000,
      "obligaciones": [
        {
          "cargo_id": "22222222-2222-4222-8222-222222222222",
          "periodo": "2026-12-01",
          "vence": "2026-12-15",
          "total_centavos": 4000,
          "pagado": false,
          "mora_centavos": 0
        },
        {
          "cargo_id": "33333333-3333-4333-8333-333333333333",
          "periodo": "2027-01-01",
          "vence": "2027-01-15",
          "total_centavos": 2000,
          "pagado": false,
          "mora_centavos": 0
        }
      ]
    }
  },
  {
    "name": "B2 dos periodos",
    "v": {
      "ok": true,
      "publicable": true,
      "cliente_id": "11111111-1111-4111-8111-111111111111",
      "fecha_calculo": "2026-12-15",
      "periodo": "2026-12-01",
      "fuente_saldo": "obligaciones_b2",
      "total_pendiente_centavos": 6000,
      "total_ordinario_centavos": 6000,
      "total_con_prepagos_centavos": 15900,
      "total_prepago_pendiente_centavos": 9900,
      "prepagos": [
        {
          "cliente_id": "11111111-1111-4111-8111-111111111111",
          "adquisicion_id": "44444444-4444-4444-8444-444444444444",
          "proximo_cobro": "2026-12-15",
          "exigible_hoy_centavos": 9900
        }
      ],
      "total_exigible_centavos": 6000,
      "obligaciones": [
        {
          "cargo_id": "22222222-2222-4222-8222-222222222222",
          "periodo": "2026-12-01",
          "vence": "2026-12-15",
          "total_centavos": 4000,
          "pagado": false,
          "mora_centavos": 0
        },
        {
          "cargo_id": "33333333-3333-4333-8333-333333333333",
          "periodo": "2026-11-01",
          "vence": "2026-11-15",
          "total_centavos": 2000,
          "pagado": false,
          "mora_centavos": 0
        }
      ]
    }
  },
  {
    "name": "prórroga no exigible",
    "v": {
      "ok": true,
      "publicable": true,
      "cliente_id": "11111111-1111-4111-8111-111111111111",
      "fecha_calculo": "2026-12-15",
      "periodo": "2026-12-01",
      "fuente_saldo": "obligaciones_b2",
      "total_pendiente_centavos": 6000,
      "total_ordinario_centavos": 6000,
      "total_con_prepagos_centavos": 15900,
      "total_prepago_pendiente_centavos": 9900,
      "prepagos": [
        {
          "cliente_id": "11111111-1111-4111-8111-111111111111",
          "adquisicion_id": "44444444-4444-4444-8444-444444444444",
          "proximo_cobro": "2026-12-15",
          "exigible_hoy_centavos": 9900
        }
      ],
      "total_exigible_centavos": 0,
      "obligaciones": [
        {
          "cargo_id": "22222222-2222-4222-8222-222222222222",
          "periodo": "2026-12-01",
          "vence": "2026-12-15",
          "total_centavos": 4000,
          "pagado": false,
          "mora_centavos": 0,
          "prorroga_estado": "aprobada",
          "fecha_pactada": "2026-12-20"
        },
        {
          "cargo_id": "33333333-3333-4333-8333-333333333333",
          "periodo": "2027-01-01",
          "vence": "2027-01-15",
          "total_centavos": 2000,
          "pagado": false,
          "mora_centavos": 0
        }
      ]
    }
  },
  {
    "name": "paquete en otro periodo",
    "v": {
      "ok": true,
      "publicable": true,
      "cliente_id": "11111111-1111-4111-8111-111111111111",
      "fecha_calculo": "2026-12-15",
      "periodo": "2026-12-01",
      "fuente_saldo": "global_legacy",
      "total_pendiente_centavos": 4000,
      "total_ordinario_centavos": 4000,
      "total_con_prepagos_centavos": 13900,
      "total_prepago_pendiente_centavos": 9900,
      "prepagos": [
        {
          "cliente_id": "11111111-1111-4111-8111-111111111111",
          "adquisicion_id": "44444444-4444-4444-8444-444444444444",
          "proximo_cobro": "2026-11-20",
          "exigible_hoy_centavos": 9900
        }
      ]
    }
  },
  {
    "name": "importe discrepante",
    "v": {
      "ok": true,
      "publicable": true,
      "cliente_id": "11111111-1111-4111-8111-111111111111",
      "fecha_calculo": "2026-12-15",
      "periodo": "2026-12-01",
      "fuente_saldo": "global_legacy",
      "total_pendiente_centavos": 4000,
      "total_ordinario_centavos": 4000,
      "total_con_prepagos_centavos": 13900,
      "total_prepago_pendiente_centavos": 9900,
      "prepagos": [
        {
          "cliente_id": "11111111-1111-4111-8111-111111111111",
          "adquisicion_id": "44444444-4444-4444-8444-444444444444",
          "proximo_cobro": "2026-12-15",
          "exigible_hoy_centavos": 9900
        }
      ]
    }
  },
  {
    "name": "cargos duplicados",
    "v": {
      "ok": true,
      "publicable": true,
      "cliente_id": "11111111-1111-4111-8111-111111111111",
      "fecha_calculo": "2026-12-15",
      "periodo": "2026-12-01",
      "fuente_saldo": "obligaciones_b2",
      "total_pendiente_centavos": 6000,
      "total_ordinario_centavos": 6000,
      "total_con_prepagos_centavos": 15900,
      "total_prepago_pendiente_centavos": 9900,
      "prepagos": [
        {
          "cliente_id": "11111111-1111-4111-8111-111111111111",
          "adquisicion_id": "44444444-4444-4444-8444-444444444444",
          "proximo_cobro": "2026-12-15",
          "exigible_hoy_centavos": 9900
        }
      ],
      "total_exigible_centavos": 4000,
      "obligaciones": [
        {
          "cargo_id": "22222222-2222-4222-8222-222222222222",
          "periodo": "2026-12-01",
          "vence": "2026-12-15",
          "total_centavos": 4000,
          "pagado": false,
          "mora_centavos": 0
        },
        {
          "cargo_id": "22222222-2222-4222-8222-222222222222",
          "periodo": "2026-12-01",
          "vence": "2026-12-15",
          "total_centavos": 4000,
          "pagado": false,
          "mora_centavos": 0
        }
      ]
    }
  },
  {
    "name": "en revisión",
    "v": {
      "ok": true,
      "publicable": true,
      "cliente_id": "11111111-1111-4111-8111-111111111111",
      "fecha_calculo": "2026-12-15",
      "periodo": "2026-12-01",
      "fuente_saldo": "global_legacy",
      "total_pendiente_centavos": 4000,
      "total_ordinario_centavos": 4000,
      "total_con_prepagos_centavos": 13900,
      "total_prepago_pendiente_centavos": 9900,
      "prepagos": [
        {
          "cliente_id": "11111111-1111-4111-8111-111111111111",
          "adquisicion_id": "44444444-4444-4444-8444-444444444444",
          "proximo_cobro": "2026-12-15",
          "exigible_hoy_centavos": 9900
        }
      ],
      "pago_en_revision": true
    }
  },
  {
    "name": "cuenta ajena",
    "v": {
      "ok": true,
      "publicable": true,
      "cliente_id": "22222222-2222-4222-8222-222222222222",
      "fecha_calculo": "2026-12-15",
      "periodo": "2026-12-01",
      "fuente_saldo": "global_legacy",
      "total_pendiente_centavos": 4000,
      "total_ordinario_centavos": 4000,
      "total_con_prepagos_centavos": 13900,
      "total_prepago_pendiente_centavos": 9900,
      "prepagos": [
        {
          "cliente_id": "11111111-1111-4111-8111-111111111111",
          "adquisicion_id": "44444444-4444-4444-8444-444444444444",
          "proximo_cobro": "2026-12-15",
          "exigible_hoy_centavos": 9900
        }
      ]
    }
  }
];
const predicates=[x=>x.ok&&x.periodos.length===1&&x.periodos[0].monto_centavos===13900,
x=>x.ok&&x.periodos.length===1&&x.total_exigible_centavos===13900&&x.periodos[0].seleccion.length===2,
x=>x.ok&&x.periodos.length===2&&x.periodos[0].monto_centavos===2000&&x.periodos[1].monto_centavos===13900,
x=>x.ok&&x.total_exigible_centavos===9900,
x=>x.ok&&x.periodos.length===2&&x.periodos[0].monto_centavos===9900&&x.periodos[1].monto_centavos===4000,
x=>!x.ok,
x=>!x.ok,
x=>!x.ok,
x=>!x.ok];
for(const [i,c] of cases.entries()){const q=i===5?async(p,s)=>({...await quote(p,s),monto_centavos:4000}):quote;assert.ok(predicates[i](await planPagoPrepago(c.v,id,q)),c.name)}
console.log("PASS: "+cases.length+" alcances de pago; sin datos ni operaciones reales.");
