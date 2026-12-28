# GOXION Admin 4.0 · Bloque 3 · 27 de diciembre de 2026

Candidato del espejo en [#280](https://github.com/henrygonzalezestrada-cyber/goxion/pull/280). Seguimiento en [#276](https://github.com/henrygonzalezestrada-cyber/goxion/issues/276). Pendiente de integración. Se conserva Discord hasta verificar entrega y recuperación.

## Alcance

- Inicio prioriza la búsqueda y los asuntos. Muestra cinco casos, grupos de pagos, pedidos y reportes, renovaciones y acceso a Finanzas. El resumen se despliega bajo demanda.
- La campana cuenta avisos sin leer de Entrada. La consulta devuelve los últimos 500 avisos y hasta 500 pedidos abiertos. La selección masiva opera sobre esos resultados filtrados. Los conteos no cubren un histórico mayor. Los avisos con la misma referencia, tipo y cliente comparten grupo. Los pedidos se conservan aunque falte el aviso.
- Papelera recuperable, archivo, posposición de una hora, prioridad, lectura y selección. El filtro de resolución solo refleja las fuentes con estado verificable de la vista SQL. Revisar en particular soporte histórico, cuyo flujo anterior dependía de lectura.
- Preferencias por dispositivo, vigencia de 30 días con renovación manual, silencio en horario de Ciudad de México y resumen horario. El registro de Admin usa un ámbito separado. Se conserva el icono corporativo. No se guardan respuestas privadas en caché. La notificación abre el asunto tras consultar la sesión y la bandeja, o abre la bandeja si no hay un caso vigente accesible.

## Integración del bloque 4

1. En aceptación, aplicar las migraciones de los bloques anteriores en orden, incluidas pedidos_admin y admin4_operacion antes de admin4_bandeja. Verificar cron, Vault y pg_net. No instalar en producción.
2. Publicar admin-operaciones del candidato en el entorno aislado. Configurar GX_ADMIN_VAPID_PUBLIC, GX_ADMIN_VAPID_PRIVATE y GX_ADMIN_DISPATCH_TOKEN independiente de 32 caracteres o más. En Vault, gx_admin_dispatch_url apunta al endpoint de esa función del espejo y gx_admin_dispatch_token coincide con el secreto de despacho. Verificar que el gateway permite llegar al manejador autenticado. El programador queda inactivo sin configuración.
3. Servir el candidato por HTTPS con la configuración de aceptación y confirmar su destino antes de iniciar sesión. Validar en conjunto a 320, 390 y 430 px, con textos largos, foco, refresco, márgenes, lectura, deshacer, pedido sin aviso y comprobante. Confirmar que un cambio de estado durante la lectura no interrumpe el trabajo.
4. Una revisión física en Safari instalado. Comprobar permiso, prueba, recepción con sesión y sin ella, silencio, resumen, recuperación tras fallo de red, salida de sesión y aislamiento de Mi Espacio. Confirmar el comportamiento del texto que parpadeaba.

## Comprobaciones realizadas

- Sintaxis del módulo, worker y análisis de TypeScript. Prueba local de funciones de Inicio con datos simulados para deduplicar un pago, conservar dos pedidos de la misma persona, mostrar el pedido sin aviso y escapar texto. Estructura de cinco filtros y clasificación de papelera y posposición.
- En aceptación aislada, transacción revertida con migraciones de pedidos, operación y bandeja, dispositivo ficticio y aviso de soporte. Se comprobó prioridad automática 2, marca de papelera y toma de un trabajo de cola. El descarte del aviso eliminado corresponde al despachador y queda por validar en ejecución.
- Sin navegador funcional en este entorno. Sin envío real, despliegue de Edge ni migración persistente. Queda abierta la validación conjunta.
