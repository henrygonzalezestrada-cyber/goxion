# Corrección visual de prórroga — Ayuda

Base de protección: `96045a5cee1079f09466235413d53ba1cc0c44f0` (previa a integración financiera). Base inmediata: `d4f51fcdb98a72d37b9b0c0c82290e139cbfb0e6`.

## Hallazgo
El controlador heredado de prórrogas insertaba su CTA al lado de Ver mi cuenta y modificaba la tarjeta por fuera del motor de estados. Su consulta podía quedar retenida por sesión. No era una modificación de la integración financiera reciente. La revisión de diferencias desde la base de protección encontró Ayuda, sus CSS y controladores visuales sin cambios antes de esta corrección; Index conserva su diseño, con cambios funcionales del motor y referencias de scripts.

## Cambio autorizado
- Prórroga disponible: estado temporal y regreso a burbuja con el motor existente; consulta mediante el diálogo original.
- Prórroga activa: conserva el estado principal y fecha acordada; detalle y pronóstico de incumplimiento consultables desde burbuja, sin párrafo independiente.
- Oculta disponibilidad cuando el pago está liquidado, en revisión, suspendido, no verificable o fuera de plazo. B2 verifica el cargo real. Invalida la lectura si cambia la sesión o el estado de cuenta; protege solicitudes abiertas frente a cambios de contexto.
- Incidencia global mantiene prioridad; cancelaciones y encuesta push conservan sus rutas. No modifica CSS, estructura HTML (solo versión de scripts), Index, Admin, Supabase, reglas financieras ni carga de comprobantes.

## Verificación acotada
Compilación de los tres scripts; casos sintéticos de disponibilidad mensual, pagado, revisión, suspensión, acuerdo activo, revisión manual, fuera de plazo, B2 correcto y discrepante, cierre de sesión, y coexistencia con incidencia/cancelación: 11 aprobados. Prueba aislada del controlador de tarjeta con DOM simulado y movimiento reducido: presentación automática, retorno a burbuja, reapertura, acción al diálogo original y limpieza tras pago: 5 aprobados. No es una prueba de render físico en iPhone ni una certificación integral de todos los escenarios en producción. No se enviaron solicitudes financieras reales.
