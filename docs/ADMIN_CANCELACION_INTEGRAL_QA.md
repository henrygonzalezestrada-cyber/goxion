# Admin · Cancelación integral de cuenta (punto 2)
 
Estado: vista previa de solo lectura implementada en QA. No hay operación de ejecución ni cambios de producción en esta rama.
 
## Hallazgo comprobado
La cancelación oficial desde Admin es atómica por solicitud y por servicio. La baja contractual general rechaza cancelar el último servicio por esa vía. La ruta de hacer efectiva una solicitud sí tiene un caso específico para el último servicio, pero detiene la operación ante ciclos B2 pendientes o parcialidades activas. Se mantienen estas defensas: no encadenar clics de baja por servicio para intentar cancelar toda la cuenta.
 
## Diseño pendiente de implementar
Una acción de cuenta en Admin para registrar la solicitud de baja, incluso si llegó por WhatsApp, con una vista previa de todos los servicios y accesos, de la fecha efectiva y de los cobros afectados. Reutilizar el historial de cancelaciones y el mismo motor financiero. No se envía ningún mensaje por el solo hecho de registrar el origen.
 
Al hacerse efectiva, el próximo cobro debe quedar en $0 sin marcar como pagado ni perdonar saldo vencido. La liquidación, un recibo ya emitido y la cobertura prepaga son conceptos distintos del próximo cobro. No se deben crear pagos de $0, reembolsos, ni nuevas entradas de caja. No interpretar automáticamente un saldo vigente, un comprobante en revisión, un abono parcial o una promoción con cobertura activa como cargo descartable: mostrar el punto de conciliación y confirmar la regla correspondiente antes de ejecutar. Suspender sigue siendo una pausa y no dispara esta baja.
 
La mutación futura debe verificar la vista previa bajo el mismo bloqueo transaccional, exigir confirmación y ser idempotente. Toda transición se aplica o ninguna. Un fallo de inventario o de conciliación no puede dejar una baja parcial.
 
## Matriz de aceptación
| Caso | Resultado esperado |
| --- | --- |
| Cuenta mensual liquidada o con renovación futura no devengada | Baja efectiva, 0 accesos activos, próximo cobro $0, historial intacto. |
| B2: dos servicios, varios vencimientos futuros, sin movimientos | Una baja de cuenta, no dos cancelaciones parciales. Ningún próximo cargo ni acceso activo; trazabilidad conservada. |
| B2 con saldo vencido reconocido y un cargo futuro proyectado | Se mantienen el saldo histórico y su trazabilidad; el cargo futuro y el estado de baja deben mostrarse separados. No fabricar un pago. |
| Comprobante pendiente, parcialidad, prórroga o prepago con cobertura activa | Identificar la condición antes de mutar. Si la política no permite resolverla automáticamente, bloquear toda la baja y explicar qué falta conciliar. |
| Reintento, cambio simultáneo o fallo intermedio | Resultado idempotente o rechazo explícito; nunca baja parcial ni doble movimiento. |
| Suspensión y baja individual | Mismos resultados que en la oficial, sin activar el flujo integral. |
 
Comparar Admin, Finanzas, Index y Mi Espacio contra el mismo estado oficial; intervenir esos consumidores solo si no respetan el contrato ya disponible. No cambiar la tarjeta inteligente ni crear una segunda lógica financiera.


## Primera entrega: vista previa
- En el menú del expediente, **Cancelar cuenta** abre directamente el resumen, sin pedir el medio de la solicitud.
- La consulta autenticada muestra los precios registrados por contrato, los accesos activos, el saldo ordinario del motor, el saldo B2 exigible cuando es verificable y los casos a conciliar. $0 se refiere solo a renovaciones después de una baja; no sustituye el saldo actual.
- No se guarda la solicitud ni se ofrece un botón de baja efectiva en esta entrega. La próxima fase debe separar el cargo vencido de la renovación no devengada y confirmar todo bajo bloqueo transaccional.
- Se probó la función SQL con Postgres aislado y datos sintéticos. El motor financiero en dichas pruebas entrega resultados de ejemplo con el contrato de producción; queda pendiente la integración en una base QA con el esquema y el motor completos.

## Segunda entrega: ejecución candidata
- Henry aprobó el resumen y autorizó el despliegue oficial después de verificar la ejecución. No se autorizó cancelar cuentas concretas.
- Admin confirma con «Sí, cancelar cuenta». La única RPC vuelve a comparar servicios, precios, accesos, fecha y saldo, bloquea cambios, conserva el historial y audita actor, fecha y operación. El reintento de la misma operación no cancela dos veces. No crea pagos ni reembolsos.
- Un B2 futuro solo retira proyecciones intactas y deja un respaldo en auditoría; no retira cargos exigibles, comprobantes, abonos, convenios ni coberturas. No libera automáticamente perfiles en las plataformas externas.
- Validación aislada: vista desactualizada, roles, deuda, evidencia, reversión completa, mensual y B2 futuro. Validación previa a publicar: ejecutar la prueba con el motor completo en la base QA, comprobar alta/cobro/suspensión/baja individual y verificar el nuevo bundle en navegador. Sin cambios de producción mientras no pasen esas comprobaciones.

## Corrección de seguimiento (18/dic/2026 CDMX)
- El saldo mensual *verificado* deja de inhibir la confirmación, incluso desde una cuenta suspendida. Se guarda la fotografía de saldo, periodo y estado de la cuenta junto con la auditoría de la baja; no es una acreditación ni se clasifica automáticamente como adeudo devengado. No se exige reactivar la cuenta. La operación sigue verificando las revisiones, permisos, identidad, fechas y el saldo posterior = 0.
- El futuro cobro es $0; la foto histórica no es una nueva cuenta por cobrar ni una condonación registrada. El histórico de pagos y recibos se conserva. Los casos B2 con obligaciones exigibles/materializadas, comprobantes, abonos, convenios y prepagos comprometidos mantienen sus guardas para no borrar obligaciones ni perder dinero. Resolverlos requiere un tratamiento específico de obligaciones abiertas, no omitir sus restricciones.
- Modal compacto con servicio/precio, fecha, saldo actual si es distinto de cero y próximo cobro. Accesos y explicación bajo información. Una confirmación, sin seleccionar medio ni pedir reactivación. No se toca Ayuda, Index, ni otros procedimientos de Admin.
- Verificación candidata: sintaxis y contrato JS PASS; Postgres aislado PGlite PASS, incluye mensual y suspendida con $149, guardas B2, reintentos, auditoría y ausencia de pagos artificiales. Prueba transaccional de esquema/motor completos en GOXION QA PASS, con ROLLBACK y 0 funciones temporales persistidas. Adaptación visual pendiente de navegador/Safari físico. No cancelar cuentas reales para validar.
