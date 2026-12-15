// GOXION Admin: reproducible, reversible SQL preflight. Emits SQL only.
// Does not connect to a database, publish migrations, or deploy Edge.
// Run the generated transaction ONLY on isolated QA matching the official baseline.
// Usage: node scripts/build-admin-qa-bundle.mjs > /tmp/goxion-admin-qa.sql
import { readFileSync } from 'node:fs';
import assert from 'node:assert/strict';

const migrations = [
 '202612080001_admin_pago_externo_seleccion.sql',
 '202612080002_admin_pago_externo_periodos.sql',
 '202612080003_admin_abonos_mora_mensual.sql',
 '202612080004_admin_decision_mora.sql'
];
const ordinary = [
 '20261208_admin_pago_externo_seleccion_reversible.sql',
 '20261208_admin_pago_periodos_reversible.sql',
 '20261208_admin_abonos_mora_mensual_reversible.sql',
 '20261208_admin_decision_mora_reversible.sql'
];
const parts = [
 '-- GOXION: reversible QA; do not run against production.',
 'BEGIN;',
 "SET LOCAL lock_timeout = '5s';",
 "SET LOCAL statement_timeout = '120s';"
];
let n = 0;
function include(dir,name) {
 const path = 'supabase/'+dir+'/'+name;
 const sql = readFileSync(new URL('../'+path,import.meta.url),'utf8').trim();
 assert.ok(sql.length > 0, path+' is empty');
 assert.ok(!/^\s*(?:begin|start transaction|commit|rollback|end transaction|prepare transaction)\s*;/im.test(sql),path+' contains independent transaction control');
 assert.ok(!/^\s*\\/m.test(sql),path+' contains psql directives');
 parts.push('-- '+path,sql);
}
function fixture(...names) {
 const sp = 'goxion_fixture_'+(++n);
 parts.push('SAVEPOINT '+sp+';');
 for(const name of names) include('tests',name);
 parts.push('ROLLBACK TO SAVEPOINT '+sp+';', 'RELEASE SAVEPOINT '+sp+';');
}
function patch(name) { include('qa',name); }
for(const file of migrations) include('migrations',file);
patch('prepago_calendario_v1.sql');
fixture('20261207_promociones_prepago_calendario.sql');
patch('prepago_cartera_canonica_v1.sql');
fixture('20261207_prepago_cartera_canonica_reversible.sql');
patch('prepago_acreditacion_canonica_v1.sql');
fixture('20261207_prepago_acreditacion_canonica_reversible.sql');
// The caja fixture reproduces the original bug and patches it temporarily.
// Savepoint rollback restores the original, then apply the candidate exactly once.
fixture('20261207_prepago_caja_canonica_reversible.sql');
patch('prepago_caja_canonica_v1.sql');
patch('prepago_adquisicion_real_v1.sql');
fixture('20261208_prepago_adquisicion_real_reversible.sql');
patch('prepago_b2_aislamiento_v1.sql');
fixture('20261208_prepago_b2_aislamiento_reversible.sql');
patch('prepago_captura_comun_v1.sql');
patch('prepago_admin_presentacion_v1.sql');
patch('prepago_documentos_v1.sql');
fixture('20261208_prepago_captura_comun_reversible.sql','20261211_prepago_documentos_reversible.sql');
fixture('20261211_prepago_documentos_b2_reversible.sql');
fixture('20261208_prepago_admin_presentacion_reversible.sql');
fixture('20261210_prepago_combo_renovacion_reversible.sql');
for(const file of ordinary) fixture(file);
// Keep this marker BEFORE rollback: clients must verify successful rollback too.
// No PASS claim if any previous assertion raised or the transaction aborted.
parts.push("SELECT 'ADMIN_QA_ALL_SQL_ASSERTIONS_PASSED' AS result;", 'ROLLBACK;');
process.stdout.write(parts.join('\n\n')+'\n');
