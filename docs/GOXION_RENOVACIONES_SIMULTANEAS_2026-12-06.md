# Renovaciones B2 mientras existe deuda de un periodo anterior

**Entrega controlada: habilitación posterior a publicación coordinada y validación.**
No aplicar estas migraciones de forma aislada. El caso detectado es un acceso
pagado el 6 de noviembre cuyo siguiente vencimiento el 6 de diciembre no se
materializa hasta liquidar otro acceso pendiente del 30 de noviembre.

## Contrato
- La obligación anterior conserva identidad, abonos, descuento y mora. Un ciclo
  preparado anticipadamente pertenece al siguiente periodo; el puntero legado
  sigue identificando el periodo pendiente más antiguo.
- El escritor real permanece goxion_motor.aprobar_con_efectos_v1. Cotizador y
  sincronizador toman un periodo explícito, y sus firmas históricas son
  adaptadores. El cierre consolidado se extrae del escritor, no se replica:
  sólo se emite un recibo por periodo, en orden, con la misma contabilidad.
- La lectura distingue saldo exigible del saldo de todas las obligaciones
  programadas. En la fecha de reproducción, 6/dic: 6370 + 4900 = 11270 exigibles;
  4900 del 30/dic programados no incluidos en el exigible. Index muestra
  total y luego selección explícita por periodo/vencimiento, sin comprobantes
  entre periodos; el pago aprobado sigue en historial. Mi Espacio usa la
  misma cotización. Los documentos mensuales deben conservar su periodo.
- No alteraciones de CSS ni de contratos de una sola fecha.
- Guardas conservadoras: sólo siguiente periodo, pérdida de lealtad del
  predecesor ya determinada, fuentes comerciales del siguiente periodo vacías,
  contratos/calendarios conciliados, régimen B2 activo, sin revisión global,
  ni rechazo legal. Los beneficios y ciclos históricos anómalos NO se
  atribuyen por conjetura. **No es todavía una solución general a cualquier
  cantidad de meses o beneficios simultáneos.**

## Validación
- QA reversible: primer vencimiento no anticipado, fecha real de renovación,
  centavos exactos, historial intacto, preparación idempotente.
- QA reversible con service_role: cotización agregada 11270, 16170 programado;
  dos ciclos, comprobante SQL seguro de diciembre, aprobación a través de RPC
  pública Admin, replay, noviembre después, cierre diciembre; también todos
  los cargos de diciembre antes de noviembre y cierre cronológico.
- Node: prueba de selección B2 por periodo/fecha inclusive si prórrogas hacen
  coincidir fechas, contrato de producción Index3, documentos e integridad PASS.
- QA rollback confirmado: 0 clientes fixture, 0 columna y funciones nuevas.
- Prueba de navegadores Chromium/WebKit incorporada a CI; HTTP autenticado de QA, conciliación de beneficios
  posteriores a preparación, más de dos periodos, y UI Admin de imputación
  manual mediante cotización por periodo. No afirmar aprobación física.
- Prueba histórica b2-proximo-pago-smoke falla por marcador de código del
  adaptador antiguo ya ausente antes de estos cambios; no alterar para fingir
  aprobación.

## Publicación / reversión
Las fuentes privadas del motor de producción se recuperaron de pg_get_functiondef
para pruebas locales. NO publicar el contenido íntegro del esquema privado en
el repositorio público: el SQL aplica deltas guardados por huellas de la fuente privada; extrae el cierre existente dentro de la base, sin publicar su cuerpo. La habilitación de materialización se controla desde el esquema privado; respaldar definiciones/Edge por versión antes de sustituir. Los
cuatro Edge modificados son estado-financiero, estado-financiero-b2-beta,
admin-datos y comprobantes-b2-beta; no desplegar sin el resto. El cambio exige
autorización explícita de producción y auditoría antes/después. No usar un
rollback que borre cargos o abonos nacidos después de la publicación.

Una reconfirmación de metadatos aumenta la revisión del calendario; sólo es
compatible si coinciden acceso, titular, servicio, cobertura, ancla y precio,
protegidos por el trigger de congelación del ciclo.
