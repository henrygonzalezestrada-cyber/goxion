# GOXION Admin · Ruta de evolución operativa
**08/12/2026 · Candidato de trabajo, sin promoción a producción**

Objetivo: preservar el diseño aprobado. Admin decide y el motor valida, ejecuta,
explica y conserva evidencia. No confundir protecciones de integridad con reglas
de autoservicio. Una advertencia accionable sustituye a un bloqueo corregible;
autorización, idempotencia, dinero real e historial no se desactivan.

## Estado de partida
- Oficial: PR #254 (fecha efectiva de pago, mora calculada a esa fecha), PR #255
  (catálogo de promociones y periodos B2 simultáneos), base main
  `f2c536cf4564b6510cb7c2f0890a6d0e1ff6b88b`.
- Borrador #256: circuito de prepago/promociones; todavía falta integración
  completa con adquisición, contrato, cotización común, recibos y consumidores.
  No contabilizar una promoción como pago real sin evidencia.
- Borrador #257: captura flexible desde Marcar pagado, selección de servicios y
  montos, parcial mensual sin mora, parcial B2 con mora atribuida, liquidación
  múltiple, reconsulta de la misma fecha, revalidación de captura aunque falle
  la lectura general, recuperación idempotente en sesión y caché de detalle
  hasta 90 s con realtime; mismo motor canónico.
- QA #257: transacciones ficticias revertidas; saldo, cierre, mora, permisos,
  duplicados y replay validados. CI de fecha real y selección pasó en Chromium
  y WebKit (320/390 px), y CI de promociones/vencimientos pasó. Se comprobó
  que la suite global falla en las mismas tres pruebas que main: aviso de
  novedades/cola legal, opiniones oficiales y browser smoke. No atribuir al
  candidato ni declarar que toda la suite está verde.

## Ruta de 12 bloques, 4 rondas
Se trabaja normalmente en 2–3 bloques compatibles por ronda; un cambio contable
complejo puede requerir un bloque aislado y una repetición de QA. Los estados se
actualizan por evidencia, no por porcentaje estimado.

| Ronda / bloque | Alcance y criterio de cierre | Estado inicial |
|---|---|---|
| 1 · A1 Captura flexible | Un solo flujo: importe real, selección de accesos y abonos, saldo restante, recibo único, replay. | Probado en borrador #257; integración final pendiente |
| 1 · A2 Mora y abonos | Decisión administrativa explícita sobre aplicar/ajustar/condonar mora con motivo y trazabilidad; atribución mensual y B2 consistente; no reescribir pagos aprobados. | QA SQL y navegadores aprobados. Decisión durante captura con ingreso real; legado ambiguo y ajuste sin ingreso requieren conciliación aparte. |
| 1 · A3 Periodos y B2 | Elegir periodo cobrable, convivir con periodos simultáneos y renovar accesos independientemente sin confundir vencimiento o cobertura. | Selector, QA SQL y navegadores aprobados en #257. |
| 2 · A4 Promociones y prepago | Catálogo, adquisición real, contrato, vigencia y renovación, beneficios en cotización común, exclusión de cargos ordinarios ya cubiertos, recibos y saldos, sin doble ingreso. | Parcial #256 |
| 2 · A5 Gestión de servicios/cuenta | Altas, ediciones de fechas/precios, suspensión/reactivación, baja/cancelación; permitir decisiones con consecuencias claras y preservar obligaciones/historial. | Auditar e implementar |
| 2 · A6 Libertad administrativa | Inventario de guardas por operación: permitir directamente, advertir/confirmar, proteger. Reusar validación servidor en operaciones autónomas; resolver en pantalla los conflictos corregibles. | Parcial #257 solo captura externa |
| 3 · A7 Resiliencia y diagnósticos | errores accionables, reintento seguro, confirmar resultado incierto, no perder campos, recuperación frente a expiración/red; comprobar operaciones con idempotencia. | Parcial #257 |
| 3 · A8 Rendimiento y sincronía | medir lecturas y latencia; reducir solicitudes redundantes; realtime, fallback, caché, cambios y visibilidad sin datos obsoletos. | Parcial #257 (caché); medir y ampliar |
| 3 · A9 Operaciones y recordatorios | auditar recordatorio que queda cargando, notificaciones, prórrogas y reportes; prueba de éxito, timeout, error y reintento, sin enviar avisos reales durante QA. | Pendiente diagnóstico integral |
| 4 · A10 Coherencia integral | Validar Admin, motor, estado de cuenta, recibos, Finanzas (apertura 15/dic), Mi Espacio e Index como consumidores; conservar el diseño aprobado, sin rutas duplicadas. | Pendiente |
| 4 · A11 Saneamiento de regresiones | aislar y resolver las tres pruebas ya fallidas en main sin mezclar cambios financieros, ejecutar suite general y pruebas iPhone/WebKit. | Fallos de base confirmados |
| 4 · A12 Integración y lanzamiento | rama integradora desde main vigente; aplicar #256/#257 y sucesivos cambios en orden, resolver conflictos; QA integral, respaldo y rollback, comparar estados y publicar de manera coordinada con autorización expresa. | Pendiente |

