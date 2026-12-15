# GOXION · Mapa canónico de funciones, propietarios y dependencias

**5/dic/2026 · Documentos de cuenta (Index 3.0 oficial publicado):** Finanzas de Admin → Verificar documento. Único verificador `panel-admin/documents-verifier.js`, sesión oficial y Edge `documentos-cuenta`. No acredita ni modifica pagos; verifica los bytes exactos y firma de servidor. [Contrato, propietarios y privacidad](GOXION_INDEX3_DOCUMENTOS_2026-12-05.md).

## Actualización 26/11/2026 — piloto explícitamente autorizado (v5)

Sólo `ayuda-espejo-feed-v2.html` usa modo pilot, clave exacta casone, sesión/perfil cargados. Aceptación aislada off, ayuda.html intacta. El controlador y CSS de Novedades pertenecen a preview/mi-espacio-v2/release-announcement.{js,css}; no se cargan junto al controlador histórico. La versión y marca de sesión del piloto son independientes; logout permite repetir. V5: acople inicial para estado aceptado o pendiente no bloqueado; sin X/pausa, progreso centrado, CTA final único que consume la versión. Hook opt-in de oferta automática en el propietario legal 21, no duplicar legal ni alterar restricciones 22. Si hay oferta legal pendiente y no diferida, tras aterrizar Goxy esperar 1.8s, liberar fondo y verificar de nuevo estado antes de abrir. Rechazo/restricción/lectura abierta conservan prioridad. Renderer espejo derivado del canónico robot-heads, un único runtime, material vivo sólo en retrato F. Ver [contrato F y evidencia](GOXION_BLOQUE_F_PRESENTACION_2026-11-26.md). No hay cambios de backend ni operaciones; no autoriza lanzamiento general ni cierre de E.

Fecha de revisión: 11/oct/2026. **Conservamos toda la organización actual.** No proponer una cuarta reorganización visual. Conservar Inicio, Clientes, Operaciones y Gestión, además del comportamiento aprobado de Admin/Ayuda/Index.

**Regla de continuidad entre chats y equipos:** además de este registro funcional, consultar `AGENTS.md`, `docs/GOXION_VISUAL_CONTRACT.md` para preservar identidades de Admin/Ayuda/Index y `docs/GOXION_MULTI_DATE_ROADMAP.md` antes de implementar calendarios por perfil. Los cambios visuales pendientes no se consideran cerrados por el mero hecho de pasar pruebas estáticas.

Este registro es la primera consulta obligatoria antes de implementar una función nueva. **No todos los nombres repetidos son errores:** algunos son wrappers, adaptadores de compatibilidad, etapas de un motor o triggers. No eliminar nada sin detectar sus consumidores y probar equivalencia.

**Actualización 13/nov/2026 · quitar servicios con B2:** el botón existente `removeClientService` en `assets/js/admin/03-supabase-v3-writes.js` invoca `admin-acciones → quitar_servicio_cliente` con confirmación. **El propietario de la operación** es la RPC privada `public.goxion_cancelar_servicio_admin_v1`: marca el contrato inactivo (sin borrarlo), audita/retiro de ciclos *proyectados sin pago* y delega la unificación a `goxion_b2_desactivar_cliente` o la nueva generación a `goxion_b2_iniciar_ciclo`. Las operaciones con dinero o comprobante devuelven `409`. No existe segundo aprobador; pagos y recibos quedan en motor V1. Véase `docs/rollback/2026-11-13_cancelacion_servicio_b2.md`.

**Cancelaciones efectivas (14/nov/2026 UTC):** el único propietario es `public.goxion_hacer_efectiva_cancelacion_admin_v1` mediante la Edge oficial `cancelaciones-admin`, fuente `docs/edge/cancelaciones-admin/index.ts`. El botón `gxMakeCancellationEffective` debe recargar y reconstruir la ficha desde `gxReloadAdminClient`; las solicitudes aprobadas siguen activas hasta hacerse efectivas. Véase `docs/CANCELACION_EFECTIVA_OFICIAL.md`. Nunca se escriben por separado solicitud y contrato ni se crean motores de cobro.

## 1. Qué módulo es dueño de cada función

| Necesidad | Dónde se configura (sin duplicar) | Datos y rutas existentes | Qué debe hacer otra sección |
|---|---|---|---|
| Registro / identidad / PIN | Clientes; Gestión → Registro | clientes, registro_solicitudes, activaciones_cuenta; registro-admin, activar-cuenta-goxion | Consultar identidad y estado, sin volver a dar de alta |
| Servicios contratados | Catálogo y expediente de Clientes | servicios, cliente_servicios, servicio_componentes | Consultar contrato, no crear otro catálogo |
| Cuentas madre y perfiles | Gestión → Cuentas y Accesos | servicio_cuentas, cliente_accesos, credenciales_plataforma, credenciales_entregas | Mostrar ocupación o destinatarios usando los contratos reales |
| Cobros y aprobación | Clientes/Operaciones, motor financiero | pagos, periodo-cobro, acciones-financieras, goxion_estado_financiero | Consumir monto, periodo y estado oficial, sin recalcular |
| Mora, lealtad y recompensas | Finanzas y Beneficios | pagos, clientes.pagos_puntuales, goxion_estado_cuenta y complementos | Leer saldos, no inventar fórmulas |
| Misiones y cupones | Gestión → Beneficios → Misiones | gamificacion, cliente_misiones_progreso, beneficios_programados | Recordar avances, jamás acreditar una misión desde campaña |
| Referidos | Expediente/Beneficios | referidos, beneficios_programados | Avisar cambios sin reservar nuevamente beneficios |
| Compensaciones de Trato Justo | Gestión → Beneficios → Trato Justo | trato_justo_compensaciones, acciones-financieras | Informar compensación aprobada |
| Incidencias y fallas | Gestión → Experiencia → Incidencias | alertas, admin-acciones | Notificar a afectados tomando incidencia existente; NO segundo formulario |
| Promociones, combos, descuentos comerciales | Catálogo → Promotions Studio | promociones_catalogo, promocion_items, promociones-admin-beta, acciones-financieras | Enlazar oferta existente, validar elegibilidad y anunciar; NO editar oferta |
| Beneficios programados / descuentos personales | Expediente y Beneficios | beneficios_programados, beneficio_aplicaciones, beneficios-admin-beta | Comunicar un beneficio real sin aplicarlo otra vez |
| Cancelaciones / retención | Operaciones | solicitudes_cancelacion, retencion_ofertas | Avisar el resultado y mostrarlo |
| Opiniones / FEEDBACK | Gestión → Experiencia → Opiniones | opiniones_clientes, opiniones-goxion | Consumir la opinión registrada y misión vigente |
| Campana y notificaciones | Infraestructura compartida | cliente_notificaciones, notificaciones-cliente, cliente_servicio_novedades | Insertar avisos legítimos sin reconstruir bandeja ni estados leído/no leído |
| Notificaciones internas / Discord | Operaciones | notificaciones_admin, notificar-goxion | No confundir alerta de operador con campaña al cliente |
| Realtime | Infraestructura compartida | goxion_realtime_invalidate, core/realtime.js | Invalidar y refrescar módulos sin recargar o cerrar toda la pantalla |
| **Comunicaciones (futuro)** | Emisión y seguimiento **exclusivamente** | Campañas, selección, programación, bitácora **aún por desarrollar** | Consultar fuentes anteriores. Nunca convertirse en segundo editor de negocio |

