# Reversión de altas independientes

El candidato parte de `b54fe5c`. La fuente exacta de Edge administradora v17 se conserva como `admin-acciones-v17.ts` (leída de producción antes de editar; incluye el control de estado operativo, más reciente que la copia del repositorio).

Orden de promoción (sólo tras QA integral y autorización): migración SQL protegida → Edge autenticada `admin-acciones` (mantener verify_jwt=false y HMAC existente) → Pages, verificar que las tres superficies cargan versiones exactas. La nueva UI no debe ejecutarse contra la Edge anterior: ésta no reconoce la clave de intención.

Reversión sin pérdida: retirar primero la UI de altas explícitas, volver a desplegar v17 y dejar el índice parcial y la columna de compatibilidad instalados. No eliminar contratos, calendarios, cargos o pagos nuevos para restablecer la unicidad. Sólo si **no existe ninguna alta independiente** y no hay consumidores, evaluar reversión de esquema en una transacción verificada. Conservar la migración instalada es seguro para la ruta histórica. No aplicar DROP TABLE ni borrar datos para revertir.

Ninguna modificación de producción se ejecutó durante el desarrollo de este candidato.

**Segunda iteración B2:** aplicar primero `202612060001` y luego `202612060002` antes de desplegar Edge. Conservar la segunda migración si ya hay altas: los cargos, los calendarios y las atribuciones añadidas son registros reales; no revertirlos borrándolos. Si se requiere suspender nuevas altas basta retirar UI/Edge candidata (no dejar versiones mezcladas); la corrección de la referencia a la tabla de aplicaciones en la RPC de aprobación debe permanecer para permitir liquidar beneficios.