## Puerta de salida común (cada bloque)
- Casos reales representados mediante fixtures reversibles: cuenta mensual/B2,
  un/múltiples accesos, fechas reales, lealtad, descuento, mora, prórroga,
  parcial/cierre, promoción y conflicto, donde corresponda.
- Una sola fuente contable canónica; reconciliar saldo, recibo y evidencia,
  no modificar dinero/servicios de clientes reales para probar.
- Interfaz aprobada; pruebas automatizadas y móvil 320/390 px cuando aplique.
- Documentar cambio, alcance, limitación, resultado, versión y rollback; marcar
  listo sólo con evidencia. Si falla QA, corregir antes de avanzar el dependiente.

## Promoción final
No promover cada ronda por separado. Conservar ramas reversibles, integrar en
un candidato único desde la versión oficial vigente y verificar migraciones
y compatibilidad. Tras autorización del propietario: respaldo y verificación
previa, SQL compatible → Edge → frontend; comprobaciones post-despliegue,
comparación del historial y rollback si no coincide. No cambiar por fuera
de la ruta Index/Mi Espacio, diseño ni datos contables históricos.

## Ronda 2 · checkpoint (8/dic)
- A5/A6: alta ordinaria y recuperación de la misma alta pueden llegar a su dueño
  canónico con sesión/conexión aunque la lectura general esté vencida. La RPC
  verifica precio, estado, identidad y ciclo. Suspender/marcar pendiente usa la
  validación atómica del periodo y conserva el motivo ante un conflicto.
- Clasificación: directa con revalidación atómica (alta ordinaria, decisión de
  estado, captura externa); advertir/confirmar (estado, importe, fecha);
  conservar protección para cambios de calendario, cancelación con movimientos
  y edición que requiera conciliar el saldo; no saltarse autorización, stock
  ni obligaciones. La política remanente está abierta, no se da A5/A6 por cerrada.
- A4: módulos de calendario/cartera/acreditación/caja y fixtures #256 reunidos
  como QA, no migraciones de lanzamiento. La adquisición independiente de
  paquetes y exclusión mensual tienen ahora un delta QA y fixture reversible
  sin confirmar. B2 y cotización común deben completarse antes de activar.
- Pruebas locales antes del fallo del entorno: contrato visual, 30 controles
  de recordatorios, 46 comprobaciones de pagos parciales aprobadas.
  La ejecución SQL interrumpida no se cuenta como PASS; se verificó rollback
  (0 adquisiciones nuevas, 14 pagos previos en QA). Pendiente CI y prueba de
  adquisición real. Candidato no publicado; main no modificado.

## Prioridad Prime Video (8/dic, QA)
- Oficial leído, no editado: catálogo Prime Video 3 meses $99 y una adquisición activa con snapshot $33, cero periodos consumidos. No migrar esa adquisición por inferencia.
- QA transaccional: adquisición real de dos paquetes de $99, replay, servicio mensual $50 independiente, acreditación y precio congelado PASS; integrada con A1–A3, parcial, renovación y caja PASS. El delta de caja se prueba antes/después, no se aplica dos veces.
- Nuevo aislamiento B2: plan/transición, materialización, previsualización, renovación anticipada, cierre y desactivación excluyen contratos marcados prepago del ciclo ordinario. La fecha del paquete no se escribe en calendario mensual. Retiro de guarda provisional B2 sólo en QA. Fixture: contratar antes y después de activar B2 y acreditar uno sin modificar los cargos ordinarios PASS.
- Siguiente: cotización/captura común, presentación y validación de consumidores, conciliación explícita del legado; no lanzar todavía.

