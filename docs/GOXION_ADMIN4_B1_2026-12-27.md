# Admin 4.0 · Bloque 1 · 27 de diciembre de 2026

Estado de integración en espejo. Ningún cambio publicado. El cierre del 19 de diciembre sigue vigente. Véase [inventario histórico](GOXION_INVENTARIO_CIERRE_VIGENTE_2026-12-19.md). Los 31 candidatos archivados no son pendientes. No se descarta código por el nombre beta.

## Registro de procedencia

| Pieza | Evidencia contrastada | Decisión |
|---|---|---|
| #274 y #279 | Dos borradores abiertos que coinciden en admin.html y panel-admin/app.js | Integrados en este candidato. No fusionar por separado. Conservar como referencia hasta aprobación. |
| admin-acciones v18 y admin-operaciones v15 | Las dos fuentes de docs/backend/legal-v2-official coincidían exactamente con el despliegue | Extender solo esas rutas. |
| notificar-goxion v9 | Copia Git anterior 4258d00aa87a1752e772d5d5b6b3f429516e184f con 6293 caracteres frente a 11058 desplegados. La v9 ya incluye selección mixta de comprobantes. | Se conserva en el historial Git la copia previa. Candidato construido sobre v9 sin retroceder comprobantes. |
| Reactivación y cobros | Seis funciones previas iguales en aceptación y producción por huella del cuerpo | Migraciones con guardas para frenar si cambia la base. Revalidar al publicar. |
| B2, comunicaciones y controladores bajo panel-admin/official | Referencias activas desde el panel | Mantener. No desactivar reintentos ni borrar auxiliares históricos en este bloque. |

## Propiedad y reglas

- El pedido de carrito usa la referencia estable como clave. Pedido y aviso se crean en una transacción. La entrega externa queda después, con estado independiente. Se preservan avisos previos con referencia y la revisión histórica si hay constancia. En el corte de la auditoría 11 de 18 avisos no tenían referencia. Se conserva su UUID de aviso como clave histórica, igual que el disparador original. No se recrean eventos de recepción ni se infiere una venta. Las solicitudes de invitado son información sin verificar. No autorizan cobro, alta ni vinculación de cuenta.
- Leer no inicia una revisión. La acción Tomar pedido la inicia una vez, conserva la referencia tras eliminar el aviso y avisa solo al cliente identificado. El pedido permanece en base. La bandeja independiente y el acceso al histórico sin aviso corresponden a #277 y al bloque 3. El estado de entrega se refiere al transporte del aviso, no al servicio.
- #275 conserva el libro de prepagos y añade una fase de mensualidades. Nuevas adquisiciones con fecha definida usan el total único y después la suma normal mensual pactada en centavos. Una política explícita paquete_recurrente mantiene el comportamiento de paquete. No se recalcula el pasado ni se migra automáticamente ninguna adquisición previa. Sincronizar cambios de tarifas futuros requiere una decisión comercial. No genera cuotas de $33. El corte encontró una adquisición antigua de Prime de tres periodos con importe de $33, sin servicios activos asociados y cero periodos consumidos. Es una discrepancia histórica en revisión, no prueba de deuda. No reactivarla ni cambiar su contabilidad. Validar en el cierre de integración el renderizado de otros consumidores del contrato.
- El módulo compartido de perfiles de #279 se conserva sin conectar Ayuda. El PIN no se transmite como texto del pedido. Los datos privados y el catálogo de permisos del flujo completo deberán validarse al conectar #277 y #278.
- Reutilizar referencia, estado, cliente verificado y fecha en todos los puntos de entrada. Priorizar bloqueos de cobro y entrega, después solicitudes que requieren acción y finalmente actividad informativa. Determinar prioridad en un solo sitio al integrar la bandeja, sin aplicar acciones automáticamente.

## Verificación y transición

Prueba de Node 24 en scripts/admin4-pedido-offline.mjs con transporte simulado. En aceptación aislada, ejecutar las migraciones por orden dentro de una transacción reversible y usar los cuerpos de prueba de docs/qa/admin4-b1-aislado.sql. La bandera de prepagos en QA se iguala solo dentro de la transacción y se revierte. No ejecutar esa prueba en producción. Se verificaron por separado reactivación, lectura, toma, reintento, meses 2 a 12, fin de mes, cancelación, compatibilidad histórica y dos acreditaciones con importes de 9900 y 4500 centavos. Comprobación posterior sin tabla de prueba persistente y con la bandera original.

## Cierre técnico del bloque 1 · candidato #280

Las versiones del panel y de ambas funciones de Admin coinciden con la rama probada. El código se conserva en borrador hasta la aceptación conjunta. No equivale a un despliegue.

| Prueba | Resultado |
|---|---|
| Calendario simultáneo | En aceptación aislada, paquete inicial $99 y primer cargo normal $45 el 27. Otros dos servicios vencen el 28 y el 29 por $60 cada uno. Saldo antes $165 y después $120. Ambos cargos siguieron pendientes y la siguiente mensualidad de $45 quedó el 27 de enero. |
| Sesión local | Cliente de red del panel, fuente de login-admin de QA y controladores de admin-acciones y admin-operaciones. Sesión emitida y verificada con datos efímeros, lectura, toma, repetición, reactivación y salida. Solo la persistencia se simuló en esta prueba. |
| Aislamiento | SQL con datos ficticios y reversión. Se confirmó que no quedó tabla de pedidos y la bandera de QA volvió a su valor anterior. |

Para reproducir la prueba local con Node 24, usar `node scripts/admin4-sesion-local.mjs /ruta/a/login-admin.ts` con la fuente de QA sin secretos. No usa un token real. Las migraciones se prueban en transacción aislada con los casos de docs/qa/admin4-b1-aislado.sql.

### Contrato para los siguientes bloques

- Caso identificado por referencia estable, con UUID del aviso como respaldo solo en el histórico sin referencia. Invitado sin identidad confirmada no se vincula por coincidencia de nombre. La fecha de lectura no acredita atención. La revisión depende de una acción explícita y la entrega del aviso externo no acredita entrega de servicio.
- Ante una incidencia que bloquea cobro o entrega, mostrar primero el bloqueo y su resolución. Ante solicitud sin revisar, ofrecer tomarla. Después, verificar identidad y cupo, preparar y confirmar entrega. El pago sigue su propio estado. Dentro de cada prioridad prevalece el caso más antiguo. Las acciones de pedido son de Admin autenticado, con el beneficiario identificado como único destinatario del aviso de revisión. El invitado requiere contacto verificado por separado.
- El módulo de perfiles valida por línea y unidad, sin copiar el PIN al objeto de errores. El nuevo flujo privado de #278 debe enviar esos campos por separado del mensaje público del carrito. No hay captura nueva habilitada en Ayuda.
- En el bloque 2 se conecta la operación completa de pedidos. En el 3 se implementan prioridad visual y estado por destinatario. En el 4 se valida el recorrido navegador → Edge → base del espejo, incluidos permisos, reintento y compatibilidad móvil. Si falla esa integración, corregir antes de entregar la única revisión física a Henry. No publicar ni desconectar Discord durante esta etapa.
