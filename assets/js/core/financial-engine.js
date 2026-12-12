(() => {
  if (window.GOXION_FINANCIAL) return;

  const core = window.GOXION_CORE;
  if (!core) throw new Error('GOXION_CORE no disponible antes del motor financiero.');

  async function invoke(action, data, kind) {
    const isAdmin = kind === 'admin';
    const token = isAdmin ? core.getAdminToken() : core.getClientToken();
    const tokenHeader = isAdmin ? 'X-Admin-Token' : 'X-Client-Token';

    if (!token) {
      throw new Error(isAdmin
        ? 'Sesión administrativa no disponible.'
        : 'Sesión de cliente no disponible.');
    }

    const body = { accion: action, datos: data || {} };
    const reader = !isAdmin && action === 'mi_estado' && window.GOXION_FEED_READS;
    const response = reader?.request ? await reader.request(core.endpoint('estado-financiero'), body, token) : await core.request('estado-financiero', {
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify(body),
      token,
      tokenHeader,
      cache: 'no-store',
    });

    const { json } = await core.parseJSON(response);
    if (!response.ok || json?.ok !== true) {
      throw new Error(json?.error || 'No fue posible consultar el estado financiero.');
    }
    return json;
  }

  // Package amounts are returned separately from ordinary payment authorizations.
  // An absent projection is a legacy account. A contradictory projection needs reconciliation.
  function prepaidBalance(state, ordinary = state?.total_pendiente_centavos,
    ordinaryDue = state?.fuente_saldo === 'obligaciones_b2' && state.total_exigible_centavos !== undefined
      ? state.total_exigible_centavos : ordinary) {
    if (!state || !['prepagos','total_ordinario_centavos','total_prepago_pendiente_centavos','total_con_prepagos_centavos'].some(key => Object.hasOwn(state,key))) return undefined;
    const rows = state.prepagos;
    const packages = state.total_prepago_pendiente_centavos;
    const total = state.total_con_prepagos_centavos;
    const cents = value => Number.isSafeInteger(value) && value >= 0;
    if (![ordinary,ordinaryDue,packages,total].every(cents) || ordinaryDue > ordinary ||
        state.total_ordinario_centavos !== ordinary || ordinary + packages !== total || !Array.isArray(rows)) return null;
    const ids = new Set();
    let sum = 0;
    for (const row of rows) {
      if (!cents(row?.exigible_hoy_centavos) || (row.cliente_id && row.cliente_id !== state.cliente_id)) return null;
      if (row.adquisicion_id && ids.has(row.adquisicion_id)) return null;
      if (row.adquisicion_id) ids.add(row.adquisicion_id);
      sum += row.exigible_hoy_centavos;
    }
    if (sum !== packages) return null;
    return {rows, ordinary, packages, total, due: ordinaryDue + packages};
  }

  function selectCompatibleState(legacyState, financialState, expectedClientId = "", requireHybrid = false) {
    const legacy = legacyState && typeof legacyState === 'object' ? legacyState : null;
    const financial = financialState && typeof financialState === 'object' ? financialState : null;
    const expectedId = String(expectedClientId || '').trim();
    const money = value => Number.isFinite(Number(value)) && Number(value) >= 0;

    const validFinancial = Boolean(
      financial &&
      financial.fuente_financiera === 'supabase:goxion_estado_financiero' &&
      financial.contrato_financiero?.version === '1.1' &&
      financial.contrato_financiero?.modo === 'oficial' &&
      money(financial.subtotal) &&
      money(financial.total_actual) &&
      /^\d{4}-\d{2}/.test(String(financial.periodo || '')) &&
      (!expectedId || !financial.cliente_id || String(financial.cliente_id) === expectedId)
    );

    // Cuando se publica el contrato único, es la fuente autoritativa.
    // Nunca preferir un saldo heredado sólo porque discrepa con B2.
    const cents = Number(financial?.total_pendiente_centavos);
    const validHybrid = Boolean(financial && financial.ok === true &&
      financial.fuente_financiera === 'supabase:goxion_hibrido_contrato_unico_v1' &&
      financial.contrato_financiero?.modo === 'oficial' &&
      financial.publicable === true &&
      ['obligaciones_b2','global_legacy'].includes(financial.fuente_saldo) &&
      Number.isSafeInteger(cents) && cents >= 0 && prepaidBalance(financial) !== null &&
      money(financial.total_actual) &&
      Math.abs(Number(financial.total_actual)*100-cents)<0.5 &&
      /^\d{4}-\d{2}/.test(String(financial.periodo || '')) &&
      (!expectedId || String(financial.cliente_id || '') === expectedId));

    const fields = [
      ['periodo', value => String(value || ''), state => state?.periodo],
      ['estado', value => String(value || ''), state => state?.estado],
      ['subtotal', value => Number(value || 0), state => state?.subtotal],
      ['total_actual', value => Number(value || 0), state => state?.total_actual],
      ['pagos_efectivos', value => Number(value || 0), state => state?.lealtad?.pagos_efectivos],
      ['nivel_lealtad', value => Number(value || 0), state => state?.lealtad?.nivel],
      ['mora', value => Number(value || 0), state => state?.cargos?.mora],
      ['reactivacion', value => Number(value || 0), state => state?.cargos?.reactivacion],
      ['pago_en_revision', value => value === true, state => state?.pago_en_revision],
      ['pago_incompleto', value => value === true, state => state?.pago_incompleto],
    ];

    const differences = [];
    if (legacy && financial) {
      for (const [field, normalize, pick] of fields) {
        const a = normalize(pick(legacy));
        const b = normalize(pick(financial));
        if (typeof a === 'number' && typeof b === 'number') {
          if (Math.abs(a - b) >= 0.005) differences.push({ field, legacy:a, financial:b });
        } else if (a !== b) {
          differences.push({ field, legacy:a, financial:b });
        }
      }
    }

    const compared = Boolean(legacy && financial);
    const matches = compared ? differences.length === 0 : null;
    const useFinancial = validHybrid || (!requireHybrid && validFinancial && (!legacy || matches === true));
    // En modo oficial híbrido, si la cotización no concilia se informa
    // revisión, jamás una deuda alternativa ni se habilita cobro.
    const blockedState = {
      ok:false, cliente_id:expectedId, estado:'revision',
      estado_label:'Conciliación requerida',total_actual:null,
      subtotal:null,total_label:'Importe en revisión',
      fuente_financiera:'supabase:goxion_hibrido_contrato_unico_v1',
      fuente_saldo:'sin_conciliar',requiere_revision:true,
      permitir_pago_global:false,cobrable:false,publicable:false
    };
    const state = useFinancial ? financial
      : (requireHybrid ? blockedState : legacy);
    return {
      state,
      audit: {
        source: validHybrid ? 'hybrid-official'
          : (requireHybrid ? 'hybrid-blocked'
          : (useFinancial ? 'financial-v1'
          : (validFinancial && legacy && matches === false
            ? 'legacy-variance-fallback'
            : (legacy ? 'legacy-fallback' : 'none')))),
        financial_valid: validHybrid || validFinancial,
        compared,
        matches,
        differences
      }
    };
  }

  async function clientState() {
    const payload = await invoke('mi_estado', {}, 'client');
    return payload.estado_financiero || null;
  }

  async function adminState(clienteId) {
    const id = String(clienteId || '').trim();
    if (!id) throw new Error('Falta cliente_id.');
    const payload = await invoke('obtener_admin', { cliente_id: id }, 'admin');
    return payload.estado_financiero || null;
  }

  async function adminCompare() {
    return invoke('comparar_admin', {}, 'admin');
  }

  window.GOXION_FINANCIAL = Object.freeze({
    MODE: 'official',
    CONTRACT_VERSION: '1.1',
    clientState,
    adminState,
    adminCompare,
    selectCompatibleState,
    prepaidBalance,
  });
})();