- Captura común (QA): cotización por periodo y selección incluye orígenes mensual, acceso y prepago, sin un segundo escritor externo. El registro audita ingreso real, identifica cada adquisición y no deduplica caja contra el paquete. Se permite abono y cobro posterior al ancla sin inventar mora de crédito en un contrato prepagado; se conserva puntualidad efectiva y fecha de cobertura. Anticipo de una renovación futura y otros ajustes requieren casos específicos. Prueba determinista de orden prepago antes de mensual: corregida la conciliación de snapshots para contar sólo orígenes ordinarios, sin borrar ni sobreescribir otros cargos. QA captura mixta, prepago puro, pago tardío, B2, mora/selección anteriores y caja PASS; rollback.


## Cierre prioritario · prueba conjunta 8/dic
- Base oficial sin cambios: `f2c536cf4564b6510cb7c2f0890a6d0e1ff6b88b`.
- Candidato `031e7641b6ef57689df7d98359b212775e15cd29`: generador `scripts/build-admin-qa-bundle.mjs` (sólo emite SQL reversible, no conecta ni publica).
- Aceptación aislada: el primer intento falló ANTES de los fixtures por divergencia de esquema. Faltaban cotización y sincronización por periodo, alta independiente, renovación anticipada y otras funciones. No era un fallo funcional del paquete.
- Se reprodujeron temporalmente en QA 29 definiciones financieras de la oficial, cuatro columnas nuevas de contratos/ciclos, índice parcial de alta independiente y control de renovación anticipada (sin copiar filas de clientes). Las definiciones y ACL consultadas fueron sólo del esquema; no se escribió en producción.
- Una sola transacción con 12 fixtures, cada uno aislado por savepoint: calendario, cartera, acreditación, caja antes/después, adquisición independiente, B2, captura común, presentación, selección, periodos, abono mensual y decisión de mora. Resultado `ADMIN_QA_ALL_SQL_ASSERTIONS_PASSED`. Rollback verificado: 20 clientes, 14 pagos, 0 adquisiciones, 3 operaciones, 14 obligaciones, 0 pagos externos; función nueva ausente e índice anterior restaurado. La base QA permanece anterior al esquema oficial; el generador requiere una base equivalente para repetir la prueba.
- CI en `031e7641`: promociones/vencimientos y fecha de pago aprobados; integridad general todavía en ejecución al consultar.
- A11: prueba de novedades alineada al archivo K3/K5 realmente cargado, con nuevas aserciones de cola legal y fallback. Pendiente resultado CI, no se declara aprobada.
- Antes de producción: empaquetar deltas QA como migración revisada (no desplegar wrappers experimentales), certificar Edge y consumidores de saldo/recibos de cliente, conciliar adquisición legada de $33 con evidencia, resolver o clasificar regresiones de la suite general, respaldo y verificación post-publicación. Fase 2 sigue abierta. No promover el PR todavía.

## Operación diaria de Admin · 10 de diciembre

- **Captura de pagos.** Al actualizar la cotización del mismo periodo se recuperan la selección, los abonos y el motivo de mora de cada obligación. Si el operador ya editó la captura, una obligación nueva requiere selección explícita. Si el periodo se cierra, se pueden consultar los periodos abiertos desde el mismo diálogo. Antes de acreditar se vuelve a confirmar el importe. Ante una respuesta incierta, la pestaña conserva los datos y la clave de la operación al recargar. El operador inicia el reintento.
- **Saldo y prepago.** La lista de clientes y la cabecera de su ficha usan los centavos publicados por el motor. En cuentas por acceso se distinguen los vencimientos de hoy y futuros, incluso con un solo ciclo. Los paquetes se incorporan al exigible cuando corresponde y se muestran por separado en el desglose. Los importes inconsistentes se señalan para conciliación.
- **Compatibilidad del prepago.** La contratación de un paquete usa la acción dedicada `admin_contratar_prepago`. La Edge oficial v19 devuelve acción desconocida antes de cualquier escritura. En la candidata se comprobó en aislamiento el control de sesión y términos, la validación de fecha, el precio íntegro y la conservación de la clave de operación. La comprobación usó el código de la versión desplegada con llamadas de base de datos simuladas.
- **Recordatorios.** Con el modelo financiero canónico se necesita una lectura general y dos lecturas del cliente en paralelo para convenios y comprobantes. B2 requiere también la cotización del ciclo. Si falla la lectura general del panel, el recordatorio puede consultar por sí mismo. Una revisión pendiente o un cambio en los pagos obliga a verificar de nuevo antes de abrir WhatsApp.
- **Gestión y márgenes.** Una respuesta válida con cero clientes permite abrir Opiniones y Promociones. Una respuesta sin la lista de clientes sigue mostrando error. Se ajustaron los márgenes del diálogo de pago, el espacio para fechas y el área táctil de los controles de mora y reconsulta.
- **Verificación local.** Chromium y WebKit cubren cobro, pago parcial, cambio de periodo, reintento, estado operativo, contratación y diez situaciones de recordatorio. La captura se comprobó a 280, 320, 360, 375, 390, 430 y 768 px. También pasaron la verificación general del repositorio, Opiniones oficiales, la navegación completa y la prueba de cola legal. Todas las operaciones de navegador usaron datos de prueba.
- **Contratación histórica de Prime Video, conciliada el 10 de diciembre.** Las condiciones almacenadas en el alta indican `precio_total_promocion = 99` y `precio_periodo_base = 33` para tres periodos. La lectura oficial mostró cero periodos y aplicaciones consumidos, cero pagos y cero capturas externas de esa cuenta desde el alta. El propietario confirmó que tampoco recibió pagos por fuera de GOXION. El importe recibido es $0. La conciliación de este caso no genera recibo, ingreso, cobertura ni un cargo nuevo.
- **Publicación pendiente.** El emisor oficial de documentos obtiene los movimientos mensuales y B2. La consulta de su definición en Supabase confirmó que aún no lee las capturas externas de Admin ni el registro de operaciones del prepago. Antes de activar esta modalidad hay que integrar el recibo de prepago puro, conciliar el recibo de un cobro mixto con sus partidas y comprobar saldos y recibos en Index, Mi Espacio y Finanzas. La prueba local del emisor de PDF pasó para los formatos existentes. Siguen pendientes las migraciones de entrega y la validación física en iPhone. La publicación coordinada requiere autorización del propietario y verificación posterior de A12.

