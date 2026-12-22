import { existsSync, readFileSync, readdirSync, statSync } from 'node:fs';
import { dirname, extname, join, normalize, relative, resolve } from 'node:path';
import { spawnSync } from 'node:child_process';
import { createHash } from 'node:crypto';

const ROOT = process.cwd();
const failures = [];
const editorRoot = join(ROOT, 'panel-admin', 'official');
const pageAssets = page => page === 'admin'
  ? {css:'panel-admin/styles.css', core:'./panel-admin/official/assets/js/core/', entry:'./panel-admin/app.js'}
  : {css:'assets/css/'+page+'.css', core:'./assets/js/core/', entry:'./assets/js/'+page+'/'};
const PAGES = ['index', 'ayuda', 'admin'];
// Comunicaciones es una superficie oficial de Gestión enlazada desde Admin.
// La verificación de su comportamiento permanece en test:comunicaciones.
const CANDIDATE = 'ayuda-espejo-feed-v2.html';
const QA_PAGES = ['ayuda-aceptacion-v2.html', 'index-aceptacion-v2.html', 'index-b2-aceptacion-v2.html'];
// Transición B autorizada: sólo estos dos destinos del mismo espejo; no son páginas oficiales.
const ACCOUNT_MIRROR_PAGES = ['index-espejo-transicion.html','preview/transicion-cuenta/preview/integracion-b2/index.html'];
const ALLOWED_ROOT_HTML = new Set([...PAGES.map((page) => page + '.html'), 'comunicaciones.html', CANDIDATE, ...QA_PAGES, ACCOUNT_MIRROR_PAGES[0]]);
// El rescate de arranque oficial es intencionalmente independiente de los
// recursos externos. Sólo se admite esta copia exacta, no cualquier script inline.
const APPROVED_SPLASH_RESCUE = '74b4605b27413d8f9f71890a30e060f1c167ce63f4e0ccd9ef7538bca429a6a7';

function fail(message) {
  failures.push(message);
}

function walk(directory) {
  if (!existsSync(directory)) return [];
  const output = [];
  for (const name of readdirSync(directory)) {
    const absolute = join(directory, name);
    if (statSync(absolute).isDirectory()) output.push(...walk(absolute));
    else output.push(absolute);
  }
  return output;
}

function repoRelative(absolute) {
  return relative(ROOT, absolute).replace(/\\/g, '/');
}

function localReferencePath(fromFile, reference) {
  const clean = String(reference || '').trim();
  if (
    !clean ||
    clean.startsWith('#') ||
    /^(?:https?:|mailto:|tel:|data:|javascript:|blob:)/i.test(clean)
  ) {
    return null;
  }

  const withoutQuery = clean.split('#')[0].split('?')[0];
  if (!withoutQuery) return null;

  const absolute = withoutQuery.startsWith('/')
    ? resolve(ROOT, '.' + withoutQuery)
    : resolve(dirname(fromFile), withoutQuery);

  const normalizedRoot = normalize(ROOT + '/');
  const normalizedAbsolute = normalize(absolute);
  if (!normalizedAbsolute.startsWith(normalizedRoot) && normalizedAbsolute !== normalize(ROOT)) {
    return null;
  }
  return absolute;
}

// Root HTML must stay limited to enumerated production and approved QA surfaces.
for (const name of readdirSync(ROOT)) {
  const absolute = join(ROOT, name);
  if (statSync(absolute).isFile() && extname(name).toLowerCase() === '.html' && !ALLOWED_ROOT_HTML.has(name)) {
    fail('HTML huérfano en raíz: ' + name);
  }
}

// Los candidatos aprobados no son nuevas superficies oficiales. Verificar
// exclusión de buscadores, guardia QA y aislamiento de origen sin relajar PAGES.
for (const name of [CANDIDATE, ...QA_PAGES]) {
  const htmlPath = join(ROOT, name);
  if (!existsSync(htmlPath)) { fail('Falta candidato registrado: ' + name); continue; }
  const html = readFileSync(htmlPath, 'utf8');
  if (!/<meta\s+name="robots"\s+content="noindex,nofollow"/i.test(html)) {
    fail(name + ': falta noindex,nofollow.');
  }
  const qa = QA_PAGES.includes(name);
  const guardAt = html.indexOf('./preview/mi-espacio-v2/aceptacion/guard.js');
  if (qa) {
    const csp = html.match(/<meta[^>]*http-equiv="Content-Security-Policy"[^>]*>/i)?.[0] || '';
    if (guardAt < 0 || !csp.includes('https://nsvybyvvdpdgbgtvydfb.supabase.co') || csp.includes('hmpevcwodcgbkviarfic.supabase.co')) {
      fail(name + ': falta aislamiento QA de guardia/origen.');
    }
    const scripts = [...html.matchAll(/<script\b[^>]*>/gi)];
    if (!scripts[0]?.[0].includes('/aceptacion/guard.js')) fail(name + ': guardia QA no es el primer script.');
  } else if (guardAt >= 0 || html.includes('/aceptacion/data.js')) {
    fail(name + ': el espejo no debe incorporar el runtime QA.');
  }
  if (name.startsWith('ayuda-') && !(html.includes('data-gx-feed-performance') && html.includes('/official-feed-host.js'))) {
    fail(name + ': falta el contrato de continuidad/rendimiento del feed candidato.');
  }
  for (const match of html.matchAll(/\b(?:src|href)\s*=\s*["']([^"']+)["']/gi)) {
    const target = localReferencePath(htmlPath, match[1]);
    if (target && !existsSync(target)) fail(name + ': referencia local inexistente: ' + match[1]);
  }
}

// La prueba visual no puede divergir del shell oficial, salvo su entrada y enlaces de vuelta.
for (const [i, name] of ACCOUNT_MIRROR_PAGES.entries()) {
  const path = join(ROOT,name);
  if (!existsSync(path)) { fail('Falta destino de transición registrado: '+name); continue; }
  const raw = readFileSync(path,'utf8');
  const original = readFileSync(join(ROOT,i?'preview/integracion-b2/index.html':'index.html'),'utf8');
  // Ambos montan exactamente la transición aprobada; sólo cambia identidad y destino.
  const normalized = raw
    .replace(' data-gx-account-transition="index"',' data-gx-account-transition="index" data-gx-account-surface="official"')
    .replace('<title>GOXION · Mi cuenta · Espejo</title>','<title>GOXION · Index 3.0</title>')
    .replace('href="./ayuda-espejo-feed-v2.html"','href="./ayuda.html"')
    .replace(i?'<base href="../../../../">':'<meta name="robots" content="noindex,nofollow">\n',i?'<base href="../../">':'');
  if (!/<meta\s+name="robots"\s+content="noindex,nofollow"/i.test(raw)) fail(name+': falta noindex,nofollow.');
  if (normalized!==original) fail(name+': el shell difiere del original fuera de la transición B aprobada.');
  for (const match of raw.matchAll(/\b(?:src|href)\s*=\s*["']([^"']+)["']/gi)) {
    if (i && match[1]==='../../../../') continue;
    const target = localReferencePath(join(ROOT,'index.html'),match[1]);
    if (target&&!existsSync(target)) fail(name+': referencia local inexistente: '+match[1]);
  }
}

