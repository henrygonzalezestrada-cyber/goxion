# Admin · fecha real de pago
**Publicado oficialmente el 7 de diciembre de 2026, con autorización de Henry.** PR #254, merge `06954753185aaa32e398b79637eb50d604bc2924`. Edge `acciones-financieras` v18; migración `admin_pago_fecha_efectiva_20261207`.

## Alcance
El formulario existente «Marcar periodo como pagado» se mantiene, sin rediseñar Admin ni modificar Index/Ayuda. La fecha del comprobante gobierna la cotización monetaria, no el día de captura. El servidor oficial recotiza al confirmar bajo lock; se conserva la evidencia, idempotencia y trazabilidad de fecha de recepción/captura. La contabilidad de caja ya usa el registro de pagos externos y la mora imputada. No se cambian los recibos existentes ni los vencimientos. El campo importe conserva un valor manual y requiere confirmación del operador; no se dispara un registro por seleccionar el día. Si el saldo cambia, se bloquea hasta nueva cotización y coincidencia con el comprobante.

- Día de vencimiento: cero mora, salvo otras obligaciones anteriores.
- Después: sólo la mora que corresponde al día real de recepción, con topes, prórrogas y reglas del motor existentes.
- Mensual y B2: un mismo escritor canónico. Fecha efectiva acotada a la operación atestada privada; las demás operaciones mantienen la exigencia de snapshot de hoy.
- Sin reconstrucción ficticia: cambios posteriores de servicios/beneficios, pagos parciales posteriores, prórrogas nuevas, mora B2 ya materializada después de la fecha o lealtad incompatible con un ciclo siguiente requieren conciliación. No cambiar un periodo histórico cerrado. El formulario abarca el periodo actualmente pendiente, no convierte toda una cuenta multifecha en una sola obligación.

## Validación
QA reversible con fixtures sintéticos: mensual puntual y un día tarde, lealtad existente, rechazo del importe de hoy cuando la fecha era anterior, B2 con dos vencimientos, registro de auditoría y replay idempotente. Sin inserciones persistentes. Node de integridad, errores financieros y altas independientes PASS. Prueba focal Chromium/WebKit de interacción y reordenamiento de respuestas: PASS a 320 y 390 px (run 47764377779).

## Producción
- Respaldo de Git `backup/pre-admin-pago-fecha-20261207`; definiciones y ACL privadas guardadas antes de migrar; Edge v17 respaldada con sus archivos.
- Huellas de las dos funciones coinciden antes del cambio; migración aplicada, RPC nueva sólo `service_role`; Edge v18 verificada byte a byte con autenticación y dependencia de divisas intactas.
- Conteos antes/después de migración: 55 pagos y 1 pago externo, sin nuevas acreditaciones ni cambios históricos. Paridad de cotización de hoy: 17/17 cuentas cobrables (14 mensuales, 3 multifecha). Cotizaciones históricas mensuales del día anterior: 14/14 iguales al motor, sin escrituras.
- Publicación HTTPS run 47766444418 PASS: 19 archivos exactos, incluido `admin.html` y `panel-admin/app.js`; verificación de acceso anónimo a documentos 401.
- CI general de la PR conserva fallas de baseline ya presentes en main (avisos legales, opiniones y browser smoke); validación dedicada de esta mejora PASS. La sesión física de Henry queda para su uso habitual; no se registraron pagos reales para probar.