### Regla de prepago para promociones actuales y futuras

El propietario confirmó que Prime Video se paga por adelantado, $99 por tres meses. En el candidato, el catálogo determina la regla por mecánica y duración. Al dar de alta se exige el precio íntegro de cualquier paquete de precio fijo o combo con meses de cobertura. Cada nueva adquisición conserva el precio, la duración y la fecha de activación del servicio indicada en Admin. La cobertura se cuenta desde esa fecha, incluso si el pago se completa días después. El editor permite todos los plazos admitidos por Supabase, de 1 a 24 meses. El selector anterior de servicios abre la ficha con la oferta elegida y deja la confirmación al operador. El escritor mensual rechaza altas nuevas que corresponden al prepago.

Se ejecutaron 13 pruebas SQL reversibles en Supabase de pruebas. Una oferta distinta, un combo de $247.85 por cinco meses, se acreditó desde la captura de Admin. El primer pago se capturó tres días después de la activación. Se reintentó el pago y se comprobó a diario que el saldo siguió en $0 hasta cumplirse cinco meses desde la activación. Se registraron exactamente dos ingresos de $247.85, uno por cada paquete liquidado. Se verificó la reversión de los datos y del esquema de prueba. La contratación histórica de Prime tiene $0 recibidos y su servicio figura inactivo en producción.

### Recibos de paquetes y pagos mixtos · 11 de diciembre

En el candidato, cada captura confirmada que incluye un paquete tiene un recibo por el total recibido. El emisor concilia cada partida con su operación contable y con el pago mensual, abono parcial o abono B2 que corresponda. Los abonos independientes conservan su referencia. En el estado de cuenta, el pago mixto aparece una sola vez y el saldo del periodo incluye los paquetes exigibles de ese mes.

En Supabase de pruebas se ejecutaron 15 archivos de prueba dentro de una transacción revertida. Un pago de $189 desglosó $50 de mensualidad, $99 de un paquete y $40 de otro. Quedaron $59 por cobrar en el segundo paquete. También se comprobó el cierre B2 junto con un paquete, la conservación de un recibo anterior, el acceso por cuenta y la exclusión de una captura con partidas inconsistentes. Al finalizar, QA conservó sus dos documentos previos y cero capturas.

El PDF muestra el desglose. Las dos entradas de Index admiten la referencia del recibo en el selector existente.

### Saldos en Admin, Index y Mi Espacio · 12 de diciembre

Las tres pantallas consultan el mismo estado financiero. En Chromium y WebKit, una cuenta de prueba mostró $59 tras abonar $40 a un paquete de $99 y $0 al liquidarlo, con su próxima renovación. Una mensualidad de $50 más el paquete mostró $149. En B2, $40 exigibles y $60 futuros junto al paquete dieron $139 por pagar hoy. El comprobante ordinario admitió los $50 o $40 correspondientes. Las tres pantallas protegieron el saldo ante un desglose inconsistente.