for (const page of PAGES) {
  const htmlPath = join(ROOT, page + '.html');
  const cssPath = join(ROOT, pageAssets(page).css);

  if (!existsSync(htmlPath)) {
    fail('Falta ' + page + '.html');
    continue;
  }
  if (!existsSync(cssPath)) {
    fail('Falta ' + pageAssets(page).css);
  }

  const html = readFileSync(htmlPath, 'utf8');

  if (/<style\b/i.test(html)) {
    fail(page + ': reaparecieron estilos inline.');
  }

  const inlineScripts = [...html.matchAll(/<script\b([^>]*)>([\s\S]*?)<\/script>/gi)]
    .filter((match) => !/\bsrc\s*=/.test(match[1] || ''));
  const validRescue = page === 'ayuda' && inlineScripts.length === 1 &&
    createHash('sha256').update(inlineScripts[0][2]).digest('hex') === APPROVED_SPLASH_RESCUE;
  if (inlineScripts.length && !validRescue) {
    fail(page + ': reaparecieron scripts inline (' + inlineScripts.length + ').');
  }
  if (page === 'ayuda') {
    let expected = readFileSync(join(ROOT,CANDIDATE),'utf8');
    // Both routes mount the identical reviewed owners, with isolated app identity.
    expected = expected
      .replace('data-gx-release-launch="pilot"','data-gx-release-launch="enabled"')
      .replace(' data-gx-m1-visual','')
      // H2a is a text-only read in official; the mirror keeps H2's pilot routing.
      .replace('data-gx-m1-evolution data-gx-account-transition="source">','data-gx-m1-evolution data-gx-goxy-incidents data-gx-account-transition="source" data-gx-account-surface="official">')
      .replace('goxy-incidents.js?v=support-h2-pilot-20261126','goxy-incidents.js?v=official-incidents-20261204')
      .replace('mascota.js?v=support-h2-pilot-20261126','mascota.js?v=official-incidents-20261204')
      .replace('<title>ESPEJO · GOXION','<title>GOXION')
      .replace('<meta name="robots" content="noindex,nofollow">\n','')
      .replace('goxion-push-pilot.webmanifest','goxion-push.webmanifest')
      .replace('<link rel="apple-touch-icon" href="./Logo individual.png">','<link rel="apple-touch-icon" href="./assets/icons/goxion-pwa-180.png">');
    if (html !== expected) fail('Ayuda: N4 debe coincidir con el espejo, salvo identidad, título, modo, robots, H2a de sólo lectura e identidad de transición B.');
    // Evolution: test the scripts actually loaded by both surfaces and avoid duplicate owners.
    const owners = [...html.matchAll(/<script\b[^>]*\bsrc=["']([^"'?]+)(?:\?[^"']*)?["']/gi)].map(m => m[1]);
    for (const name of ['e1-client-supabase-layer', 'e1-catalog-orders', 'e1o-interactions', 'e3-access']) {
      if (owners.filter(src => src === './preview/mi-espacio-v2/' + name + '.js').length !== 1)
        fail('Ayuda: se requiere exactamente una carga de ' + name);
    }
    if (owners.some(src => /\/(01b-welcome-registration|08-ayuda-beta-26-activation-js|12-activation-constellation-production-script|01f-catalog-orders|02-client-supabase-layer|07-production-interactions-js)\.js$/.test(src)))
      fail('Ayuda: no duplicar los controladores sustituidos por Evolution.');
    if (owners.filter(src => src === './assets/js/ayuda/25-evolution.js').length !== 1 || !html.includes('./assets/css/ayuda-evolution.css'))
      fail('Ayuda: faltan los recursos de Evolution o hay una carga duplicada.');
    if ((html.match(/24-push-piloto\.js/g)||[]).length !== 1) fail('Ayuda: debe existir un único dueño push.');
  } else if (html.includes('data-gx-feed-performance')) {
    fail(page + ': flag de feed fuera de Mi Espacio.');
  }

  const runtime = pageAssets(page).core + 'runtime.js';
  const runtimeAt = html.indexOf(runtime);
  const areaScriptAt = html.indexOf(pageAssets(page).entry);
  if (runtimeAt < 0 || areaScriptAt < 0 || runtimeAt > areaScriptAt) {
    fail(page + ': runtime core no está cargado antes de los scripts de página.');
  }

  for (const match of html.matchAll(/\b(?:src|href)\s*=\s*["']([^"']+)["']/gi)) {
    const target = localReferencePath(htmlPath, match[1]);
    if (target && !existsSync(target)) {
      fail(page + ': referencia local inexistente: ' + match[1]);
    }
  }
}

const jsRoot = join(ROOT, 'assets', 'js');
for (const absolute of walk(jsRoot)) {
  if (!/\.(?:js|mjs)$/i.test(absolute)) continue;

  const source = readFileSync(absolute, 'utf8');
  const rel = repoRelative(absolute);
  const syntax = spawnSync(process.execPath, ['--check', absolute], {
    cwd: ROOT,
    encoding: 'utf8',
  });
  if (syntax.status !== 0) {
    fail(rel + ': error de sintaxis: ' + String(syntax.stderr || '').trim());
  }

  if (rel !== 'assets/js/core/runtime.js' && source.includes('hmpevcwodcgbkviarfic.supabase.co')) {
    fail(rel + ': origen de Supabase hardcodeado fuera del runtime central.');
  }

  if (
    rel !== 'assets/js/core/runtime.js' &&
    (
      source.includes('"goxion_client_token"') ||
      source.includes("'goxion_client_token'") ||
      source.includes('"GOXION_ADMIN_TOKEN"') ||
      source.includes("'GOXION_ADMIN_TOKEN'")
    )
  ) {
    fail(rel + ': clave de sesión hardcodeada fuera del runtime central.');
  }

  for (const match of source.matchAll(/(?:import|export)\s+(?:[^'"]*?from\s*)?["']([^"']+)["']/g)) {
    const specifier = match[1];
    if (!specifier.startsWith('./') && !specifier.startsWith('../')) continue;
    const target = resolve(dirname(absolute), specifier);
    if (!existsSync(target)) {
      fail(rel + ': import relativo inexistente: ' + specifier);
    }
  }
}

// Safari/WebKit gamification invariant: one shared emoji, no duplicate watermark clone.
{
  const path = join(ROOT, 'assets', 'js', 'ayuda', '05-gamification-shared-morph-js.js');
  if (!existsSync(path)) {
    fail('Falta el controlador de morph compartido de gamificación.');
  } else {
    const source = readFileSync(path, 'utf8');
    if (source.includes('gxShouldTravelSharedEmoji')) {
      fail('Gamificación: reapareció una rama especial por tipo de emoji.');
    }
    if (!source.includes("ghost.removeAttribute('data-watermark')")) {
      fail('Gamificación: el clon visual volvió a conservar data-watermark.');
    }
    if (
      !source.includes('const floatingEmoji = targetEmoji ? gxCreateFloatingEmoji(sourceEmoji, targetEmoji) : null;') ||
      !source.includes('floatingEmoji = gxCreateFloatingEmoji(panelEmoji, { ...sourceEmoji, text: panelEmoji.text });')
    ) {
      fail('Gamificación: apertura/cierre dejaron de usar el shared-element común.');
    }
  }
}

// Payment history must consume the real loyalty audit produced by Admin/backend.
{
  const adapterPath = join(ROOT, 'preview', 'mi-espacio-v2', 'e1-client-supabase-layer.js');
  const dashboardPath = join(ROOT, 'assets', 'js', 'ayuda', '01e-client-dashboard.js');
  const adapter = existsSync(adapterPath) ? readFileSync(adapterPath, 'utf8') : '';
  const dashboard = existsSync(dashboardPath) ? readFileSync(dashboardPath, 'utf8') : '';

  for (const field of ['puntual', 'lealtad_efecto', 'racha_resultado']) {
    if (!adapter.includes(field)) fail('Historial de pagos: falta campo de auditoría ' + field + '.');
  }
  if (!dashboard.includes('window.gxPaymentHistoryMeta')) {
    fail('Historial de pagos: falta clasificador de lealtad.');
  }
  if (!dashboard.includes("efecto === 'reinicio'") || !dashboard.includes("efecto === 'sumo'")) {
    fail('Historial de pagos: no distingue suma y reinicio de racha.');
  }
}


// Financial engine: all production surfaces load the same official contract.
{
  const runtimePath = join(ROOT, 'assets', 'js', 'core', 'runtime.js');
  const financialPath = join(ROOT, 'assets', 'js', 'core', 'financial-engine.js');
  const financialTypesPath = join(ROOT, 'assets', 'js', 'core', 'financial-engine.d.ts');
  const runtimeSource = existsSync(runtimePath) ? readFileSync(runtimePath, 'utf8') : '';

  if (!runtimeSource.includes("'estado-financiero': 'estado-financiero'")) {
    fail('Motor financiero: falta endpoint estado-financiero en runtime.');
  }
  if (!existsSync(financialPath)) {
    fail('Motor financiero: falta assets/js/core/financial-engine.js.');
  }
  if (!existsSync(financialTypesPath)) {
    fail('Motor financiero: falta contrato financial-engine.d.ts.');
  }
  const financialSource = existsSync(financialPath) ? readFileSync(financialPath, 'utf8') : '';
  if (!financialSource.includes("MODE: 'official'") || !financialSource.includes("CONTRACT_VERSION: '1.1'")) {
    fail('Motor financiero: frontend no está alineado al contrato financiero oficial v1.1.');
  }
  const financialActionsPath = join(ROOT, 'assets', 'js', 'core', 'financial-actions.js');
  if (!existsSync(financialActionsPath)) {
    fail('Acciones financieras: falta assets/js/core/financial-actions.js.');
  }
  const financialActionsSource = existsSync(financialActionsPath) ? readFileSync(financialActionsPath, 'utf8') : '';
  if (!financialActionsSource.includes("CONTRACT_VERSION: '1.2'")) {
    fail('Acciones financieras: frontend no está alineado al contrato v1.2.');
  }

  for (const page of PAGES) {
    const html = readFileSync(join(ROOT, page + '.html'), 'utf8');
    const runtimeAt = html.indexOf(pageAssets(page).core + 'runtime.js');
    const financialAt = html.indexOf(pageAssets(page).core + 'financial-engine.js');
    const areaAt = html.indexOf(pageAssets(page).entry);
    if (runtimeAt < 0 || financialAt < 0 || areaAt < 0 || !(runtimeAt < financialAt && financialAt < areaAt)) {
      fail(page + ': motor financiero no carga entre runtime y scripts de página.');
    }
  }
}


// Index: prefer the authoritative hybrid contract and fail closed on invalid data.
{
  const indexLayerPath = join(ROOT, 'assets', 'js', 'index', '01-index-supabase-layer.js');
  const source = existsSync(indexLayerPath) ? readFileSync(indexLayerPath, 'utf8') : '';

  if (!source.includes('window.gxSelectIndexFinancialState = function')) {
    fail('Index financiero: falta selector de fuente financiera.');
  }
  if (!source.includes('window.GOXION_FINANCIAL?.clientState?.()')) {
    fail('Index financiero: no consulta el motor financiero unificado.');
  }
  if (!source.includes('GOXION_FINANCIAL.selectCompatibleState')) {
    fail('Index financiero: selector no delega al motor compartido.');
  }
  if (!source.includes('hybrid-blocked') ||
      !source.includes('true // Contrato híbrido obligatorio')) {
    fail('Index financiero: debe exigir contrato híbrido y bloquear el fallback legado.');
  }
  if (!source.includes('__GOXION_INDEX_FINANCE_AUDIT')) {
    fail('Index financiero: falta auditoría silenciosa de paridad.');
  }
}


// Phase 2B/2C: Ayuda and Admin must feed estado_cuenta from the unified engine
// through the shared compatibility selector, keeping the legacy fallback.
{
  const ayudaLayerPath = join(ROOT, 'preview', 'mi-espacio-v2', 'e1-client-supabase-layer.js');
  const adminLayerPath = join(editorRoot, 'assets', 'js', 'admin', '02-admin-supabase-layer.js');
  const financialPath = join(ROOT, 'assets', 'js', 'core', 'financial-engine.js');
  const ayuda = existsSync(ayudaLayerPath) ? readFileSync(ayudaLayerPath, 'utf8') : '';
  const admin = existsSync(adminLayerPath) ? readFileSync(adminLayerPath, 'utf8') : '';
  const financial = existsSync(financialPath) ? readFileSync(financialPath, 'utf8') : '';

  if (!financial.includes('function selectCompatibleState(') || !financial.includes('legacy-variance-fallback')) {
    fail('Motor financiero: falta selector compartido con fallback por divergencia.');
  }

  if (!ayuda.includes('window.GOXION_FINANCIAL?.clientState?.()')) {
    fail('Ayuda financiero: no consulta el motor financiero unificado.');
  }
  if (!ayuda.includes('GOXION_FINANCIAL.selectCompatibleState')) {
    fail('Ayuda financiero: no usa el selector compartido.');
  }
  if (!ayuda.includes('__GOXION_AYUDA_FINANCE_AUDIT')) {
    fail('Ayuda financiero: falta auditoría de paridad.');
  }

  if (!admin.includes('window.GOXION_FINANCIAL?.adminCompare?.()')) {
    fail('Admin financiero: no consulta el motor financiero unificado por lote.');
  }
  if (!admin.includes('GOXION_FINANCIAL.selectCompatibleState')) {
    fail('Admin financiero: no usa el selector compartido por cliente.');
  }
  if (!admin.includes('__GOXION_ADMIN_FINANCE_AUDIT')) {
    fail('Admin financiero: falta auditoría por cliente.');
  }
}


// Phase 3A: payment approval must use the unified financial action gateway.
{
  const runtimePath = join(ROOT, 'assets', 'js', 'core', 'runtime.js');
  const actionsPath = join(ROOT, 'assets', 'js', 'core', 'financial-actions.js');
  const actionsTypesPath = join(ROOT, 'assets', 'js', 'core', 'financial-actions.d.ts');
  const adminHtmlPath = join(editorRoot, 'admin.html');
  const writePath = join(editorRoot, 'assets', 'js', 'admin', '03-supabase-v3-writes.js');
  const opsPath = join(editorRoot, 'assets', 'js', 'admin', '07-admin-ops-v2.js');

  const runtime = existsSync(runtimePath) ? readFileSync(runtimePath, 'utf8') : '';
  const actions = existsSync(actionsPath) ? readFileSync(actionsPath, 'utf8') : '';
  const adminHtml = existsSync(adminHtmlPath) ? readFileSync(adminHtmlPath, 'utf8') : '';
  const writes = existsSync(writePath) ? readFileSync(writePath, 'utf8') : '';
  const ops = existsSync(opsPath) ? readFileSync(opsPath, 'utf8') : '';

  if (!runtime.includes("'acciones-financieras': 'acciones-financieras'")) {
    fail('Acciones financieras: falta endpoint acciones-financieras en runtime.');
  }
  if (!existsSync(actionsPath) || !actions.includes('window.GOXION_FINANCIAL_ACTIONS')) {
    fail('Acciones financieras: falta cliente compartido.');
  }
  if (!existsSync(actionsTypesPath)) {
    fail('Acciones financieras: falta contrato TypeScript.');
  }
  if (!actions.includes("invoke('aprobar_pago'") || !actions.includes('periodo_esperado')) {
    fail('Acciones financieras: aprobar pago no usa el contrato protegido por periodo.');
  }

  const engineAt = adminHtml.indexOf('./assets/js/core/financial-engine.js');
  const actionsAt = adminHtml.indexOf('./assets/js/core/financial-actions.js');
  const adminAt = adminHtml.indexOf('./assets/js/admin/');
  if (engineAt < 0 || actionsAt < 0 || adminAt < 0 || !(engineAt < actionsAt && actionsAt < adminAt)) {
    fail('Admin: acciones financieras no cargan entre el motor y los scripts de página.');
  }

  for (const [label, source] of [['writes', writes], ['ops', ops]]) {
    if (!source.includes('GOXION_FINANCIAL_ACTIONS.approvePayment')) {
      fail('Admin ' + label + ': aprobación de pago no usa acciones financieras.');
    }
    if (source.includes('aprobar_pago_periodo')) {
      fail('Admin ' + label + ': persiste una aprobación directa a periodo-cobro.');
    }
  }
}


// Phase 3B: Fair Deal writes must use the unified financial action gateway.
{
  const actionsPath = join(ROOT, 'assets', 'js', 'core', 'financial-actions.js');
  const writePath = join(editorRoot, 'assets', 'js', 'admin', '03-supabase-v3-writes.js');
  const individualPath = join(editorRoot, 'assets', 'js', 'admin', '12-admin-v10-trato-justo-controller.js');
  const bulkPath = join(editorRoot, 'assets', 'js', 'admin', '19-admin-trato-justo-masivo-controller.js');

  const actions = existsSync(actionsPath) ? readFileSync(actionsPath, 'utf8') : '';
  const writes = existsSync(writePath) ? readFileSync(writePath, 'utf8') : '';
  const individual = existsSync(individualPath) ? readFileSync(individualPath, 'utf8') : '';
  const bulk = existsSync(bulkPath) ? readFileSync(bulkPath, 'utf8') : '';

  for (const required of [
    "invoke('trato_justo_guardar'",
    "invoke('trato_justo_eliminar'",
    "invoke('trato_justo_masivo'",
    'saveFairDeal',
    'deleteFairDeal',
    'applyFairDealBulk',
  ]) {
    if (!actions.includes(required)) fail('Acciones financieras: falta Trato Justo ' + required + '.');
  }

  if (writes.includes('gxTratoJustoAction') || writes.includes('GXCORE.endpoint("trato-justo")')) {
    fail('Admin writes: persiste el puente directo de escritura a Trato Justo.');
  }

  if (
    !individual.includes('GOXION_FINANCIAL_ACTIONS.saveFairDeal') ||
    !individual.includes('GOXION_FINANCIAL_ACTIONS.deleteFairDeal') ||
    individual.includes('gxTratoJustoAction') ||
    individual.includes("'guardar_compensacion'") ||
    individual.includes("'eliminar_compensacion'")
  ) {
    fail('Trato Justo individual: no usa exclusivamente acciones financieras.');
  }

  if (
    !bulk.includes('GOXION_FINANCIAL_ACTIONS.applyFairDealBulk') ||
    bulk.includes('gxTratoJustoAction') ||
    bulk.includes('guardar_compensaciones_masivas')
  ) {
    fail('Trato Justo masivo: no usa exclusivamente acciones financieras.');
  }
}



// Phase 3C: Programmed benefits must use the unified financial action gateway.
{
  const actionsPath = join(ROOT, 'assets', 'js', 'core', 'financial-actions.js');
  const benefitPath = join(editorRoot, 'assets', 'js', 'admin', '28-admin-beta-20-benefits.js');
  const actions = existsSync(actionsPath) ? readFileSync(actionsPath, 'utf8') : '';
  const benefits = existsSync(benefitPath) ? readFileSync(benefitPath, 'utf8') : '';

  for (const required of [
    "invoke('beneficio_crear'",
    "invoke('beneficio_cancelar'",
    "invoke('beneficio_eliminar'",
    'saveBenefit',
    'cancelBenefit',
    'deleteBenefit',
  ]) {
    if (!actions.includes(required)) fail('Beneficios programados: falta ' + required + '.');
  }
  if (
    !benefits.includes('GOXION_FINANCIAL_ACTIONS.saveBenefit') ||
    !benefits.includes('GOXION_FINANCIAL_ACTIONS.cancelBenefit')
  ) {
    fail('Beneficios programados: Admin no usa acciones financieras.');
  }
  if (benefits.includes('GXCORE.endpoint("beneficios-admin-beta")') || benefits.includes('gxBenefitAction')) {
    fail('Beneficios programados: persiste un puente directo de escritura.');
  }
}


// Ayuda C1: promotional catalog stays isolated in its own presentation controller.
{
  const ayudaHtmlPath = join(ROOT, 'ayuda.html');
  const promoCatalogPath = join(ROOT, 'assets', 'js', 'ayuda', '15-promotions-catalog-c1.js');
  const ayudaCssPath = join(ROOT, 'assets', 'css', 'ayuda.css');
  const catalogOrdersPath = join(ROOT, 'preview', 'mi-espacio-v2', 'e1-catalog-orders.js');
  const ayudaHtml = existsSync(ayudaHtmlPath) ? readFileSync(ayudaHtmlPath, 'utf8') : '';
  const promoCatalog = existsSync(promoCatalogPath) ? readFileSync(promoCatalogPath, 'utf8') : '';
  const ayudaCss = existsSync(ayudaCssPath) ? readFileSync(ayudaCssPath, 'utf8') : '';
  const catalogOrders = existsSync(catalogOrdersPath) ? readFileSync(catalogOrdersPath, 'utf8') : '';

  if (!existsSync(promoCatalogPath)) fail('Ayuda C1: falta controlador de catálogo promocional.');
  if (!ayudaHtml.includes('id="gx-promo-showcase"')) fail('Ayuda C1: falta deck promocional.');
  if (!ayudaHtml.includes('id="gx-catalog-curated"')) fail('Ayuda C1: falta curaduría del catálogo.');
  if (!ayudaHtml.includes('./assets/js/ayuda/15-promotions-catalog-c1.js')) fail('Ayuda C1: controlador no está cargado.');
  if (!promoCatalog.includes("GXCORE.endpoint('promociones-catalogo')")) fail('Ayuda C1: promociones no consumen el endpoint dedicado.');
  if (!promoCatalog.includes('gx-promo-deck-card')) fail('Ayuda C1: falta deck interactivo.');
  if (!promoCatalog.includes('gx-promo-morph-detail')) fail('Ayuda C9: falta contenido interno del morph.');
  if (!promoCatalog.includes('document.body.appendChild(card)') || !promoCatalog.includes('expandedPlaceholder')) {
    fail('Ayuda C9: el morph debe reutilizar la misma tarjeta.');
  }
  if (promoCatalog.includes('gx-promo-card-orbit')) fail('Ayuda C9: las órbitas no deben existir en el hero.');
  if (!promoCatalog.includes('gx-promo-value-stack')) fail('Ayuda C9: falta bloque de valor vertical.');
  if (!promoCatalog.includes('gx-promo-old-price')) fail('Ayuda C9: falta precio anterior separado.');
  if (!promoCatalog.includes('Ahorras $')) fail('Ayuda C9: el ahorro debe expresarse como Ahorras $X.');
  if (!promoCatalog.includes('data-gx-promo-action')) fail('Ayuda C9: falta CTA único morfable.');
  if (!promoCatalog.includes('setPromoActionState')) fail('Ayuda C9: falta transición Ver detalles → Contratar ahora.');
  if (promoCatalog.includes('Ver en catálogo')) fail('Ayuda C9: persiste el segundo botón descartado.');
  if (!promoCatalog.includes('detail.scrollTop=0')) fail('Ayuda C9: el detalle scrollable debe reiniciarse antes de abrir/cerrar.');
  if (!promoCatalog.includes('Fase 2: la tarjeta adopta el layout cerrado REAL mientras sigue fija y grande')) {
    fail('Ayuda C9: el cierre no prepara el layout cerrado real antes de contraer.');
  }
  const cartV2 = readFileSync(join(ROOT, 'assets/js/ayuda/16-cart-v2.js'), 'utf8');
  if (!promoCatalog.includes('GOXION_CART?.addPromotion(p)') ||
      !cartV2.includes("core.endpoint('notificar-goxion')") ||
      !cartV2.includes("data.ok !== true")) {
    fail('Ayuda carrito: falta integración promocional o confirmación del pedido.');
  }
  if (!promoCatalog.includes('promoAvailability') ||
      !promoCatalog.includes("'1 disponible'") ||
      !promoCatalog.includes("'Agotado'")) {
    fail('Ayuda promociones: falta disponibilidad dentro del detalle o bloqueo por agotado.');
  }
  if (promoCatalog.includes('gx-promo-stock-pill') || ayudaCss.includes('gx-promo-stock-pill')) {
    fail('Ayuda promociones: la disponibilidad no debe duplicarse como píldora en la tarjeta cerrada.');
  }
  if (!catalogOrders.includes('window.GOXION_CATALOG_CART')) fail('Ayuda C9: falta puente estable del carrito general.');
  if (!ayudaCss.includes('GOXION · CATÁLOGO PROMOCIONAL C9 POLISH')) fail('Ayuda C9: faltan estilos finales.');
  if (!ayudaCss.includes('white-space:nowrap') || !ayudaCss.includes('gxPromoC9EdgeTrace')) {
    fail('Ayuda C9: faltan regla atómica de porcentaje o efecto premium visible.');
  }
  if (ayudaCss.includes('GOXION · CATÁLOGO PROMOCIONAL C8 FINAL UI')) fail('Ayuda C9: persiste capa C8 final.');
  if (!ayudaCss.includes('GOXION · C11 CATÁLOGO GLASS HARMONY')) {
    fail('Ayuda C11: falta armonización glass del catálogo.');
  }
  if (!ayudaCss.includes('#view-catalogo .gx-catalog-mini-card') ||
      !ayudaCss.includes('background:var(--card-glass)') ||
      !ayudaCss.includes('backdrop-filter:blur(10px)')) {
    fail('Ayuda C11: la curaduría no reutiliza los parámetros glass existentes.');
  }
  if (!ayudaCss.includes('#view-catalogo .gx-catalog-mini-logo')) {
    fail('Ayuda C11: faltan estilos de logo libre en la curaduría.');
  }
  if (promoCatalog.includes("entry.tag||('Desde $'") ||
      !promoCatalog.includes("gx-catalog-mini-price")) {
    fail('Ayuda C11: el mini catálogo puede volver a duplicar Desde $xx.');
  }
  if (promoCatalog.includes('promocion_adquirir') || promoCatalog.includes('acquirePromotion')) {
    fail('Ayuda C1: no debe ejecutar adquisiciones durante la fase visual/lectura.');
  }

  // C12: las etiquetas de Admin alimentan curaduría, no decoran el catálogo completo.
  if (catalogOrders.includes('animated-etiqueta') || catalogOrders.includes('has-promo')) {
    fail('Ayuda C12: catálogo completo volvió a usar etiquetas comerciales.');
  }
  if (catalogOrders.includes('score += 2')) {
    fail('Ayuda C12: una etiqueta volvió a alterar genéricamente el recommendation score.');
  }
  if (!catalogOrders.includes('const cardPromoClass = "";') || !catalogOrders.includes('const badgeHtml = "";')) {
    fail('Ayuda C12: el catálogo neutral perdió su separación de presentación.');
  }
  if (!promoCatalog.includes("const tagPopular=") ||
      !promoCatalog.includes("const tagSaving=") ||
      !promoCatalog.includes("const tagNew=") ||
      !promoCatalog.includes("const newEntries=") ||
      !promoCatalog.includes(".filter(x=>x.isNew)") ||
      !promoCatalog.includes("is-popular-featured") ||
      !promoCatalog.includes("is-saving-soft")) {
    fail('Ayuda C12: falta la lógica de curaduría Popular/Ahorro/Nuevo.');
  }
  if (!ayudaCss.includes('GOXION · C12 CURATED HIERARCHY')) {
    fail('Ayuda C12: faltan estilos de jerarquía de movimiento.');
  }

  // C13: el preview pertenece sólo al carrusel; curaduría usa señales reales.
  if (!promoCatalog.includes('function realPromotions()') ||
      !promoCatalog.includes("p?.gx_preview!==true") ||
      !promoCatalog.includes("!String(p?.id||'').startsWith('preview-')")) {
    fail('Ayuda C13: preview volvió a contaminar Mayor ahorro.');
  }
  if (!promoCatalog.includes('.filter(x=>x.isPopular)') ||
      !promoCatalog.includes('.filter(x=>brandPromoSaving(x)>0||x.isSaving)')) {
    fail('Ayuda C13: Populares/Ahorro dejaron de ser curaduría estricta.');
  }
  if (!promoCatalog.includes('gx-catalog-mini-meta-line')) {
    fail('Ayuda C13: etiqueta no está separada entre nombre y precio.');
  }
  if (!ayudaCss.includes('GOXION · C13 CURATION SYNC') ||
      !ayudaCss.includes('#ff3366') ||
      !ayudaCss.includes('#ffaa00') ||
      !ayudaCss.includes('#00ff9d') ||
      !ayudaCss.includes('#00f2fe')) {
    fail('Ayuda C13: se perdió el lenguaje original Popular/Ahorro/Nuevo.');
  }

  // C14: portada pública completa; Mi Espacio personaliza sólo con sesión real.
  if (!catalogOrders.includes('window.__GOXION_CATALOG_SESSION') ||
      !catalogOrders.includes("authenticated: gxCatalogClient.authenticated === true")) {
    fail('Ayuda C14: falta separación explícita público/personalizado.');
  }
  if (!promoCatalog.includes('function catalogIsPersonalized()') ||
      !promoCatalog.includes('function curatedPool(entries)') ||
      !promoCatalog.includes('entries.slice()') ||
      !promoCatalog.includes('entries.filter(x=>x.available&&!x.owned)')) {
    fail('Ayuda C14: la curaduría no distingue portada pública de Mi Espacio.');
  }
  if (!promoCatalog.includes("section.dataset.gxCatalogMode=personalized?'personalized':'public'")) {
    fail('Ayuda C14: falta estado observable de curaduría.');
  }
  if (!promoCatalog.includes('<div class="gx-catalog-mini-price"><span>Desde</span><b>')) {
    fail('Ayuda C14: el precio compacto no usa jerarquía Desde/monto.');
  }
  if (!ayudaCss.includes('GOXION · C14 PUBLIC / PERSONALIZED CATALOG') ||
      !ayudaCss.includes('grid-template-columns:40px minmax(0,1fr) 48px')) {
    fail('Ayuda C14: faltan escala compacta o ritmo espacial.');
  }

  // C15: la mini tarjeta Popular reutiliza el efecto histórico, sin inventar otro.
  if (!ayudaCss.includes('GOXION · C15 MINI CARDS ALIGNMENT') ||
      !ayudaCss.includes('animation:rotateLight 3.5s linear infinite!important') ||
      !ayudaCss.includes('background:conic-gradient(')) {
    fail('Ayuda C15: no reutiliza rotateLight histórico.');
  }

  // C16: píldoras adaptativas, más aire horizontal y precio/flecha estables.
  if (!promoCatalog.includes('function fitCuratedPills(') ||
      !promoCatalog.includes('--gx-mini-pill-font') ||
      !promoCatalog.includes('fitCuratedPills(section)')) {
    fail('Ayuda C16: falta auto-fit de píldoras o layout respirado.');
  }
  if (!ayudaCss.includes('GOXION · C16 BREATHING MINI CARDS') ||
      !ayudaCss.includes('grid-auto-columns:minmax(214px,66%)') ||
      !ayudaCss.includes('transform:translateY(6px)') ||
      !ayudaCss.includes('position:absolute!important') ||
      !ayudaCss.includes('font-size:var(--gx-mini-pill-font,6.7px)')) {
    fail('Ayuda C16: faltan ancho, precio centrado, flecha fija o pill responsive.');
  }

  if (!ayudaCss.includes('GOXION · C17 FINAL MINI POLISH') ||
      !ayudaCss.includes('grid-auto-columns:61%') ||
      !ayudaCss.includes('overflow:visible') ||
      !ayudaCss.includes('stroke-linecap:round') ||
      !ayudaCss.includes('gap:14px')) {
    fail('Ayuda C17: falta cierre visual de mini tarjetas.');
  }

  // Categories: Descubre must prefer the explicit catalog category.
  if (!promoCatalog.includes("p?.categoria_catalogo") ||
      !promoCatalog.includes("category:String(category||'')") ||
      !promoCatalog.includes("productividad:'Productividad'") ||
      !promoCatalog.includes("almacenamiento:'Almacenamiento'")) {
    fail('Ayuda categorías: categoria_catalogo no alimenta Descubre.');
  }
  if (!promoCatalog.includes('gx-catalog-mini-chevron') ||
      !promoCatalog.includes('M3.2 2.8L8.2 8L3.2 13.2')) {
    fail('Ayuda C17: falta chevron SVG redondeado.');
  }
  if (!ayudaCss.includes('grid-template-columns:40px minmax(0,1fr) 48px 8px') ||
      !ayudaCss.includes('grid-template-rows:14px 18px') ||
      !ayudaCss.includes('grid-template-rows:12px 22px')) {
    fail('Ayuda C15: falta la retícula fija de alineación interna.');
  }
  if (!ayudaCss.includes('grid-auto-columns:calc((100% - var(--gx-mini-gap))/2)')) {
    fail('Ayuda C15: las mini tarjetas no ocupan dos columnas equilibradas.');
  }

  const allHeadAt = ayudaHtml.indexOf('id="gx-catalog-all-head"');
  const toolbarAt = ayudaHtml.indexOf('class="gx-catalog-toolbar gx-seek-toolbar"');
  const catalogGridAt = ayudaHtml.indexOf('id="catalog-container"');
  if (allHeadAt < 0 || toolbarAt < 0 || catalogGridAt < 0 || !(allHeadAt < toolbarAt && toolbarAt < catalogGridAt)) {
    fail('Ayuda C14: búsqueda/filtros no pertenecen visualmente al Catálogo completo.');
  }
}


// El precio fijo o combo se cobra completo al contratar el paquete.
{
  const studioPackage = readFileSync(join(editorRoot, 'assets', 'js', 'admin', '29-promotions-studio-v2.js'), 'utf8');
  if (!studioPackage.includes("Precio total al contratar") ||
      !studioPackage.includes("Precio total del combo al contratar") ||
      !studioPackage.includes("normalPeriod*periods") ||
      !studioPackage.includes("offerTotal=inputPrice") ||
      studioPackage.includes("inputPrice/periods")) {
    fail('Promotions Studio: se perdió la semántica de precio total multi-periodo.');
  }
}

// Promotions Studio duración hasta campaña: separar paquetes de precio recurrente.
{
  const adminHtmlDuration = readFileSync(join(editorRoot, 'admin.html'), 'utf8');
  const studioDuration = readFileSync(join(editorRoot, 'assets', 'js', 'admin', '29-promotions-studio-v2.js'), 'utf8');
  if (!adminHtmlDuration.includes('value="campaign_end"') ||
      !studioDuration.includes("'hasta_fin_campana'") ||
      !studioDuration.includes('duracion_tipo')) {
    fail('Promotions Studio duración hasta campaña: falta el contrato de duración recurrente.');
  }
}

// Promotions: Admin aplica campañas vigentes desde la lista de servicios.
{
  const adminAdapterPromo = readFileSync(join(editorRoot, 'assets', 'js', 'admin', '02-admin-supabase-layer.js'), 'utf8');
  const adminInlinePromo = readFileSync(join(editorRoot, 'assets', 'js', 'admin', '01-01-inline.js'), 'utf8');
  const adminWritesPromo = readFileSync(join(editorRoot, 'assets', 'js', 'admin', '03-supabase-v3-writes.js'), 'utf8');
  if (!adminAdapterPromo.includes('promocionesActivas') ||
      !adminInlinePromo.includes('Promociones vigentes') ||
      !adminWritesPromo.includes('acquirePromotion') ||
      !adminWritesPromo.includes('admin-servicios')) {
    fail('Promociones: Admin no puede aplicar campañas vigentes desde Servicios.');
  }
}

// Promotions Studio v2: universal campaign builder exposes publication and protected acquisition.
{
  const adminHtmlPath = join(editorRoot, 'admin.html');
  const studioPath = join(editorRoot, 'assets', 'js', 'admin', '29-promotions-studio-v2.js');
  const adminHtml = existsSync(adminHtmlPath) ? readFileSync(adminHtmlPath, 'utf8') : '';
  const studio = existsSync(studioPath) ? readFileSync(studioPath, 'utf8') : '';

  if (!existsSync(studioPath)) {
    fail('Promotions Studio: falta el controlador v2.');
  }

  const legacyPromoAt = adminHtml.indexOf('./assets/js/admin/25-admin-beta-19-controller.js');
  const studioAt = adminHtml.indexOf('./assets/js/admin/29-promotions-studio-v2.js');
  if (legacyPromoAt < 0 || studioAt < 0 || studioAt <= legacyPromoAt) {
    fail('Promotions Studio: el controlador v2 no carga después del puente promocional heredado.');
  }

  for (const mechanic of ['precio_fijo', 'porcentaje', 'combo', 'addon']) {
    if (!studio.includes(mechanic)) fail('Promotions Studio: falta mecánica ' + mechanic + '.');
  }

  for (const action of [
    'GOXION_FINANCIAL_ACTIONS.savePromotion',
    'GOXION_FINANCIAL_ACTIONS.togglePromotion',
    'GOXION_FINANCIAL_ACTIONS.deletePromotion',
  ]) {
    if (!studio.includes(action)) fail('Promotions Studio: falta gateway financiero ' + action + '.');
  }

  if (!studio.includes('adquisicion_habilitada')) {
    fail('Promotions Studio: falta el contrato de adquisición habilitada.');
  }
  if (!studio.includes("byId('gx-promo-published')?.checked===true &&") || !studio.includes("byId('gx-promo-acquisition')?.checked===true")) {
    fail('Promotions Studio: adquisición debe depender explícitamente de publicación.');
  }

  for (const id of [
    'gx-promo-mechanic-fields',
    'gx-promo-audience',
    'gx-promo-stack-loyalty',
    'gx-promo-published',
    'gx-promo-acquisition',
    'gx-promo-preview',
  ]) {
    if (!adminHtml.includes('id="' + id + '"')) fail('Promotions Studio: falta UI ' + id + '.');
  }
}

// Phase 3D/3E: Promotions and special collection actions must use the financial gateway.
{
  const actionsPath = join(ROOT, 'assets', 'js', 'core', 'financial-actions.js');
  const promoPath = join(editorRoot, 'assets', 'js', 'admin', '25-admin-beta-19-controller.js');
  const opsPath = join(editorRoot, 'assets', 'js', 'admin', '07-admin-ops-v2.js');
  const guardsPath = join(editorRoot, 'assets', 'js', 'admin', '08-admin-payment-referral-guards.js');

  const actions = existsSync(actionsPath) ? readFileSync(actionsPath, 'utf8') : '';
  const promo = existsSync(promoPath) ? readFileSync(promoPath, 'utf8') : '';
  const ops = existsSync(opsPath) ? readFileSync(opsPath, 'utf8') : '';
  const guards = existsSync(guardsPath) ? readFileSync(guardsPath, 'utf8') : '';

  for (const required of [
    "invoke('promocion_guardar'",
    "invoke('promocion_estado'",
    "invoke('promocion_eliminar'",
    "invoke('promocion_asignar'",
    "invoke('promocion_quitar_asignacion'",
    "invoke('registrar_pago_parcial'",
    "invoke('pactar_fecha_pago'",
    "invoke('cancelar_fecha_pactada'",
    'savePromotion',
    'togglePromotion',
    'assignPromotion',
    'registerPartialPayment',
    'pactPaymentDate',
    'cancelPactPaymentDate',
  ]) {
    if (!actions.includes(required)) fail('Acciones financieras 3D/3E: falta ' + required + '.');
  }

  if (!promo.includes('GOXION_FINANCIAL_ACTIONS.savePromotion') || !promo.includes('GOXION_FINANCIAL_ACTIONS.togglePromotion')) {
    fail('Promociones: guardar/activar no pasan por acciones financieras.');
  }
  if (promo.includes("promoApi('guardar'") || promo.includes("promoApi('cambiar_estado'")) {
    fail('Promociones: persiste una escritura directa al endpoint legacy.');
  }

  for (const [label, source] of [['ops', ops], ['guards', guards]]) {
    if (!source.includes('GOXION_FINANCIAL_ACTIONS.registerPartialPayment')) {
      fail('Pagos parciales ' + label + ': falta integración con acciones financieras.');
    }
  }
}

// Catalog categories: Admin must persist a real category instead of relying on name heuristics.
{
  const adminHtml = readFileSync(join(editorRoot, 'admin.html'), 'utf8');
  const inlineAdmin = readFileSync(join(editorRoot, 'assets', 'js', 'admin', '01-01-inline.js'), 'utf8');
  const mobileCatalog = readFileSync(join(editorRoot, 'assets', 'js', 'admin', '15-admin-catalog-controller.js'), 'utf8');
  const adminWrites = readFileSync(join(editorRoot, 'assets', 'js', 'admin', '03-supabase-v3-writes.js'), 'utf8');

  if (!adminHtml.includes('<th>Categoría</th>')) fail('Catálogo categorizado: falta columna Categoría.');
  if (!inlineAdmin.includes("'categoria_catalogo'")) fail('Catálogo categorizado: escritorio no edita categoria_catalogo.');
  if (!mobileCatalog.includes("'categoria_catalogo'")) fail('Catálogo categorizado: móvil no edita categoria_catalogo.');
  if (!adminWrites.includes('categoria_catalogo: "streaming"') || !adminWrites.includes('"categoria_catalogo"')) {
    fail('Catálogo categorizado: escritura/default no están integrados.');
  }
}


// Realtime production contract: official HTMLs load only approved adapters, and previews remain isolated.
{
  const officialAyuda = readFileSync(join(ROOT, 'ayuda.html'), 'utf8');
  const officialAdmin = readFileSync(join(ROOT, 'admin.html'), 'utf8');
  const officialIndex = readFileSync(join(ROOT, 'index.html'), 'utf8');
  const previewAyuda = readFileSync(join(ROOT, 'preview/realtime/ayuda-realtime.html'), 'utf8');
  const previewAdmin = readFileSync(join(ROOT, 'preview/realtime/admin-realtime.html'), 'utf8');
  const previewIndex = readFileSync(join(ROOT, 'preview/realtime/index-realtime.html'), 'utf8');
  const rtCore = readFileSync(join(ROOT, 'assets/js/core/realtime.js'), 'utf8');
  const rtAyuda = readFileSync(join(ROOT, 'assets/js/ayuda/03-realtime.js'), 'utf8');
  const rtAdmin = readFileSync(join(ROOT, 'assets/js/admin/31-admin-realtime.js'), 'utf8');
  const rtIndex = readFileSync(join(ROOT, 'assets/js/index/04-realtime.js'), 'utf8');
  const rtNotifications = readFileSync(join(ROOT, 'assets/js/ayuda/04-client-notifications-realtime.js'), 'utf8');
  const runtime = readFileSync(join(ROOT, 'assets/js/core/runtime.js'), 'utf8');

  // Production pages share the same Realtime kernel but keep their original
  // structures and load only the adapter that belongs to that surface.
  for (const [label, html, adapter] of [
    ['Ayuda',officialAyuda,'assets/js/ayuda/03-realtime.js'],
    ['Index',officialIndex,'assets/js/index/04-realtime.js']
  ]) {
    const core='assets/js/core/realtime.js';
    const sdk='https://cdn.jsdelivr.net/npm/@supabase/supabase-js@2.91.0/dist/umd/supabase.min.js';
    const runtime='assets/js/core/runtime.js';
    if (!html.includes(core) || !html.includes(adapter) ||
        !html.includes(sdk) || html.indexOf(runtime)>html.indexOf(sdk) ||
        html.indexOf(sdk)>html.indexOf(core) || html.indexOf(core)>html.indexOf(adapter)) {
      fail('Realtime producción: '+label+' perdió SDK, kernel, adaptador u orden de carga.');
    }
    if (html.includes('preview/realtime/') || html.includes('noindex,nofollow')) {
      fail('Realtime producción: '+label+' no debe referenciar rutas ni metadatos de beta.');
    }
    for (const needle of [core,adapter]) {
      if (html.split(needle).length!==2) fail('Realtime producción: '+label+' carga duplicado '+needle+'.');
    }
  }
  const panelSource = readFileSync(join(ROOT, 'panel-admin/app.js'), 'utf8');
  const embeddedAdmin = readFileSync(join(editorRoot, 'admin.html'), 'utf8');
  if (!officialAdmin.includes('data-panel-bundle src="./panel-admin/app.js') ||
      !['official/supabase.js','official/assets/js/core/realtime.js','goxion:realtime','goxion:realtime:status']
        .every(value => panelSource.includes(value)) ||
      !existsSync(join(editorRoot, 'supabase.js')) || !existsSync(join(editorRoot, 'assets/js/core/realtime.js')) ||
      embeddedAdmin.includes('31-admin-realtime.js') || /demo-enter|data-private-guide/.test(officialAdmin)) {
    fail('Admin: comprobar la entrada oficial, el canal compartido y la carga única de su adaptador.');
  }
  if (!officialAyuda.includes('assets/css/realtime-client-notifications.css') ||
      !officialAyuda.includes('assets/js/ayuda/04-client-notifications-realtime-k3.js') ||
      officialAdmin.includes('04-client-notifications-realtime.js') ||
      officialIndex.includes('04-client-notifications-realtime.js')) {
    fail('Realtime producción: bandeja premium debe existir solo en Ayuda.');
  }

  if (!previewAyuda.includes('assets/js/core/realtime.js') ||
      !previewAyuda.includes('assets/js/ayuda/03-realtime.js') ||
      !previewAyuda.includes('04-client-notifications-realtime.js')) {
    fail('Realtime: preview de Ayuda perdió núcleo, adaptador o bandeja de notificaciones.');
  }
  if (!previewAdmin.includes('assets/js/admin/31-admin-realtime.js')) {
    fail('Realtime: preview de Admin perdió su adaptador.');
  }
  if (!previewIndex.includes('assets/js/index/04-realtime.js')) {
    fail('Realtime: preview de Index perdió su adaptador.');
  }

  if (!rtCore.includes('.channel("goxion:live"') || !rtCore.includes('"broadcast"')) {
    fail('Realtime: el núcleo dejó de suscribirse al canal Broadcast oficial.');
  }
  if (rtAyuda.includes('"catalog"') || rtAyuda.includes('"inventory"')) {
    fail('Realtime: catálogo/inventario no deben volver a formar parte de Mi Espacio Realtime.');
  }
  if (rtAyuda.includes('"client_notifications"')) {
    fail('Realtime: las notificaciones no deben reconstruir el dashboard completo.');
  }
  if (rtAdmin.includes('inicializarPanel(')) {
    fail('Realtime: Admin no debe reinicializar el panel completo ante cada evento.');
  }
  if (rtAdmin.includes('node.innerHTML') || !rtAdmin.includes('headline.textContent') ||
      !rtAdmin.includes('description.textContent')) {
    fail('Realtime producción: los avisos de Admin deben mostrar texto seguro, nunca HTML recibido.');
  }
  if (!rtAdmin.includes('goxionReloadAdminModel') ||
      !rtAdmin.includes('"registrations"') ||
      !rtAdmin.includes('"admin_activity"') ||
      !rtAdmin.includes('"cancellations"')) {
    fail('Realtime: Admin perdió el refresco modular de solicitudes.');
  }
  if (!rtIndex.includes('"account_state"') || !rtIndex.includes('cargarEstadoCuenta')) {
    fail('Realtime: Index perdió la sincronización modular del estado de cuenta.');
  }
  if (!rtNotifications.includes('notificaciones-cliente') ||
      !rtNotifications.includes('"client_notifications"')) {
    fail('Realtime: la bandeja del cliente no está conectada a su endpoint/evento.');
  }
  if (!runtime.includes("'notificaciones-cliente': 'notificaciones-cliente'")) {
    fail('Realtime: runtime no registra notificaciones-cliente.');
  }

  // Notification center actions and visual contract.
  const notificationEdge = readFileSync(join(ROOT, 'docs/edge/notificaciones-cliente.ts'), 'utf8');
  const notificationCss = readFileSync(join(ROOT, 'assets/css/realtime-client-notifications.css'), 'utf8');
  const notificationMigration = readFileSync(join(ROOT, 'docs/sql/notification_center_activity_round3.sql'), 'utf8');
  if (!notificationEdge.includes('function actionFor(') ||
      !rtNotifications.includes('gx-client-notif-item-action') ||
      !rtNotifications.includes('goAction(button)')) {
    fail('Notification center actions: faltan acciones contextuales o navegación profunda.');
  }
  if (!notificationCss.includes('.gx-client-notif-close') ||
      !notificationCss.includes('background:var(--card-glass)') ||
      !notificationCss.includes('.gx-client-notif-swipe') ||
      !notificationCss.includes('--gx-notif-vv-bottom') ||
      !notificationCss.includes('visibility:hidden') ||
      !notificationCss.includes('mask-image:linear-gradient') ||
      !notificationCss.includes('grid-template-columns:1fr auto 1fr') ||
      !rtNotifications.includes('gx-client-notif-head-title') ||
      !rtNotifications.includes('bindSwipeRows(list)') ||
      !rtNotifications.includes('syncNotificationViewport()') ||
      rtNotifications.includes('document.body.style.overflow') ||
      !rtNotifications.includes('eliminar_una')) {
    fail('Notification center actions: se perdió glass, safe-area iOS, scroll continuo o swipe de eliminación.');
  }
  // Realtime beta: iOS scroll containment + two-tap morph confirmations.
  if (!notificationCss.includes('overflow-x:clip') ||
      !notificationCss.includes('gx-confirm-read::before') ||
      !notificationCss.includes('gx-confirm-clear::after') ||
      !notificationCss.includes('.gx-client-notif-feedback') ||
      !rtNotifications.includes('bindSheetScrollGuard()') ||
      !rtNotifications.includes('state.confirmAction===action') ||
      !rtNotifications.includes('showActionFeedback("Todo marcado como leído")') ||
      !rtNotifications.includes('showActionFeedback("Todas las notificaciones eliminadas")') ||
      !rtNotifications.includes('if(!response?.ok)throw new Error') ||
      !rtNotifications.includes('sessionEpoch') ||
      !rtNotifications.includes('state.reloadQueued=true') ||
      !rtNotifications.includes('scope!=="client_notifications"&&scope!=="resync"')) {
    fail('Notification center beta: falta bloqueo de scroll o confirmación animada validada.');
  }
  for (const triggerName of [
    'gx_notify_referral_progress',
    'gx_notify_mission_progress',
    'gx_notify_payment_review',
    'gx_notify_order_activity',
    'gx_notify_cliente_acceso'
  ]) {
    if (!notificationMigration.includes(triggerName)) {
      fail('Notification center actions: falta migración ' + triggerName + '.');
    }
  }
}

// Opiniones 2.0: the demo must never mutate the official pages nor call the live notification backend.
{
  const files=[
    'preview/opiniones/ayuda-opiniones.html',
    'preview/opiniones/admin-opiniones.html',
    'assets/js/opiniones-beta/store.js',
    'assets/js/opiniones-beta/ayuda.js',
    'assets/js/opiniones-beta/admin.js',
    'assets/css/opiniones-beta.css',
    'scripts/opiniones-beta-smoke.mjs'
  ];
  for(const file of files)if(!existsSync(join(ROOT,file)))fail('Opiniones beta: falta '+file);
  const realAyuda=readFileSync(join(ROOT,'ayuda.html'),'utf8');
  const realAdmin=readFileSync(join(ROOT,'admin.html'),'utf8');
  const store=readFileSync(join(ROOT,'assets/js/opiniones-beta/store.js'),'utf8');
  const client=readFileSync(join(ROOT,'assets/js/opiniones-beta/ayuda.js'),'utf8');
  const preview=readFileSync(join(ROOT,'preview/opiniones/ayuda-opiniones.html'),'utf8');
  if(realAyuda.includes('opiniones-beta/')||realAdmin.includes('opiniones-beta/'))fail('Opiniones beta: no modificar HTML oficiales');
  if(!preview.includes('assets/js/opiniones-beta/ayuda.js')||!preview.includes('<base href="../../"/>'))fail('Opiniones beta: vista Ayuda sin scripts/base');
  if(!store.includes('localStorage.setItem(KEY')||store.includes('notificar-goxion')||store.includes('supabase.co')||client.includes('notificarAdmin('))fail('Opiniones beta: el prototipo debe ser local y sin escrituras reales');
  if(!client.includes('gx-rb-consent')||!client.includes('openFeedbackModal'))fail('Opiniones beta: faltan consentimiento o formulario');
}

// Toda sustitución financiera mantiene códigos comprensibles para Admin.
const errorCatalogSmoke=spawnSync(process.execPath,['scripts/admin-financial-errors-smoke.mjs'],{
  cwd:ROOT,encoding:'utf8',timeout:15000
});
if(errorCatalogSmoke.status!==0){
  fail('Diagnóstico financiero de Admin: '+
    String(errorCatalogSmoke.stderr||errorCatalogSmoke.stdout||'no ejecutado').slice(0,900));
}

// Fuente SQL única para cobertura pagada vs. próxima renovación; pruebas contractuales.
const hybridContractSmoke=spawnSync(process.execPath,['scripts/hibrido-renovaciones-contract-smoke.mjs'],{
  cwd:ROOT,encoding:'utf8',timeout:15000
});
if(hybridContractSmoke.status!==0){
  fail('Contrato de renovaciones del motor híbrido: '+
    String(hybridContractSmoke.stderr||hybridContractSmoke.stdout||'no ejecutado').slice(0,900));
}

// La eliminación administrativa de servicios debe conservar historia y evitar 500 en B2.
const serviceCancellationSmoke=spawnSync(process.execPath,['scripts/admin-service-cancellation-smoke.mjs'],{
  cwd:ROOT,encoding:'utf8',timeout:15000
});
if(serviceCancellationSmoke.status!==0){
  fail('Cancelación de servicios sin pérdida financiera: '+
    String(serviceCancellationSmoke.stderr||serviceCancellationSmoke.stdout||'no ejecutado').slice(0,900));
}

// Solicitud efectiva + contrato inactivo deben ser un cambio atómico y
// refrescar la ficha enfocada en Admin; sin escritores duplicados en Edge.
const cancellationEffectiveSmoke=spawnSync(process.execPath,['scripts/admin-effective-cancellation-smoke.mjs'],{
  cwd:ROOT,encoding:'utf8',timeout:15000
});
if(cancellationEffectiveSmoke.status!==0){
  fail('Cancelación efectiva y sincronización de Admin: '+
    String(cancellationEffectiveSmoke.stderr||cancellationEffectiveSmoke.stdout||'no ejecutado').slice(0,900));
}

if (failures.length) {
  console.error('\nGOXION · verificación fallida\n');
  failures.forEach((item) => console.error('• ' + item));
  process.exit(1);
}

console.log('GOXION · integridad OK');
console.log('✓ sólo existen las superficies oficiales y los cuatro candidatos autorizados en raíz');
console.log('✓ referencias locales válidas');
console.log('✓ CSS/JS externalizados');
console.log('✓ runtime central preservado');
console.log('✓ sintaxis JavaScript válida');
console.log('✓ invariantes Safari y lealtad preservados');
console.log('✓ contrato financiero oficial v1.1 cargado en las tres superficies');
console.log('✓ acciones financieras compartidas alineadas al contrato v1.2');
console.log('✓ Index usa motor financiero con fallback y auditoría de paridad');
console.log('✓ Ayuda y Admin usan motor financiero con fallback por cliente');
console.log('✓ aprobación de pagos usa una sola puerta financiera protegida por periodo');
console.log('✓ Trato Justo individual y masivo usan una sola puerta financiera');
console.log('✓ beneficios programados usan el núcleo financiero');
console.log('✓ promociones y cobros especiales usan el núcleo financiero');
