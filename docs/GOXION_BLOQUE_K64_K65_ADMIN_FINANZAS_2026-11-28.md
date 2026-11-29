# K6.4 / K6.5 · Habilitación oficial y conciliación

Este documento actualiza el estado del candidato K6.1/K6.2. Activación del motor financiero oficial autorizada para integrar el rediseño independiente de Admin. No fusionar ni reemplazar el Admin HTML histórico, Mi Espacio, calendario ni misiones por este bloque.

## Migraciones

Orden reproducible: aplicar `docs/sql/admin_finanzas_v1.sql`, `admin_estado_operativo_v1.sql`, `admin_finanzas_costos_v1.sql`, `admin_finanzas_divisas_v1.sql`, `admin_finanzas_rentabilidad_v1.sql`. Esta última sustituye la configuración antigua: los costos están exclusivamente en las tablas privadas del módulo, nunca se actualiza `servicios.costo` ni `servicios.precio`. Las proyecciones contabilizan cuentas contratadas y costos en moneda original, equivalencia mensual y tasa vigente de referencia; faltantes no se contabilizan como costo cero. El resultado por plataforma usa IDs canónicos; paquetes no asignables se muestran separados y no se atribuyen arbitrariamente. Los recibos finalizados por periodo y los registros de prueba excluidos se cuentan desde el servidor. El flujo registrado es distinto de la rentabilidad proyectada: no reconstruir egresos, moras históricas ni incobrables sin evidencia.

La configuración privada se cargó fuera del repositorio, incluyendo referencias de renovación y cotizaciones. Se corrigió únicamente el nombre de Google One en el catálogo conservando el ID y precio. No se reescribieron descripciones históricas de contratos: hacerlo puede disparar cambios de acceso por triggers. Las referencias mexicanas de mercado están separadas del costo de adquisición, con fecha y plan; no son cotizaciones automáticas. Referencias sin fuente verificable quedan sin valor.

## Edge oficial

Base verificada: `9c87dc4a40c6f3387ecc63f8953ad4fb4c67b703`, funciones v15. Se desplegó `acciones-financieras` v16 con el módulo de divisas. `admin-acciones` v16 incluye el cambio operativo auditado pero conserva la ruta histórica de edición de estado mientras siga vigente el Admin anterior. Para reproducir exclusivamente esta fuente compatible, usar `node scripts/admin-finanzas-k64-compat.mjs`; el candidato estricto se mantiene en la rama para su posible promoción coordinada. No desplegar fuentes QA que incluyan adaptaciones de autenticación o del motor.

Validación: pruebas SQL reversibles K6.1, K6.2 y K6.5 en QA; permisos de tablas y RPC no disponibles a anon/authenticated, disponibles al servidor. HTTP sin sesión devuelve 401. Informe real consultado de solo lectura. Huellas de recibos, obligaciones, contratos, estado e inventario preservadas durante el cambio. No se hicieron cobros, egresos o suspensiones ficticios en el entorno oficial.

## Pendientes y recuperación

- Datos de adquisición nuevos y parámetros de mercado se mantienen privados; el campo legado `servicios.costo` y sus consumidores no fueron alterados. Auditar sus permisos y respuestas preexistentes con el responsable de Mi Espacio antes de retirar ese campo; no guardar costos nuevos allí.
- Falta aceptación con sesión Admin personal en Safari, reconciliar desembolsos históricos reales y asignar contratos de paquete. No considerar el flujo neto de registros utilidad bancaria.
- Para recuperar Edge, redesplegar las fuentes de la base v15 y su configuración original; no borrar tablas ni movimientos históricos del módulo. El rediseño independiente no se fusiona con main. No publicar datos comerciales, expedientes o credenciales en GitHub.
