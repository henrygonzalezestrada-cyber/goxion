# Admin 4.0 · Operación inteligente · Bloque 2

Candidato único #280, continuación de #276 y #277. Sin publicación, sin cambios en Ayuda y sin apagar Discord.

## Flujo

Desde Inicio, Clientes, Operaciones o una ficha, abrir Pedidos y acciones. Desde un aviso se consulta la misma solicitud. Se muestran los 100 registros más recientes del filtro de pendientes o historial. Buscar clientes, folios, productos o acciones. Seleccionar el cliente antes de ejecutar una acción. La base conserva los pedidos aunque se borre el aviso.

Tomar la solicitud inicia revisión. Para invitados, el operador confirma fuera del panel que verificó el contacto antes de vincular una ficha. Crear cliente usa el alta habitual y requiere volver al pedido para asociarlo. No se asigna identidad automáticamente. Para suspendidos se ofrece revisar la reactivación.

El texto del carrito solo propone líneas. Admin confirma selección y cantidad. El servidor consulta catálogo, cupo, contratos existentes y precio. Precio fijo y combo de duración definida se preparan por versión. Otras modalidades requieren su herramienta especializada. Guardar preparación no reserva cupo, no confirma pago y no da acceso. El alta real conserva sus controles de disponibilidad y elegibilidad. Si cambia la oferta se debe volver a cotizar. Para varias unidades, realizar cada alta necesaria y seleccionar los contratos activos antes de confirmar la entrega. Un segundo intento no vuelve a entregar. El botón de pago abre el flujo vigente de comprobantes o adelantos. Las plantillas son editables y WhatsApp requiere envío manual.

## Comprobantes

B2 conserva su almacenamiento. La migración añade un contenedor privado mensual sin acceso directo de clientes. El modo GOXION_COMPROBANTE_PRIVADO=1 en notificar-goxion habilita la nueva recepción mensual y mixta, sin webhook. Se admiten JPEG, PNG, WebP y PDF de hasta 10 MB. Admin valida sesión y pertenencia antes de generar un enlace de 90 segundos. La recepción privada confirma existencia del objeto ligado al reporte y su hash, no el depósito. Se conserva el flujo histórico para archivos que solo existan en Discord. Si una entrega queda incierta, se requiere localizar el archivo privado antes de confirmar la recepción. No reenvíes un comprobante sin revisar su estado.

## Validación y límites

En aceptación aislada con reversión se comprobó la preparación y entrega de una promoción, el alta de un invitado vinculado, el rechazo de entrega repetida, el rechazo de evidencia ausente y la conciliación a saldo cero de $45. Para este último caso se simuló el registro del objeto de almacenamiento. La prueba local scripts/admin4-b2-comprobante.mjs simula carga sin webhook. No prueba la infraestructura de archivos real. Pruebas anteriores de sesión local y pedidos con transporte caído conservadas.

En el espejo integrado, aplicar B1 y B2, conectar admin-operaciones y notificar-goxion del candidato, configurar el modo privado solo en el ambiente de prueba y comprobar una carga, apertura y conciliación antes del corte. Revisar políticas de almacenamiento, permisos, límites de archivos, contraste y navegación en Safari. El bloque 3 reutiliza esta bandeja y agrega la notificación directa. Consolidar la revisión física al término del bloque 4. No migrar datos reales ni desactivar Discord en esta fase.
