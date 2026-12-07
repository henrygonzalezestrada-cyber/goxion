# Admin · promociones vigentes y cobros de periodos simultáneos
**OFICIAL PUBLICADO — 7/dic/2026, autorización expresa de Henry.**

> La distribución del precio por mes registrada en este lanzamiento es el comportamiento histórico, no la regla comercial correcta. Henry precisó después que los paquetes son prepagados y recurrentes. La nueva integración queda regida por [contrato de prepago](GOXION_PROMOCIONES_PREPAGO_2026-12-07.md), todavía no publicado.

## Diagnóstico
Una cuenta B2 con dos accesos activos puede tener tres obligaciones pendientes (un acceso con dos ciclos). El contrato financiero entrega por separado `total_pendiente_centavos` y `total_exigible_centavos`; el Admin usaba el primero como único importe y rotulaba el subtotal de todos los cargos como servicios. No existe un tercer contrato ni debe eliminarse un cargo legítimo.

El selector de altas sólo consumía `catalogo`; admin-datos v14 ya devuelve `promociones_activas` (publicadas, contratable, vigentes), faltaba conservar esa colección y su revisión. El nuevo selector muestra campañas en un optgroup y distingue precio por paquete y precio por periodo.

## Alcance
- Sólo Admin, sin CSS nuevo ni cambios en Index/Mi Espacio, ni escritura de saldos o accesos para resolver la presentación. En periodos abiertos simultáneos muestra exigible hoy, próximos vencimientos separados y saldo global como dato secundario. Las filas usan identidad de acceso y fecha, no cantidades de contratos multiplicadas.
- No se cambia `e.amount` ni los totales contables ni el contrato de recepción de pagos. Si las filas no concilian con el total oficial, se bloquea el desglose.
- Al seleccionar oferta se utiliza su ID y revisión, no un precio local ni el alta de un servicio normal. La adquisición continúa en `acciones-financieras/promocion_adquirir` y `goxion_adquirir_promocion`. La envoltura específica de Admin valida bajo lock cliente, periodo, cambios de campaña, idempotencia; los consumidores anteriores conservan su ruta original.
- La campaña Prime de $99 durante 3 periodos distribuye $33 por periodo mediante el motor existente. No es $99 mensuales ni una acreditación de $99.
- Una cuenta con ciclo anterior sin conciliar o calendario B2 requiere conciliación específica antes de adquirir por este selector: el motor de promociones existente no confirma automáticamente el calendario de un nuevo acceso ni reescribe cargos congelados. Se muestran las ofertas, pero no se permite una adquisición que pueda perder deuda o dejar un acceso sin cargo. No aplicar una promo sobre varios accesos repetidos sin que el dueño comercial determine el destino.
- Edge: `scripts/prepare-admin-promo-edge.mjs` delta exacto de acciones-financieras v18; `scripts/prepare-admin-promos-catalog-edge.mjs` delta exacto de admin-datos v14 (añade revisión). No se incluye la fuente privada del motor.

## Validación
QA reversible con rol service_role: precio total 99/3, cotización canon 3300, nuevo contrato único, precio base 45 intacto, replay idempotente, revisión inválida, llave reutilizada para otro cliente, periodo anterior, cliente suspendido y B2 bloqueado; sin pagos ni adquisiciones persistentes. QA mantiene 20 clientes, 14 pagos, 1 campaña y no tiene nueva RPC tras rollback.
Node: caso de dos perfiles, tres cargos, exigible $117.60 y futuro $49; paridad del saldo global $166.60; guardas de altas independientes PASS. Smoke Chromium/WebKit 320/390 PASS (47770371974); regresión de fecha real de pago Chromium/WebKit PASS (47770371986).

## Publicación y reversión
PR #255 fusionado como `caff598ac449ce8d4d8359835a779f9fbf475888`; respaldo `backup/pre-admin-promos-20261207`. Aplicada migración `admin_promocion_catalogo_20261207` en producción con ejecución exclusiva de service_role (anon/authenticated revocados). Edge `acciones-financieras` v19 y `admin-datos` v15 con fuentes verificadas exactamente, configuración y dependencias preservadas; ambas rutas sin sesión devuelven HTTP 401. Pages 47771047472 PASS, archivos Admin por HTTPS 200 byte a byte exactos. Antes y después: 21 clientes, 57 pagos, 40 contratos activos, 0 adquisiciones; Nayeli 2 accesos, exigible 11760, total pendiente 16660 y 3 obligaciones intactas; Prime 99/3 vigente. No se registró una contratación real de prueba. La validación física autenticada corresponde al operador. Respaldo privado de ambos Edge conservado en el espacio de trabajo, sin exponer fuentes privadas. En reversión volver al frontend y Edge previos, revocar nueva RPC; nunca eliminar adquisiciones o pagos válidos creados por el operador durante la publicación.
