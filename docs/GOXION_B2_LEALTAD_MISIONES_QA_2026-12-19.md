# GOXION · Certificación B2 Lealtad + Misiones (19/dic/2026)
Base oficial c2da7e6; punto 6 PR #268 independiente, candidato verificado, sin publicación a la fecha de esta revisión.
Objetivo autorizado: verificar, no modificar reglas, datos ni interfaces. QA en GOXION B2 F3 Aceptacion Aislada, funciones B2 de fuentes, atribución, ciclo, cotización, aprobación, consumo y sincronización de cupón con hash idéntico a producción. Tres pruebas sobre clientes nuevos, catálogo sintético, fecha 19/12, revirtiendo todos los movimientos incluso ante éxito. Se verificó cero clientes, pagos y aplicaciones de beneficio de prueba persistidos. No se ensayaron pagos reales.
 
| Caso | Resultado |
|---|---|
| Cupón reclamado antes de abrir el ciclo, lealtad 6%, misión 10%, dos obligaciones $49 + $45 | PASS con atribución manual oficial: subtotal $94, lealtad $6 (redondeo oficial), misión $9.40, total $78.60; cargos $40.97 / $37.63. |
| Primer cargo pagado, otro pendiente | PASS: saldo $37.63 en contrato híbrido, lote Admin y cotización B2; cupón no consumido prematuramente. |
| Cierre y reintentos | PASS: únicamente un recibo global de $78.60, una aplicación $9.40 y mismo ID idempotente. |
| Cupón reclamado después de preparar ciclo, antes de pago | FAIL: cupón queda para ciclo vigente pero atribución congelada; saldo publicado $88, aprobación rechazada B2_BENEFICIOS_CAMBIARON_DESDE_CICLO. |
| Cupón reclamado después del primer pago | FAIL: mismo bloqueo; saldo restante $42.13 visible, no se puede acreditar el segundo cargo. |
 
Lectura de producción: 2 ciclos B2 pendientes al momento de la consulta, ninguno con cupón de misiones activo aplicable a ciclo. No demuestra ausencia de incidencias históricas; sí que no se detectó el patrón en los ciclos abiertos. No se modificó producción.
 
Causa: trigger canónico reserva cupón en periodo vigente; el ciclo B2 congela las atribuciones, y el escritor de abono rechaza diferencias (protección contable). No omitir la guarda. Propuesta a aprobar: conciliar el nuevo beneficio en el dueño único dentro de una transacción, atribuir sólo a obligaciones pendientes, preservar pagos y descuentos previos, gestionar saldo a favor si beneficio excede saldo según regla que acuerde Henry; no diferir cupón por defecto ni inventar pagos. Repetir QA de ambas rutas, reintentos, saldo insuficiente y paridad. No se ha implementado ningún ajuste. No cerrar el pendiente ni publicar hasta que se acuerde y certifique solución. Scripts reproducibles en supabase/tests/b2_lealtad_misiones_qa_20261219.sql.