## 2. Frontend Admin: ubicación de los controladores

El HTML oficial carga 39 scripts, contando core y librerías. El orden de carga es parte del contrato. Los siguientes archivos están en assets/js/admin/:

| Archivo | Área que gobierna o complementa |
|---|---|
| 01-01-inline.js | Lógica histórica del panel, cliente, expediente y eventos de UI |
| 02-admin-supabase-layer.js | Sesión Admin, carga, transformación de datos, conciliación financiera |
| 03-supabase-v3-writes.js | Escrituras y adaptadores; aprobación reciente vía GOXION_FINANCIAL_ACTIONS |
| 04-admin-v4-fixes.js | Misiones: reiniciar progreso y nueva ronda de cupón |
| 05-admin-v5-inventory.js | Inventario |
| 06-admin-operations-ui.js | Navegación, resumen, expediente y funciones base |
| 07-admin-ops-v2.js | Constructor de misiones, notificaciones, revisión y pagos |
| 08-admin-payment-referral-guards.js | Guardas y wrappers de pagos/referidos |
| 09-admin-v4-ergonomics.js | Manejo y experiencia de referidos |
| 10-admin-v6-referral-linking.js | Referidos vinculados y sincronización |
| 11-admin-v9-cycle-ui.js | Modo del ciclo de cobro |
| 12-admin-v10-trato-justo-controller.js | Compensación individual |
| 13-admin-ayuda-bridge-controller.js | Puente operativo, incidencias, novedades y solicitudes |
| 14-admin-mobile-controller.js | Navegación móvil y expediente |
| 15-admin-catalog-controller.js | Catálogo en Admin y acciones adaptativas |
| 16-admin-filters-pin-controller.js | Filtros y PIN |
| 17-admin-loyalty-controller.js | Lealtad masiva |
| 18-admin-responsive-controller.js | Ajustes responsivos |
| 19-admin-trato-justo-masivo-controller.js | Compensación masiva |
| 20-admin-security-controller.js | Cancelaciones, credenciales y controles |
| 21-admin-smart-operations-controller.js | Operaciones inteligentes, cuentas madre, asignaciones |
| 22-admin-registration-controller.js | Registro y activación |
| 23-admin-beta-13-access-controller.js | Acceso técnico, perfiles, diagnóstico y producto; utilizado en oficial |
| 24-admin-beta-18-central-billing-hooks.js | Puentes pequeños al motor financiero |
| 25-admin-beta-19-controller.js | Gestión, experiencia, controlador previo de promoción, expediente |
| 29-promotions-studio-v2.js | Promotions Studio actual; reemplaza métodos del controlador previo |
| 26-admin-beta-19-5-behavior.js | Wrappers de expediente |
| 27-admin-beta-19-8-behavior.js | Wrapper de subsecciones |
| 28-admin-beta-20-benefits.js | Beneficios programados, modal y estado |
| 29-admin-beta-22-behavior.js | Archivo pequeño de compatibilidad; no quitar por tamaño |
| 30-admin-audit-closure.js | Ajustes finales y wrappers de expediente/cobro |
| 31-admin-realtime.js | Actualizaciones parciales en tiempo real |

**Funciones globales con más de una capa/definición observada:** gxOpenClientFocus, gxSettingsView, goAdminTab, gxFocusSection, gxPromoSave, gxPromoLoad, gxUpdateOperationsSummary, gxReloadAdminClient. Antes de sobrescribir una función window.*, rastrear dónde fue declarada, guardada como referencia y modificada posteriormente. El hecho de que aparezca varias veces NO basta para retirarla.

### Servicios compartidos y superficies del cliente

- assets/js/core/runtime.js: directorio central de endpoints y token de sesión.
- assets/js/core/financial-actions.js: **contrato actual de escrituras financieras**.
- assets/js/core/financial-engine.js: comparación/selección compatible del estado de cuenta.
- assets/js/core/realtime.js: invalidación compartida.
- assets/js/ayuda/02-client-supabase-layer.js: carga de datos privados y compatibilidad financiera.
- assets/js/ayuda/04-client-notifications-realtime.js: campana oficial del cliente.
- assets/js/ayuda/15-promotions-catalog-c1.js y 16-cart-v2.js: catálogo promocional y carrito.
- assets/js/index/01-index-supabase-layer.js: estado de cuenta en Index.
- assets/js/opiniones/store.js, ayuda.js y admin.js: registro de opiniones, presentación y moderación.

## 3. Edge Functions Supabase: rutas que ya existen

Al corte: **46 Edge Functions ACTIVE**, de ellas **19** con sufijo beta/preview. Algunas rutas beta son dependencias de páginas oficiales; no apagar automáticamente.

