# Admin · fecha real de pago
**Candidato aislado, no desplegado en producción.**

## Alcance
El formulario existente «Marcar periodo como pagado» se mantiene, sin rediseñar Admin ni modificar Index/Ayuda. La fecha del comprobante gobierna la cotización monetaria, no el día de captura. El servidor oficial recotiza al confirmar bajo lock; se conserva la evidencia, idempotencia y trazabilidad de fecha de recepción/captura. La contabilidad de caja ya usa el registro de pagos externos y la mora imputada. No se cambian los recibos existentes ni los vencimientos. El campo importe conserva un valor manual y requiere confirmación del operador; no se dispara un registro por seleccionar el día. Si el saldo cambia, se bloquea hasta nueva cotización y coincidencia con el comprobante.

- Día de vencimiento: cero mora, salvo otras obligaciones anteriores.
- Después: sólo la mora que corresponde al día real de recepción, con topes, prórrogas y reglas del motor existentes.
- Mensual y B2: un mismo escritor canónico. Fecha efectiva acotada a la operación atestada privada; las demás operaciones mantienen la exigencia de snapshot de hoy.
- Sin reconstrucción ficticia: cambios posteriores de servicios/beneficios, pagos parciales posteriores, prórrogas nuevas, mora B2 ya materializada después de la fecha o lealtad incompatible con un ciclo siguiente requieren conciliación. No cambiar un periodo histórico cerrado. El formulario abarca el periodo actualmente pendiente, no convierte toda una cuenta multifecha en una sola obligación.

## Validación
QA reversible con fixtures sintéticos: mensual puntual y un día tarde, lealtad existente, rechazo del importe de hoy cuando la fecha era anterior, B2 con dos vencimientos, registro de auditoría y replay idempotente. Sin inserciones persistentes. Node de integridad, errores financieros y altas independientes PASS. Se incorpora prueba focal Chromium/WebKit de interacción y reordenamiento de respuestas. La sesión física de Admin y publicación quedan pendientes de autorización de producción.