En Ajustes de notificaciones, al desactivar los avisos la sesión conserva el panel abierto para mostrar la confirmación. Se comprobó el cierre de sesión, el panel de información en WebKit y el avance de las dos actividades de la campaña. Las pruebas distinguen la muestra del 10 % en el espejo y el piloto del 20 % en Admin.

El propietario confirmó que revisó las escenas de prueba y pidió conservar el diseño de Ayuda e Index. Los importes de paquetes y su renovación utilizan las filas y campos existentes. Con la misma cuenta mensual ficticia, las capturas de Ayuda e Index a 390 × 844 px en WebKit coincidieron píxel por píxel con la versión publicada. Los ajustes de márgenes corresponden a Admin.

La publicación coordinada de SQL, Edge y frontend queda pendiente de autorización del propietario.

### Cierre del candidato · 13 de diciembre

| Bloque | Verificación | Siguiente paso |
| --- | --- | --- |
| Ayuda e Index | Se conservan las cuatro entradas HTML oficiales y sus estilos. El paquete se consulta en la fila de servicio o en Desglose. El comprobante B2 usa el importe de la selección y las prórrogas conservan su fecha. Pasaron los seis casos que cruzan Admin, Index y Mi Espacio en Chromium y WebKit. | Cerrar fechas y promociones. |
| Fechas y promociones | El reloj de la cuenta y el del formulario comparten el mismo instante. La matriz reproduce las 23:59:59 y las 00:00:01 de Ciudad de México con un dispositivo en Tokio. En cada motor pasaron 25 casos de Admin, incluidos dos anchos para promociones, siete para mora y periodos y diez situaciones de recordatorio. | Cerrar compatibilidad y suite integral. |
| Compatibilidad | Se cotejaron 21 cuentas ficticias a 390 px y cuatro escenarios también a 320 y 768 px. Fueron 58 pares oficial/candidato por motor. Los 40 pares de casos ordinarios conservaron estructura y geometría. En WebKit los 20 fueron idénticos píxel a píxel. En Chromium coincidieron 16 de 20 y las cuatro diferencias se localizaron en el importe animado o el icono de Goxy. Pasaron las verificaciones de desbordamiento y las interacciones. | Autorización de publicación y comprobación en Safari de iPhone físico. |

Las plantillas de Ayuda, Index y sus dos entradas asociadas coinciden con la base `f2c536cf` al quitar la versión de caché de los scripts. El único CSS de aplicación modificado es el de Admin. Las capturas de los dos navegadores se conservan como artefactos del control **Index 3 · release smoke** del PR #257.

Se conservaron la cartera, la caja y la acreditación del PR #256 dentro del circuito común del #257. La cotización B2 debe conciliar los importes por pagar hoy y por periodo. Admin también respeta el exigible de los contratos B2 antiguos identificados por modo de cobro. Si el motor omite ese importe, Admin pide conciliación. Un calendario contradictorio bloquea el comprobante. Al elegir un vencimiento de $60, el comprobante muestra $60 aunque haya un paquete pendiente de $99.

Finanzas mantiene su apertura el 15 de diciembre de 2026, verificada por lectura en Supabase. Para publicar, tomar una huella del historial y respaldar el frontend y las dos funciones Edge. El ensayo privado revirtió con la huella original y rechazó la reversión con una distinta. Si ya existen pagos aceptados, conservarlos y conciliar antes de revertir. La revisión anterior de escenas del propietario y las pruebas automatizadas se registran por separado de una verificación del candidato final en iPhone físico.


### Revisión de preservación visual · 15 de diciembre

Se conserva el candidato 4e7ac520 como punto de comparación y se trabaja fuera de main. Los cambios de HTML de Ayuda/Index anteriores se limitan a versiones de caché; no se agregan estilos, bloques ni iconos. En Index, el saldo combinado (p. ej. $139 = $40 exigibles + $99 de paquete) se distingue de la autorización de comprobante ordinario: el CTA deja de repetir $40 y el modal existente identifica el alcance Servicios y el importe autorizado. No equivale a admitir un comprobante mixto del cliente; la captura de paquete sigue en Admin y su habilitación de autoservicio requiere contrato de servidor. Prórroga: se verifica que la fecha quede en el campo existente y no haya texto ni bloques nuevos bajo el CTA.

La revisión mantiene la regla de misiones y lealtad de producción del 15/dic. Los SQL de prepago permanecen como deltas QA y requieren empaquetado, ensayo con esquema vigente y despliegue coordinado de Edge; no promover sólo HTML. Las cinco verificaciones verdes corresponden al commit anterior, no certifican estos ajustes hasta que vuelva a pasar CI.