| Propietario lógico | Endpoints existentes |
|---|---|
| Autenticación y Mi Espacio | login-admin; login-goxion; login-goxion-beta; mi-espacio; mi-espacio-beta |
| Datos y acciones administrativas | admin-datos; admin-datos-beta; admin-campos-beta; admin-acciones; admin-ajustes; admin-ajustes-beta; admin-operaciones; admin-operaciones-beta |
| Registro | registro-goxion; registro-admin; activar-cuenta-goxion |
| Cobros, periodos y estado financiero | periodo-cobro; periodo-cobro-beta; estado-cuenta-beta; estado-financiero; acciones-financieras |
| Trato Justo | trato-justo; trato-justo-beta |
| Promociones y beneficios | promociones-admin-beta; promociones-catalogo; beneficios-admin-beta |
| Inventario | inventario; inventario-beta; inventario-publico; inventario-publico-beta |
| Cuentas, accesos y credenciales | accesos-admin-beta; accesos-cliente-beta; cuentas-plataforma-admin; cuentas-plataforma-admin-beta; credenciales-admin; credenciales-admin-beta; credenciales-cliente |
| Atención y mensajes | notificar-goxion; notificar-goxion-beta; cancelaciones-admin; cancelaciones-cliente; novedades-cliente; notificaciones-cliente; opiniones-goxion |
| Auditoría / laboratorio | autotest-goxion; comunicaciones-admin-preview (solo lectura, no permite enviar) |

**Dependencias especialmente sensibles:**
- La vista Admin oficial consume beneficios-admin-beta, promociones-admin-beta y accesos-admin-beta.
- Ayuda e Index consumen estado-cuenta-beta para compatibilidad además del estado financiero actual.
- Promotions Studio guarda a través de acciones-financieras, que invoca promociones-admin-beta y la rutina goxion_guardar_promocion_v2.
- La bandera notificar_cliente en Promotions Studio es **metadato**, no constancia de un mensaje entregado.

## 4. Operaciones y efectos automáticos en PostgreSQL

La base contiene 37 tablas de negocio, 58 funciones SQL y 50 triggers propios. Esta lista ubica efectos secundarios que el frontend NO debe volver a ejecutar.

| Evento de escritura | Motor automático o efecto registrado |
|---|---|
| Insertar/actualizar pagos pagados | Consumir beneficios, promociones y retención; cerrar compensación Trato Justo, emitir aviso, invalidar Realtime |
| Reclamar cupón de misiones | goxion_sync_cupon_misiones_beneficio reserva el beneficio; puede crear notificación interna |
| Referido que cumple/reclama | goxion_sync_referido_beneficio y goxion_notify_referral_progress |
| Avance de misión | goxion_notify_mission_progress, Realtime |
| Beneficio aplicado | goxion_notify_beneficio_cliente, Realtime |
| Contrato de cliente | goxion_apply_master_account_to_client_service, goxion_sync_cliente_accesos, novedades |
| Acceso/credenciales | goxion_validate_cliente_acceso, novedades, invalidación |
| Pago en revisión | goxion_notify_payment_review |
| Cancelación | goxion_notify_cancelacion_cliente |
| Pedido/actividad interna | goxion_notify_order_activity |
| Cambiar cuenta madre | goxion_sync_cuenta_email_to_clients |
| Registros operativos | Triggers de actualización/Realtime |

**Cadena financiera que se debe conservar:** goxion_estado_cuenta_core_v1 → goxion_estado_cuenta → goxion_estado_cuenta_beneficios → goxion_estado_financiero. Son etapas encadenadas, no cuatro motores independientes. GOXION_FINANCIAL.selectCompatibleState compara fuentes en la interfaz.

**Rutas antiguas de aprobación de pago existentes:** admin-acciones.aprobar_pago; admin-operaciones.aprobar_pago; periodo-cobro.aprobar_pago_periodo. Ruta principal actual: GOXION_FINANCIAL_ACTIONS.approvePayment → acciones-financieras. **No está demostrado un doble cobro**, pero sí múltiples rutas con reglas de escritura: no añadir otras y auditar dependencias antes de retirar.

**Excepción deliberada:** el trigger goxion_asignar_promocion_on_servicio devuelve NEW y no aplica promocionalmente nada. La adquisición actual debe ser explícita por goxion_adquirir_promocion; NO reactivar asignación implícita.

**Integración delicada:** opiniones-goxion guarda opiniones; luego el JavaScript de Ayuda intenta completar FEEDBACK mediante completarMisionInteligente. No es una transacción única de backend. Preservar misiones históricas y probar fallos parciales.

## 5. Decisión obligatoria antes de una implementación

1. **REUTILIZAR:** si hay lógica oficial, solo consumir datos/invocar su API; no construir otra. Ej.: anunciar una promoción de Studio.
2. **EXTENDER:** si falta capacidad en el módulo dueño, ampliar contrato existente y registrar pruebas; no abrir un camino paralelo. Ej.: programar recordatorio a partir del avance de misiones.
3. **CREAR:** solo si el evento/operación no tiene propietario existente; definir quién la posee, validación, persistencia y notificaciones.
4. **BLOQUEAR Y REVISAR:** pagos, credenciales, descuentos, permisos y suspensión nunca se duplican, ni siquiera para simplificar una pantalla.

### Checklist para cada cambio

- [ ] Pantalla propietaria actual localizada.
- [ ] Archivo JS y funciones globales relacionadas identificados.
- [ ] Endpoint Edge y llamadas RPC/SQL identificados.
- [ ] Tablas y triggers secundarios revisados.
- [ ] Se descarta recrear automatismos existentes.
- [ ] Cambio sin alteración de navegación/estética aprobadas.
- [ ] Pruebas existentes y escenario de regresión específico ejecutados.
- [ ] Se anota cómo volver atrás y se actualiza esta matriz.

## 6. Aplicación al futuro módulo Comunicaciones

**No será otra pantalla para crear promociones, descuentos, fallas o misiones.** Será una interfaz para seleccionar información ya existente, escoger audiencia real, previsualizar, enviar/programar y consultar historial. El motor de negocio permanece donde está hoy.

