# K5 · Preparación de campaña global de avisos (28/nov/2026)

Henry autorizó avanzar con los puntos de lanzamiento en una sola intervención y cerrar todas las rondas previas antes de la nueva campaña.

## Hechos comprobados en producción (28/nov)
- 21 cuentas: 15 pagadas, 3 pendientes, 3 suspendidas. Todos los perfiles disponen de configuración de gamificación.
- Sólo Casone tenía ronda activa (v10, ciclo 5, ciclo reclamado 4). Se cerró mediante UPDATE condicionado al estado exacto y a que fuera la única ronda activa; v11, ciclo 5, ciclo reclamado 4. No se tocaron las demás cuentas.
- Verificación posterior: 0 rondas activas, 7 registros de progreso históricos de Casone, 2 beneficios de misiones de Casone y 5 beneficios de misiones globales, intactos. No se eliminaron filas.
- Antes de la publicación: gate de notificaciones vigente únicamente en Casone, 2 dispositivos registrados vigentes. Sin ampliar el gate, no se enviaron avisos.
- Main de partida: 9c87dc4a40c6f3387ecc63f8953ad4fb4c67b703. La interfaz aprobada K3d/K4b sigue en el espejo.

## Requisitos que no deben omitirse para activar
- «Conéctate a GOXION»: exactamente dos tareas verificadas, «Activa tus avisos» (registro vigente) y «Comparte tu experiencia» (sí/no tras prueba aceptada por proveedor), nueva versión y ciclo por cuenta no suspendida; sin importar progreso anterior, sin suprimir beneficios reservados.
- El 20% se contempló y se propuso un máximo de $35 MXN, pero no se confirmó el tope. El canje todavía está bloqueado en mi-espacio y mi-espacio-beta. El límite no existe en la tabla de beneficios programados ni en el cálculo porcentual del motor. No autorizar un descuento ilimitado o prometer el tope sin integración y QA.
- Vigencia de campaña 30 días desde el despliegue oficial, independiente de la vigencia del transporte de avisos. No arrancar el reloj antes de publicar un flujo completo y canje válido.
- Novedades debe persistirse por cuenta y versión (no por sesión/dispositivo); se registra sólo tras finalizar, nunca por cerrar sesión. El consentimiento legal sigue su flujo independiente.
- Mantener opt-in voluntario y gate legal, privacidad, entrega de eventos existentes, sin forzar avisos ni crear escritores financieros paralelos.

## Preparación y pruebas
- Se creó una capa de persistencia de Novedades por cuenta/edición, con nuevo contrato firmado en `mi-espacio` y lectura/registro al finalizar en el controlador candidato. Lectura fallida no fuerza reaparición ni bloquea el flujo legal; un acuse pendiente se reintenta al volver a consultar.
- Migración `goxion_push_k5_release_state` **sólo en QA aislado**: las tres tablas tienen RLS y no conceden lectura/alta a anon/authenticated; service_role puede insertar. Cero campañas y rondas persistidas.
- Simulación de asignación transaccional: 16 cuentas QA elegibles, fecha inicial y final separadas por 30 días, rollback comprobado (2 configuraciones y 2 rondas QA originales, 0 nuevas campañas/adscripciones). La consulta rechaza cohortes incompletas y campañas duplicadas. No aplicar en producción hasta certificar los requisitos de arriba.
- Pruebas locales: 20 regresiones existentes PASS; prueba adicional de novedades firma/cuenta/versión/idempotencia PASS. Falta prueba navegador Safari/Chromium de K5, promoción al PWA oficial, activación de gate general, gestión de vencimiento y canje con descuento/cap del motor, y seguimiento Admin. No anunciar despliegue.
