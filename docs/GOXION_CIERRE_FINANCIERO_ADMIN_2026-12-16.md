# Entrega financiera Admin — 2026-12-16

## Alcance
B2: selección de obligaciones en revisión de comprobante, importe recibido, fecha efectiva, cotización de mora y ajuste administrativo explícito. Se conserva el alcance original, evidencia, idempotencia y fechas contractuales. No se modifica el flujo mensual heredado ni se unifican calendarios. Admin: progreso medido por solicitudes completadas y aplicación de datos; operaciones individuales con indicador indeterminado. Sin cambios de diseño generales.

## Evidencia técnica
- QA: selección parcial, saldo restante, replay idempotente, rollback y restricciones verificados; candidato mixto probado con comprobantes sintéticos. Dos reportes consecutivos en una transacción generan claves distintas; prueba revertida.
- Producción: migraciones goxion_b2_mixto_y_revision_admin_seleccion_v1 y b2_revision_notificacion_identidad_v1; nuevas RPC restringidas a service_role.
- Edge: comprobantes-b2-beta v8, acciones-financieras v24, estado-financiero-b2-beta v15, estado-financiero v18.
- JS candidato compilado; progreso verificado con respuestas simuladas, incluida recuperación de consulta financiera.
- Respaldo de código: backup/pre-finanzas-admin-20261216, base d367fe4ac62e317d98dee53e028f84b95bbd881b.
- SQL selección: docs/sql/admin_b2_comprobante_seleccion_v1.sql. SQL avisos: docs/sql/b2_revision_notificacion_identidad_v1.sql. Adaptador: docs/edge/admin-b2-seleccion-candidato-v1.json. Candidato mixto original: b025e3803ac833140a7a5cfabbdec8940b626d74.
- Conteos antes/después de migración financiera en producción: 65 pagos, 4 comprobantes, 4 pagos externos, 26 operaciones, 0 prepagos y 0 procesando. No se acreditaron pagos reales durante esta entrega.

## Cierre operativo
La activación comercial de prepagos permanece deshabilitada. Antes de abrirla, comprobar publicación HTTPS, sesión Admin y carga de comprobante real desde navegador/iPhone. Las pruebas sintéticas no certifican esa experiencia de extremo a extremo. La fecha efectiva determina la mora en el flujo nuevo; el selector de puntualidad del flujo mensual heredado no se sustituye en esta entrega. El operador debe verificar depósito e importe antes de confirmar cualquier pago. No se efectuó ninguna acreditación de Alondra.