- Misiones: consultar gamificacion + cliente_misiones_progreso, excluir completadas al emitir.
- Ofertas: seleccionar promociones_catalogo; comprobar elegibilidad, stock, vigencia, precio y acumulación desde backend existente.
- Incidencias: partir de alertas/Experiencia; mostrar acción opcional Notificar afectados EN el módulo de Incidencias.
- Cobros: consultar el estado y fechas oficiales; no usar la aproximación por día del prototipo.
- Beneficios: notificar sobre registros aprobados, no calcular ni conceder otros.
- Entrega: escribir en cliente_notificaciones de forma autorizada, con dedupe_key, auditoría y campana notificaciones-cliente.
- Programación: fecha límite en texto no es expiración real. No se observó pg_cron instalado al corte; se requiere un scheduler validado para campañas reales.

La beta preview/comunicaciones es **solo un prototipo aislado**, no está integrada en la navegación aprobada. Puede evolucionar únicamente después de pasar por esta revisión de dependencias.


### Nota de Comunicaciones: selección manual restringida

La beta permite editar la propuesta de destinatarios sin crear otro sistema de clientes. Los cambios se guardan solo en memoria de navegador por motivo/promoción. Para una implementación real, **la API debe recalcular y validar en servidor cada destinatario** (incluidos agregados manualmente) y aplicar suspensión, estado de misión, fecha financiera, elegibilidad de promoción y límites de frecuencia. El cliente jamás podrá saltarse el módulo propietario por haber marcado un botón de «Agregar».

### Comunicaciones oficiales desde octubre de 2026

Propietario: Gestión → Experiencia → Comunicaciones (comunicaciones.html). Edge Function única comunicaciones-admin-preview (nombre heredado), comandos de validación, envío, agenda e historial; SQL goxion_comunicaciones_emitir y goxion_comunicaciones_procesar_agenda; tablas goxion_comunicacion_campanas, goxion_comunicacion_entregas y goxion_comunicacion_agenda. Emite avisos en cliente_notificaciones y utiliza cron cada 15 minutos. Reusa Finanzas, Misiones y Promotions Studio, sin crear motores comerciales paralelos. Véase docs/COMUNICACIONES.md.

## 7. Fuentes de verificación

- admin.html, ayuda.html e index.html y su orden de scripts.
- assets/js/core/runtime.js; financial-actions.js; financial-engine.js.
- docs/REALTIME.md y docs/COMUNICACIONES.md.
- scripts/verify-integrity.mjs, browser-smoke.mjs, cart-v2-smoke.mjs, realtime-notifications-smoke.mjs y pruebas de opiniones.
- Inventario vivo de Supabase: Edge Functions, esquema de tablas, rutinas, triggers y estados.

**Límite de evidencia:** este mapa agrupa responsabilidades identificadas por inspección de código y base; no equivale a una certificación funcional de cada ruta. Para retirar una capa de compatibilidad o mover escrituras se requiere prueba autenticada de extremo a extremo.

**Principio permanente:** mejoramos el Admin que ya existe; no lo rediseñamos por cuarta vez.

### Calendario por servicio (fase sombra)

El cálculo vive en la **Edge estado-financiero** y su módulo puro de simulación, no en Ayuda ni Index. Entrada Admin solo por beta **preview/calendario-financiero/index.html**. Todos los calendarios existentes siguen heredando el día del cliente; no se han modificado fechas o pagos. Próximo trabajo: obligación y aplicación de pagos por servicio/rango de fechas, integración al flujo aprobado de **acciones-financieras**, después Index y por último ajuste mínimo del texto de Ayuda. Ver **docs/CALENDARIO_FINANCIERO.md**.


**Calendarios por perfil X2 (beta):** clientes que poseen una fila `cliente_servicios.nombre` como «YouTube Premium (x2)» ahora pueden simular fechas independientes por perfil, pero el contrato sigue siendo una sola fila y los importes desglosados son estimativos. El acceso de prueba va en el acordeón **Servicios** del expediente Admin; no hay otra navegación principal, ni modificación visual a Ayuda o Index. La Edge oficial `estado-financiero` sigue siendo fuente única.



### Editar acceso · jerarquía visual unificada (octubre 2026)

Solo se ajustó la presentación del expediente de **Admin → Clientes → Servicios → Editar acceso**. Contrataciones X2 permanecen agrupadas y su detalle técnico aparece al abrir el servicio; se eliminó dentro del editor el recuadro duplicado «MÚLTIPLE» y las explicaciones repetidas. Se sustituyó «1 acceso real» por ninguna cabecera adicional para un único acceso, y los X2 muestran simplemente «2 accesos». Los accesos repetidos se identifican como «Acceso 1» y «Acceso 2».

Los controles existentes de correo, estado del beneficio, perfil/PIN y grupo/licencia conservan sus mismos manejadores de datos y se normalizaron a **46 px**, etiquetas de 11 px y valores de 14 px, exclusivamente con CSS limitado al expediente Admin. Las notas sobre contraseñas personales permanecen en texto compacto. No modifica Supabase, Ayuda, Index, credenciales ni políticas de uso. Validación automatizada: `scripts/calendario-admin-integracion-smoke.mjs`.



### Regla permanente · Compactación inteligente y auditoría visual de GOXION (octubre 2026)

**Aplicada en Admin → Clientes → Servicios → Editar acceso**: los campos cortos relacionados **Perfil + PIN** comparten una fila proporcional (1.6 : 1), altura uniforme 46 px y separación 10 px, usando la clase `gx-tech-compact-pair`. El CSS está limitado a `.gx-focus-v3 .gx-service-access-details` y conserva sus controladores, validaciones y reglas de negocio. En contenedores de anchura igual o inferior a 245 px, la fila vuelve a una columna; **la condición se basa en el ancho real del editor**, no simplemente en el tamaño de la pantalla. Las invitaciones personales no reciben una fila PIN artificial.

**Criterio para cambios visuales futuros, también en nuevos chats**: compactar campos cortos solo cuando caben con holgura, compartir línea sin sacrificar proporción, labels ni tamaños táctiles; no compactar correos, contraseñas o selectores de longitud variable. Preferir retículas con `minmax(0,...)`, `min-width:0`, alturas coherentes y caída responsive por contenedor. **Antes de entregar**, comprobar en pantalla móvil pequeña y normal (280/320/360/375/390/430 px) y ancho mayor: sin scroll horizontal, solapamiento, truncado inesperado, saltos de altura ni distorsión de controles. Verificar además que no se afecten X2, invitaciones personales, cuentas completas ni funciones de edición.

