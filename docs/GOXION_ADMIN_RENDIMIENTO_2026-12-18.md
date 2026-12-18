# Admin · rendimiento y estabilidad de carga

18 de diciembre de 2026 · PR #258 · Base `7d8c4d1d7b75c4e17d0cd8cd6fb5f5c0b4cf03f2` · Versión del panel `20261217-rendimiento-estabilidad`.

## Cambios de Admin

El panel agrupa repintados en un mismo cuadro y evita encadenar consultas periódicas mientras hay otra sincronización en curso. Una solicitud explícita durante la consulta conserva una actualización pendiente. Al editar, el panel pausa las precargas que no necesita la vista. Prórrogas B2 vuelve a consultar las fechas del cliente abierto cuando se invalida la lectura anterior.

En los editores internos, la primera apertura aprovecha la carga inicial correcta si tiene menos de diez segundos. El puente detecta solicitudes de escritura idénticas en curso para las acciones que gestiona. El panel permite reintentar la apertura si la herramienta tarda en responder.

Se conservan los estilos, el motor financiero, las reglas de mora, las promociones, los calendarios y las páginas de clientes. Esta entrega no requiere migraciones ni cambios en los servicios.

## Validación

- `node scripts/admin-promos-cobros-browser.mjs` usa respuestas simuladas. Comprueba adeudos por periodo, ofertas vigentes, conciliación de complementos mensuales en B2 y fecha de activación del paquete en las dos modalidades de cobro. Un reintento conserva la operación. Una respuesta por un importe inferior al precio del paquete no confirma la contratación. La prueba también comprueba que una prórroga nueva aparece con la ficha abierta tras una actualización.
- `node scripts/admin-pago-fecha-browser.mjs` cubre la fecha real de pago y la cotización. Ambos recorridos se ejecutan en Chromium y con `INDEX3_BROWSER=webkit` en WebKit. Los resultados de la versión final quedan en los controles del PR.
- En una prueba local de recarga se reprodujo la espera en «Consultando fechas» del candidato inicial. La corrección recuperó la fecha pactada después de invalidar la lectura, incluida una respuesta tardía, sin consultar otros clientes. Se verificaron además la pestaña oculta, el cierre de sesión y la cola de actualizaciones.
- La consulta de solo lectura al calendario oficial con parámetros ficticios confirmó el ejemplo de $99 por tres meses. Si el paquete del 15 de diciembre de 2026 está liquidado, el importe exigible es $0 hasta el 14 de marzo de 2027 inclusive. El 15 de marzo se exigen $99 con renovación activa o $0 con la renovación desactivada. Al liquidar el segundo paquete, la fecha siguiente es el 15 de junio. No se registraron contrataciones ni pagos.

## Comprobación tras la publicación

Revisar la versión de los archivos en la página oficial. En Safari de iPhone, abrir una ficha, volver a la lista y consultar Prórrogas después de regresar a la pestaña. La prueba automatizada con WebKit no mide la fluidez en el dispositivo físico. Para revertir este cambio de interfaz basta revertir la integración de #258 sin tocar movimientos financieros.
