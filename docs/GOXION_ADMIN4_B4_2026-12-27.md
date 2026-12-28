# Admin 4.0 · Integración del espejo · 27 de diciembre de 2026

Registro del candidato #280 para #276. La validación integral y la única revisión física pasan al bloque 5. Sustituye el calendario de cuatro bloques de los informes anteriores. Ayuda y producción siguen fuera del cambio.

## Lo instalado

En aceptación nsvybyvvdpdgbgtvydfb se aplicó el conjunto de cinco migraciones de los bloques 1 a 3 en una migración de aceptación. Se verificaron las relaciones de pedidos y avisos, el depósito privado y el programador. No repetir las migraciones en esta base.

- admin4-operaciones v2 y admin4-acciones v1 usan la sesión de login-admin y conservan las funciones antiguas de aceptación. admin4-notificar v2 recibe en Admin los pedidos y los mensajes de texto. Los comprobantes usan almacenamiento privado. Los adjuntos de soporte todavía requieren una alternativa y se rechazan explícitamente en aceptación.
- Se incorporaron en aceptación registro-admin y accesos-admin-beta, desde las fuentes de referencia v6 y v5, con verificación interna de sesión. Sin cambios a las funciones oficiales.
- El programador de aceptación apunta exclusivamente a admin4-operaciones. El SQL de reconstrucción está en docs/qa/admin4-b4-aceptacion.sql. El servidor genera y conserva su propio par VAPID. Las credenciales quedan en Vault. Verificación de arranque con cola vacía, HTTP 200 y un par guardado. Sin envío a dispositivos. Las funciones de claves requieren el rol del servidor.
- El destino de Admin se determina desde el HTML de esta rama. La sesión, pagos pendientes y claves de revisión se separan por entorno. En aceptación se conserva la consulta cada 30 segundos y se evita el canal en tiempo real de producción. Servir desde un origen HTTPS de pruebas separado. No se publicó el frontend. La política de conexión del HTML restringe destinos externos al proyecto de aceptación.
- La ficha presenta una acción principal, hasta dos alternativas y Todas las acciones. Al entregar o vincular se actualizan los pedidos. La búsqueda por persona admite texto y folio. Se separaron los filtros, se preserva la fila enfocada y se carga el resumen financiero al abrirlo. La campana consulta el total sin leer aunque el listado se limite a 500 avisos.
- Comprobación de sintaxis, simulación de pedido duplicado con caída de transporte y con canal de aceptación, comprobante privado simulado y comprobación de permisos de claves. No se usaron operaciones reales de clientes.

## Bloque 5 · Pendientes únicos

1. Servir el frontend de #280 por HTTPS en origen aislado y comprobar una sesión de aceptación. Confirmar el destino de red y probar los módulos heredados. Verificar que los cambios se reflejen en Inicio, ficha, Finanzas y campana.
2. Usar datos sintéticos para suspensión, prepago de N meses, cobro posterior, pedido invitado y registrado, copiar, doble toque, lectura masiva, conciliación con un archivo real de prueba y recuperación sin aviso. Revisar soporte histórico y adjuntos. Verificar rutas de pago y recordatorios.
3. Revisar 320, 390 y 430 px, textos largos, interacción durante actualización y parpadeo. Probar instalación en iPhone, permiso voluntario, resumen, apertura autenticada, recepción con pantalla bloqueada y baja de suscripción al salir. Una revisión física de Henry.
4. No fusionar directamente el HTML de aceptación. Preparar por separado destino, CSP, marca, caché y configuración de producción. Mantener Discord hasta acreditar equivalencia por categoría y obtener aprobación. No usar el SQL de aceptación en producción. No habilitar el flujo nuevo de Ayuda en esta etapa.