**No copiar diseños entre aplicaciones**: Admin, Ayuda e Index tienen experiencias visuales y CSS distintos; compartir principios de jerarquía, densidad y pruebas, pero mantener los componentes, proporciones concretas y estilos encapsulados por experiencia. No reestructurar Admin, no volver a crear bloques duplicados para funciones existentes. El test estático forma parte de `scripts/calendario-admin-integracion-smoke.mjs`.



### Contraseña de cuenta compartida · cierre de regresión (octubre 2026)

En **Admin → Clientes → Servicios → Editar acceso**, el orden visual del acceso compartido es: perfil + PIN (fila compacta), cuenta compartida y contraseña (acción **Gestionar** alineada a la derecha del título). No se crean nuevas secciones ni opciones de credenciales. La ficha del cliente es un overlay; antes el botón cambiaba la pestaña subyacente a Ajustes pero dejaba el overlay abierto, aparentando no funcionar. La acción corregida **cierra primero la ficha, reutiliza la ruta existente Ajustes → Credenciales y selecciona la plataforma/cuenta madre en el formulario existente**. No publica ni modifica ninguna contraseña al tocar Gestionar.

El CSS está aislado al detalle de Servicios en Admin y vence las reglas móviles previas que centraban el botón y apilaban la fila. Perfil, PIN, cuenta, campos de invitación y acciones existentes conservan su semántica. Se eliminaron las redundancias visuales «Cuenta: Cuenta Principal» y «Asignado» cuando el selector ya muestra una cuenta vinculada; «Pendiente» permanece visible cuando falta asignación.

Cobertura permanente: `scripts/admin-access-password-smoke.mjs` incluido en `npm run test:calendario` y `npm run verify`, más validación responsive de 280/320/345/375/390/430/768 px. Mantener en futuras solicitudes la regla de **no sustituir el flujo financiero ni trasladar estilos a Ayuda/Index**. El efecto visual final en Safari real sigue sujeto a comprobación de dispositivo.


### Calendarios por acceso — persistencia aislada (fase A, octubre 2026)

**Dueño del cálculo y sesión:** `docs/edge/estado-financiero/index.ts` y `calendario-beta.mjs`. **Dueño de los registros:** `public.goxion_calendario_accesos` con claves reales `cliente_accesos.id`, auditoría `goxion_calendario_auditoria`; migración versionada en `supabase/migrations/202610110001_calendario_accesos_sombra.sql`. **Dueño de la pantalla:** `preview/calendario-financiero/index.html`, montada desde `assets/js/admin/32-admin-calendario-beta.js` en **Clientes → Servicios**.

Acciones bajo `X-Admin-Token`: `listar_calendarios_beta`, `simular_calendario_beta`, **`guardar_calendario_beta`** (usa RPC transaccional `goxion_guardar_calendario_contrato_borrador`). En guardado se exige correspondencia de todos los accesos activos y suma exacta del precio contractual, con auditoría. Las fechas de perfiles X2 pueden diferir aunque haya una sola contratación comercial.

**NO** generar cargos, modificar pagos/pagos_parciales, mover períodos ni mostrar los importes sombra como deuda en Index o Ayuda. Falta conciliación de obligaciones independientes en `acciones-financieras` y lectura del cliente con `X-Client-Token`. Evitar otro panel o controlador financiero paralelo. Pruebas `npm run test:calendario`: 56 casos matemáticos más simulación de interfaz y guardado X2. La operación SQL fue probada con `ROLLBACK` y los calendarios de clientes existentes siguen sin migrar. Ver `docs/GOXION_MULTI_DATE_ROADMAP.md`.


### Conciliación por fechas · Lealtad, descuentos, misiones y mora (fase B1 sombra)

El único motor oficial de importes permanece en `public.goxion_estado_financiero`, que consume `goxion_estado_cuenta_core_v1`, `goxion_estado_cuenta`, `goxion_estado_cuenta_beneficios`, `goxion_beneficios_periodo` y `goxion_promociones_periodo`.

Módulo nuevo y puro `docs/edge/estado-financiero/calendario-conciliacion.mjs`: **lee** el total oficial y sus categorías `descuentos.{promociones,lealtad,especiales,trato_justo,programados}`, `cargos.{mora,reactivacion}`; identifica cupones reclamados de misiones **solo** mediante `beneficios_programados` con `origen='misiones'`. Se ejecuta exclusivamente bajo sesión Admin dentro de `simular_calendario_beta`, como `calendario.conciliacion`. Usa reparto determinista de centavos, valida subtotal, promociones, descuentos, cargos y total oficial. No recalcula reglas ni consume beneficios.

**Invariante crítico:** `cobrable:false`, `desglose_de_obligaciones_autorizado:false` y `modo:"conciliacion_sombra"` aun cuando la aritmética cuadre. No crear endpoint cliente con esos importes, no cambiar `pagoActualInfo` ni aprobar un comprobante por el importe sombra; faltan mora por vencimiento, elegibilidad de descuentos/cupones por obligación, cobertura por ciclo y aplicación de pagos idempotente. El resultado de Index/Ayuda no fue modificado. Casos: `scripts/calendario-conciliacion-smoke.mjs` + `scripts/calendario-conciliacion-edge-smoke.mjs`; incluidos en `npm run verify`. Ver `docs/GOXION_MULTI_DATE_ROADMAP.md`.



### Abonos por obligación · frontera B2 (12/oct/2026)

**Función preexistente:** `assets/js/core/financial-actions.js` implementa `registerPartialPayment({clienteId,saldoRestante,periodoEsperado})` y acuerdos `pactPaymentDate()`; el punto de entrada Admin es `assets/js/admin/07-admin-ops-v2.js`/guardias 08. Ese campo es **saldo faltante**, no cantidad propuesta por el cliente. La Edge `acciones-financieras` registra el parcial del período global en `pagos_parciales`; Index no permite aún un abono libre de autoservicio.

