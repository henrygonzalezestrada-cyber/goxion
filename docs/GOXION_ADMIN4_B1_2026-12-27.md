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

Pendientes de cierre en espejo: integración autenticada de las tres Edge con el panel, sesión en iPhone al final, selección de casos históricos a revisar y validación del motor multifecha con otros servicios simultáneos. La prueba de Discord es simulada. No se desconectó Discord. Antes de promoción revisar nuevamente las versiones, aplicar en orden SQL, Edge y panel, y actualizar el inventario con la revisión publicada. Si cambia la base, comparar antes de reemplazar. No revertir a la copia antigua de notificar-goxion ni borrar pedidos al revertir la interfaz.
