# GOXION · Documentos oficiales del Index 3.0
**5 diciembre 2026 — candidato R19, aceptación QA antes de producción.**
Henry eligió concluir documentos oficiales antes de lanzar. Se conserva la composición aprobada (un solo acordeón, dos selectores, preparación/descarga por archivo, cristal neutro, Pulso original). El motor de cobro y Ayuda no cambian. Archivo de clientes independiente de caja/costos/contabilidad de negocio que abre el 15/dic.

## Arquitectura y propietarios
| Pieza | Dueño único |
|---|---|
| Selector mensual, recibo individual, preparación/descarga | `assets/js/index/index3-documents.js`, invocado por `index3-account-tools.js` desde ambas entradas. Sólo consulta al expandir. Descarta resultados obsoletos al cambiar cuenta, sesión o estado de lectura. No firma en el navegador. |
| Proyección de movimientos y cierre | `supabase/migrations/20261205090000_documentos_cuenta_v1.sql`, `20261205090100_documentos_cuenta_cierres_v1.sql`. Funciones privadas del esquema `goxion_documentos`; RPC versionadas, EXECUTE sólo service_role. RLS y revocación directa incluso al rol service_role. |
| Emisor y autenticación | Edge `documentos-cuenta`, fuente `docs/edge/documentos-cuenta/index.ts` y `pdf.mjs`. Sesión firmada existente X-Client-Token y X-Admin-Token; el cliente nunca decide identidad, importes, sello o fechas. |
| Validación administrativa | Admin oficial → Inicio → Ver Finanzas → Verificar documento. `panel-admin/documents-verifier.js` montado en el controlador financiero existente; diálogo y transporte de Admin reutilizados. Consulta exactos bytes; no acredita ni cambia saldos. |
| Firmas | Clave HMAC-SHA256 aleatoria de 32 bytes privada por entorno, versionada, generada en servidor. Sello sobre ID+epoch de emisión+payload JSON canónico, firma del archivo sobre sello + SHA-256 exacto, PDF original persistido. Folio UUID visible. Idempotencia por referencia y huella de fuente; el original sigue verificable tras cambios del saldo o renderer. No es CFDI, firma electrónica fiscal ni acreditación bancaria. |

## Reglas financieras
- Global: `pagos` estado pagado, fecha registrada, periodo normalizado por `goxion_periodo_pago_canonico`, cantidad positiva exacta; movimientos parciales con operation_id y diferencias conciliables. La fila de pago global final corresponde al saldo final, no total de parciales previos. Si dos filas globales del mismo periodo son ambiguas no se presentan como recibos válidos.
- B2: agrupar aplicaciones de comprobante aprobado en un recibo con total reconciliado; abono autónomo individual; excluir espejo mensual en `pagos` si existe ciclo B2. No emitir la prueba bancaria ni acreditar revisión. Principal y mora se leen del ledger.
- Corte actual: `goxion_hibrido_contrato_unico_v1` confirma identidad, periodo, publicabilidad, fuente global/B2 y saldo exacto. Conceptos del contrato, no otra fórmula. En B2 conceptos por cargo y servicio; no exponer credenciales.
- Cierres futuros globales: trigger documental BEFORE transición a pagado, sólo si saldo del contrato coincide exactamente con pago final y no es B2; captura corte dentro de misma transacción. No escribe en pagos ni modifica flujo. Fallo de proyección registra warning sin interrumpir pago. Sólo se usa cierre si sigue coincidiendo con registro original sin duplicados.
- B2 histórico: cierre sólo si ciclo y cargos liquidados y suma de movimientos acreditados coincide con base menos descuentos vigentes/comerciales más mora generada. Si no, historial parcial. Promociones y beneficios consumidos en aplicaciones separadas, no sumar dos veces.
- Periodo anterior sin corte persistido: emitir movimientos verificables y aplicaciones explícitas; saldo histórico no disponible, no reconstruir con precios actuales. Corte previo emitido se etiqueta con fecha original y no como cierre. Gráficas de importes verificables (ahorros y cargos); no inventar créditos o pagos excedentes.
- PDF A4 vectorial multipágina, importe destacado, sello/folio/verificación en todas las páginas. No logo de servicios inventado ni texto de pruebas.

## Evidencia QA aislada
- Migraciones QA instaladas; Edge v2. Login real de dos cuentas sintéticas propias; catálogo real, emisión recibo y estado histórico HTTP 200, repetición idéntica byte a byte y mismo folio; otra cuenta 422; cliente que intenta verificar 403; invitado 401.
- Huellas de ambos originales validadas por RPC (true); archivo con un byte cambiado false; permisos anon/authenticated y acceso directo al esquema denegados. B2 QA: 26 abonos, 8 comprobantes aprobados, 22 recibos agrupados, cero espejos duplicados. Pago global de fixture en transacción QA: cierre conciliado $129/0, ROLLBACK con cero captura persistida. Las dos cuentas sintéticas del transporte quedan exclusivamente QA y su limpieza se verifica por separado.
- Pruebas: `scripts/index3-documents-contract.mjs`, `scripts/index3-production-smoke.mjs`, workflow Index 3.0 Chromium/WebKit. UI Admin con transporte simulado; verificación criptográfica real QA por RPC. No se dispone de credenciales reales de Admin para abrir sesión de Henry; no simular una sesión real.
- Main 4af7a85d, corrida 47256185916, ya tenía fallos en Novedades (referencia K3) y Opiniones/Editor Admin (misma espera del iframe). No alterar controles ajenos ni afirmar todos los tests pasaron. Revisar nueva corrida, distinguir regresiones de línea base.

## Operación y rollback
Instalar dos migraciones en orden; desplegar Edge antes del HTML oficial. Comprobar permisos, checksum de fuente y 401 sin sesión. Si falla Index, revertir sólo frontend, sin borrar documentos emitidos ni claves; ante fallo de captura futura, deshabilitar sólo trigger documental tras verificar estado. Respaldar archivo y claves de forma privada; nunca exponer clave HMAC. No limpiar documentos reales ni reescribir historia.