**Extensión B2 sin modificar producción:** `goxion_obligaciones_sombra`, `goxion_abonos_sombra`, `goxion_imputaciones_sombra` y `goxion_b2_auditoria`, creadas por las migraciones `202610120001`, `002`, `003`. Única clave obligación: `cliente_acceso_id + ciclo_inicio`. No crear acciones de pago reales desde estas tablas; no borrar mora automáticamente por una propuesta. Seguridad con RLS, permisos service_role, claves de idempotencia y bloqueo de propuestas concurrentes. Tests `npm run test:calendario:abonos` (15 política + 33 estructura), verificación SQL reversible. El problema restante es conectar la aprobación real al gateway transaccional: el `registrar_pago_parcial` heredado escribe en varios pasos. Hasta entonces, NO agregar control nuevo en Index ni un panel administrativo paralelo.



### B2 · RPC segura para propuesta de abono (12/oct/2026)

Migración `supabase/migrations/202610120004_solicitar_abono_sombra_rpc.sql`: función `goxion_solicitar_abono_sombra(cliente_id,obligacion_id,monto_centavos,clave_idempotencia,comentario)`. **Únicamente `service_role` puede ejecutarla**; la futura Edge debe verificar el `X-Client-Token` y derivar el ID del propio cliente. Esta RPC comprueba cuenta no suspendida, comprobante fuera de revisión, propiedad del acceso, obligación conciliada, importe menor al saldo y ausencia de solicitudes activas o imputaciones pendientes. Bloquea filas `FOR UPDATE`, admite reintentos con la misma clave sin crear otra solicitud, rechaza uso de una clave con datos diferentes y devuelve `cobrable:false`/`requiere_revision:true`.

Prueba SQL sobre contrato X2 dentro de `BEGIN/ROLLBACK`: primera propuesta, reintento idempotente, clave conflictiva, segundo intento concurrente, intento de otro cliente, pago completo enviado al flujo normal; **todo aprobado**, sin filas persistidas tras reversión. Permisos: `anon=false`, `authenticated=false`, `service_role=true`. En producción no hay pagos parciales registrados; las tablas B2, su auditoría y las nuevas solicitudes siguen vacías.

**Queda pendiente** el endpoint autenticado del cliente, comprobante y operación real de aprobación/transacción que asigne el abono y recalcule mora, promociones, lealtad y saldo por obligación. No se habilitó Index ni se modificó `acciones-financieras`, por lo que las cuotas y descuentos actuales siguen iguales. Un abono solicitado no evita mora ni acredita cobertura hasta que se revise y apruebe; los acuerdos para cambiar el corte requieren autorización.


## Paso B2 · Pago parcial administrativo transaccional (12/oct/2026)

**Hecho y desplegado en producción (gateway `acciones-financieras` v7):** se versionó su código en `docs/edge/acciones-financieras/index.ts`, que antes solo estaba desplegado en Supabase. La acción preexistente `registrar_pago_parcial` conserva **el mismo contrato de Admin** (cliente, saldo restante, período esperado, respuesta `resultado.pago_parcial`), pero reemplaza sus tres escrituras sucesivas por `public.goxion_registrar_pago_parcial_atomico`, migración `supabase/migrations/202610120005_pago_parcial_atomico_legacy.sql`.

La RPC bloquea al cliente para serializar operaciones, lee el estado oficial después de adquirir el bloqueo, verifica período y saldo actual, desactiva el parcial anterior, inserta el nuevo y actualiza el estado de revisión **en una sola transacción**. Acepta `operation_id` único (puede ser generado por el gateway o pasarse como `clave_idempotencia`) para devolver un reintento equivalente sin volver a abonar. Un parcial no puede superar el saldo, ni repetir el mismo período activo; los índices únicos complementan las guardas. La función está revocada para `public`/`anon`/`authenticated` y solo la ejecuta `service_role` desde Edge con `X-Admin-Token`.

**Verificaciones alcanzadas:** 19 guardas de código + 19 casos simulados del gateway = 38; la RPC se probó con una transacción que terminó en `ROLLBACK` (idempotencia, saldo, periodo, propiedad), sin registros persistidos. Después del despliegue: 22/22 estados oficiales, 0 divergencias, 28 pagos originales y 0 `pagos_parciales` en producción. Código en GitHub idéntico a Edge v7.

**Limitación que NO debe confundirse con pago B2 habilitado:** esta mejora aplica al *pago parcial del período global* que administra GOXION; no acredita obligaciones por acceso. Tampoco conecta una solicitud de abono de Index ni cambia mora por vencimiento, cupones o descuentos distribuidos. La validación adicional de mora después de un abono aprobado no se pudo ejecutar sobre cuenta real por una restricción de seguridad del entorno; queda como requisito explícito para activar autoservicio. Se conservan sin cambios Index, Ayuda y la aprobación habitual de pago completo.

**Próximo bloque seguro:** completar motor de obligaciones por ciclo con beneficios elegibles, y diseñar flujo autenticado de propuesta/comprobante → revisión de Admin → imputación idempotente de **pago aprobado** → recálculo por vencimiento. No llamar a `goxion_solicitar_abono_sombra` desde la web pública antes de esa integración y validación.


**Refuerzo de Admin y Safari:** `assets/js/core/financial-actions.js` reutiliza una clave de idempotencia mientras cliente, período y saldo faltante sean iguales; un reintento por pérdida de respuesta o doble toque no crea otro pago. Si cambian cliente, período o saldo, utiliza una clave nueva. `admin.html` actualizó la referencia de caché. Prueba adicional: `scripts/pago-parcial-retry-client-smoke.mjs` (9 casos; total nuevo 47 guardas y simulaciones del flujo atómico). Se mantiene idéntico el diseño de Admin.


### Imputación financiera B2 de comprobantes aprobados (12/oct/2026)

**Dueño único:** `acciones-financieras`, ahora versión 8 en `docs/edge/acciones-financieras/index.ts`. Su acción `preparar_imputacion_sombra` es exclusivamente administrativa (token `X-Admin-Token`) y usa `goxion_preparar_imputacion_sombra`. No desplazar la aprobación histórica de `aprobar_pago` ni el flujo de `registrar_pago_parcial`.

