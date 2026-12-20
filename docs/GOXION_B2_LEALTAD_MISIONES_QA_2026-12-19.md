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

## Candidato de corrección, 19/dic · QA reversible aprobada
Henry autorizó conciliar el cupón tardío en las obligaciones pendientes y guardar el excedente como saldo a favor. Se conserva el motor único y la base porcentual. El saldo a favor es un beneficio comercial de monto fijo para el siguiente periodo, no un ingreso. Código en docs/sql/b2_mision_tardia_candidato_20261219.sql, commit 35ecdb2. Se corrige además referencia inválida de promoción en el cierre B2 ordenado existente, usando la tabla de aplicaciones que emplea el escritor de abonos. No cambios en las tres interfaces, Edge o producción.

Prueba reversible con DDL provisional (eliminado por rollback), funciones del QA, escenarios sintéticos:
- cupón posterior al ciclo sin pagos: $94 subtotal, $6 lealtad, $9.40 misión, total $78.60; paridad contrato/quote/lote Admin PASS;
- cupón posterior a un vencimiento pagado: primer cargo intacto, segundo $32.73; recibo $78.60 y consumo único PASS;
- saldo pendiente $5 con cupón $9.40: $5 aplicado, excedente $4.40 reservado, cierre de $83 de pagos reales, siguiente periodo $83.60; reintento de reclamo y abonos, consumo único del crédito $4.40 PASS;
- mora devengada $4.90: $96.03 antes, $86.63 después; mora preservada, guarda de atribución inmutable PASS;
- ACL helper: service_role EXECUTE, authenticated/anon denegados PASS. QA sin persistencia; oficial sin columna nueva y sin fixtures en consulta posterior. Sin publicación.

Limitaciones detectadas en la primera versión (ver resolución abajo): no se han certificado combinación con otros beneficios que cambien simultáneamente, ciclo anticipado ya preparado, saldo sólo de mora sin principal, ni crédito que cubra una mensualidad futura completa (el iniciador actual prohíbe cargos de importe cero). Mantener protección de esos casos; no declarar el candidato listo para despliegue general hasta revisar estos límites y acordar soporte si corresponde. No instalar en producción sin aprobación y revisión de dependencias actualizadas. El punto 6 PR #268 no se vincula al cambio financiero.

## Cierre del punto 2 · preparación de publicación conjunta

Candidato actualizado en f81c56b. QA focalizada, reversible y sin movimientos reales:
- saldo a favor de $100, mensualidad de $88: cierre con recibo de $0 (sin ingreso ni abono), racha de 10 intacta, aviso «Periodo cubierto», $12 remanentes y siguiente saldo $76. PASS;
- coexistencia de $80 de beneficio congelado, pago efectivo $1, cupón $9.40: $7 al principal pendiente, $2.40 saldo a favor, beneficio anterior intacto, recibo de $1. PASS;
- regresión directa del saldo de $5: consumo original de $5, crédito $4.40 aplicado una sola vez, recibos reales $83 y $83.60. PASS.

Se permite cap cero con crédito completo cuando no exista principal libre, sin descontar mora; no se reescriben otros beneficios históricos. No se certificó una fixture independiente de sólo mora, ni una renovación anticipada ya preparada: no había ciclos futuros abiertos en producción en la lectura previa. Se mantiene la protección de conciliación ante inconsistencias reales. No se repitió la suite general. La notificación de $0 se distingue de una acreditación monetaria. La publicación conjunta se registra a continuación.

## Publicación conjunta · 19/dic/2026 (CDMX) — CERRADO

Henry autorizó la publicación conjunta de conciliación de Misiones y saldo a favor B2 (punto 2 de este cierre financiero) y fecha de alta (punto 6 Admin). Producción Supabase: migración efectiva `20261220002022 / goxion_b2_misiones_saldo_favor_oficial`; las 9 definiciones instaladas coinciden exactamente con el candidato QA, la columna de tope existe y ambos helpers privados están denegados a anon/authenticated; service_role puede aplicar. Antes de instalar se confirmó igualdad de las siete definiciones de base entre QA y producción y se guardó el respaldo de fuente previa en rama `backup/pre-puntos-2-6-20261219` (commit `53329cbd`). No repetir ni reaplicar migración; no ejecutar fixtures en oficial. PR #269 merge `05140cbf2fec507e1f5b25d1bdc6e6c352f0f06c`; PR #268 merge `ee2fdb65949a7be874980494824b27939ca3c166`. Las verificaciones nuevas fueron exclusivamente lectura de instalación, no nuevos pagos/clientes. La certificación contempló cobertura total, créditos residuales, coexistencia, mora previa, reintentos y paridad; escenarios de sólo mora y ciclo futuro ya preparado conservan guardas, sin prueba independiente y se revisan únicamente si surge un caso real. No representan una fase abierta. No cambiar Ayuda/Index ni el diseño aprobado.