**Origen:** solo `pagos.estado='pagado'`; el texto `pagos.periodo` admite formatos históricos en español y se normaliza al primer día del mes con `goxion_periodo_pago_canonico`, sin reescribir la tabla oficial. Cliente y mes deben coincidir con la obligación, los importes no pueden superar comprobante u obligación, y se audita toda propuesta. **Nunca acredita**; respuesta `acreditada:false`. Los parciales continúan limitados a su semántica legacy y no pueden duplicar un pago completo.

**Persistencia:** `goxion_imputaciones_sombra`, clave de idempotencia única y transacción aislada. Conservar la frontera: no habilitar acción en Index/Ayuda ni emitir cobros individualizados hasta resolver cobertura y beneficios por acceso. Pruebas `scripts/imputacion-sombra-b2-smoke.mjs`.


### B2 · Gestión técnica de obligaciones (octubre 2026)

**Único propietario administrativo de la operación financiera:** \`docs/edge/acciones-financieras/index.ts\` (Edge \`acciones-financieras\` v10), bajo sesión \`X-Admin-Token\`. Acciones **internas** \`preparar_obligaciones_sombra\`, \`preparar_imputacion_sombra\`, \`confirmar_imputacion_sombra\`, \`resumen_obligacion_sombra\`. No crear un segundo controlador/panel y no enseñar estas acciones al cliente.

Backend: \`goxion_preparar_obligaciones_calendario_sombra\` valida por omisión sin insertar; registra sólo cuando Admin confirma expresamente y todos los accesos, fechas, precios y período cuadran **sin ajustes sin atribuir**. \`goxion_confirmar_imputacion_sombra\` bloquea dinero confirmado por recibo aprobado y verifica versión actual de calendario, sin alterar \`pagos\`, \`pagos_parciales\` o \`clientes\`; \`goxion_resumen_imputacion_sombra\` devuelve saldos **proyectados, no oficiales**. Bloquear cualquier intento de acreditar por acceso cuando existan descuentos, beneficios, cupones, mora o comprobantes parciales pendientes.

Protecciones y pruebas: migraciones \`202610120007\`, \`008\`, \`009\`; \`scripts/confirmar-imputacion-b2-smoke.mjs\` y \`scripts/obligaciones-b2-integracion-smoke.mjs\`, incorporadas a \`npm run verify\`. No hubo aceptación de extremo a extremo sobre comprobante real por limitación de seguridad; el conjunto de tablas B2 sigue vacío y \`mi_estado\` no cambia. **No es momento de integración visual**: primero cerrar aprobación atómica de pago total (hoy \`periodo-cobro\` v3 tiene múltiples escrituras) y atribución individual de lealtad, cupones y mora.


### Novedades informativas · candidato de lanzamiento F (26 nov 2026)
Propietario único: `assets/js/ayuda/20-release-announcement.js` / `GOXION_RELEASE_202610`, con stylesheet `assets/css/goxion-release-v2.css`. Consume `getCurrentClientKey`, perfil cargado, token de runtime central y cola `GOXION_LEGAL_V2`; no es escritor comercial ni de consentimiento. La presentación por capítulos es una variante excluyente del mismo controlador, sólo con opt-in en HTML; espejo y aceptación permanecen `off`. No duplicar modales ni handlers. `nov2026-mi-espacio-lanzamiento-v1` queda reservado (sin visto ni activación hasta autorización). Reversión de la rama y cache bust al promover según contrato de F; legado permanece únicamente para consumidores de edición anterior.


### Residuales de salida · 26 nov 2026
- `experiencia-servicio-admin` v2 producción / v7 QA: propietario de consultas de expediente y calificaciones y su revisión; Admin consumidor único `37-admin-experiencia-servicio.js`, sesión HMAC interna, agrupación de lecturas, detención 401, diagnósticos categóricos sin secretos. No crear otra fuente financiera ni otra ruta de compensación. QA 200/200, prod invitado 401; falta sesión auténtica productiva.
- `admin-operaciones` v15 y `credenciales-cliente` v7 producción: decodificación segura de token, rechazo inválido 401; credencial ajena/inexistente 404, vista única preservada. QA rechazo y vista única (200/409 concurrente) certificados con datos ficticios. No usar rutas de aprobación retiradas, ni alterar fórmula/solicitar secretos. Véase [registro §12](GOXION_ESTADO_CANONICO_Y_REGISTRO_PRUEBAS_2026-11-26.md).


### N1 · Transporte push (candidato K5, 29/11/2026)
Propietario único: Edge push-cliente y SQL goxion_push_*; no segundo emisor. La identidad oficial y el presupuesto por cliente se preparan sin abrir gate. El futuro indicador Admin contará clientes únicos con dispositivos oficiales vigentes y elegibilidad legal, no instalaciones piloto ni entregas aceptadas como recepción confirmada. Control de pausa y estado de campaña en N2, sin leer endpoints/llaves. Ver [registro N1](GOXION_BLOQUE_N1_TRANSPORTE_SEGURO_2026-11-29.md).

### Pago externo por fecha efectiva (candidato, 7/dic/2026)
La opción vigente «Marcar pagado» de la ficha conserva el mismo escritor y formulario.
`panel-admin/app.js` consulta `acciones-financieras → admin_cotizar_pago_externo` cada vez que cambia la fecha recibida. La fecha explícita llega a `goxion_admin_cotizar_pago_externo_fecha_v1`, que valida elegibilidad y delega al cotizador único por periodo. El alias sin fecha conserva la lectura actual para clientes antiguos. `admin_registrar_pago_externo → goxion_admin_pago_externo_v1` recotiza bajo bloqueo y llama al escritor canónico; no hay un segundo escritor. La atestación de fecha vive en la operación administrativa y en el registro de auditoría existente. No exponer esta RPC a clientes ni usarla como descuento manual.

### Admin · promociones vigentes y períodos simultáneos (oficial publicado 7/dic/2026)
El formulario de altas consume `admin-datos.promociones_activas` con revisión y usa la acción oficial `promocion_adquirir`. El adaptador `goxion_admin_adquirir_promocion_v1` valida identidad de operación, estado legal, revisión y ciclo y delega a `goxion_adquirir_promocion`; no replica reglas comerciales. Edge oficial acciones-financieras v19 y admin-datos v15, PR #255, CI focal y publicación HTTPS PASS. Véase [registro de liberación](GOXION_ADMIN_PROMOCIONES_Y_VENCIMIENTOS_2026-12-07.md). El saldo exigible multi-periodo se presenta separado de las obligaciones futuras, sin alterar contabilidad.

## Evolución operativa Admin · captura flexible y resiliencia (08/dic/2026)

**Candidato, no desplegado.** Mantiene la identidad, jerarquía, navegación y diálogo
financiero aprobados. Principio: el saldo y la integridad son del motor; la
decisión sobre la aplicación de un pago real corresponde a Admin.

| Antes | Candidato |
|---|---|
| Marcar pagado obliga a pagar todos los cargos del periodo. | Desde el mismo botón, seleccionar acceso(s) y montos; abono o liquidación con saldo restante visible. |
| Ficha local desactualizada obliga a cerrar e iniciar de nuevo. | La cotización oficial identifica su periodo; se informa el cambio y se confirma el correcto. |
| Si falla una cotización, hay que cambiar fecha o reabrir. | Reconsultar la misma fecha, conservando referencia e intención de captura. |
| Una lectura general fallida impide incluso registrar una cotización verificada. | Solo la captura externa puede revalidar en su RPC al confirmar, con sesión válida y conexión. Las demás escrituras mantienen su control actual. |
| Respuesta de red ambigua. | Reintento con el mismo ID; mientras exista un resultado incierto en esa sesión, se puede recuperar la operación sin generar otra. |
| Cada ciclo de 30 s invalida todo el detalle aun conectado en tiempo real. | Lectura general conserva su frecuencia; detalle cacheado hasta 90 s si la base coincide. Realtime, actualización manual, mutaciones y fallback sin realtime conservan invalidación. |

La capacidad `modo_captura=seleccion_v1` viene de la cotización oficial; si
el Edge antiguo aún está activo, se conserva la captura completa anterior
por compatibilidad. La nueva RPC de selección (service-role únicamente) invoca
el escritor canónico existente por cada obligación elegida, en **una sola
transacción**; no crea otro libro financiero ni una ruta paralela de abono.
La evidencia y fecha efectiva siguen en `goxion_admin_pagos_externos_v1`.
Valida importe, selección, saldo esperado por cargo, periodo, cliente y
replay. La ruta anterior se conserva para soporte de clientes activos y
rollback, no aparece como un segundo formulario en Admin.

**QA ejecutada:** en el proyecto aislado, con las definiciones actuales del
motor y una transacción revertida: mensual parcial → saldo → cierre;
B2 abono de un acceso con mora real → otro acceso intacto → liquidación
múltiple; replay, clave reutilizada con otra evidencia, selección duplicada,
saldo obsoleto y permisos. Sin dinero real. Smoke de contrato visual,
recordatorios y parcial atómico pasó. Delta Edge v19 generado contra su
huella exacta. Prueba de navegador preparada para Chromium/WebKit a
320/390 px; ejecución local bloqueada por binarios de navegador ausentes,
pendiente de CI antes de promoción.

**Límites claros:** un abono mensual con mora aún requiere conciliación
porque el escritor mensual no devuelve atribución exacta de mora parcial;
no inventar ingresos. La cotización selecciona el periodo cobrable más
antiguo; selección de otro periodo y decisión explícita de aplicar o
condonar mora requieren integración posterior con el mismo motor.
Los reintentos inciertos se conservan en la sesión de Admin, no entre
cierres de sesión. No se han cambiado permisos de acceso, comprobantes en
revisión, historial, límites contables ni condiciones legales.

**Orden de evolución restante:** (1) conciliar/decidir mora con motivo
auditable desde captura, (2) selección de periodos simultáneos B2 y
aplicación de prepago/promociones al saldo, (3) revisión de suspensiones,
reactivaciones, bajas y modificaciones de servicios para reemplazar
bloqueos corregibles por decisiones guiadas, (4) diagnóstico accionable
y reducción de esperas de recordatorios/operaciones; medir en QA y
producción después de autorización. No alterar Index ni Ayuda en este bloque.

### Ronda 1 · A2/A3 (08/dic/2026) — candidato #257

Se amplía el mismo diálogo de captura, no se publica aún. A3 elige entre
periodos realmente abiertos por el motor B2, sin crear ciclos ficticios:
la cotización y el escritor comparten el periodo explícito. Se conserva la
ruta por defecto y se revalida la fecha histórica; no se acredita un periodo
cerrado, no preparado ni retrospectivo sin evidencia.

A2 registra componentes de los nuevos parciales mensuales en la misma fila:
principal restante, mora restante y mora generada. Se mantiene la tasa
existente y el tope acumulado, sin generar mora sobre mora en estos parciales.
El importe de mora realmente cobrado sale de la respuesta canónica y no de
una estimación del total. Una decisión de Admin por obligación puede subir,
reducir o condonar la mora hasta el límite comercial vigente, con motivo
obligatorio; se auditan la mora original y la elegida en la evidencia existente.
La fecha efectiva sigue determinando puntualidad y no cambia el historial.
La decisión es parte de la misma transacción de pago, no un descuento ficticio
ni un segundo ingreso. Los parciales históricos sin componentes comprobables
no se reconstruyen por inferencia. La condonación autónoma sin ingreso real
requiere un flujo de ajuste no monetario separado, no un pago de cero.

**QA aislada (ROLLBACK):** A1 regresión, A3 segundo periodo con el anterior
abierto / cierre del anterior y preservación del abono / periodo inexistente;
A2 parcial con mora → saldo separado → fecha posterior sin capitalización →
cierre; decisión de mora puntual, condonación parcial mensual y B2, ajuste
por acceso, importe fuera del tope, mora obsoleta y replay. Las definiciones
productivas necesarias para simular el motor actual se cargaron en esa misma
transacción revertida. Smoke visual, recordatorios y parcial atómico aprobado.
Delta Edge v19 validado contra huella. CI de Chromium/WebKit preparada para
los nuevos componentes (320/390 px); no promover antes de resultado.

Las migraciones 202612080002, 003 y 004 dependen de la 001 y del motor de base
f2c536c. Validar huellas y compatibilidad al integrar la rama de prepago:
no sobrescribir las modificaciones de uno u otro bloque.
