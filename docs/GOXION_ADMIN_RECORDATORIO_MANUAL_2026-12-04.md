# Admin oficial · recordatorio manual · 04/dic/2026

El panel v22 abre el recordatorio desde un documento interno. El módulo heredado buscaba el token en almacenamiento persistente mientras la sesión oficial vive en `sessionStorage`; además, el panel esperaba un botón de ese documento en vez de mostrar la preparación propia de WhatsApp. El flujo afectado es el recordatorio manual de la ficha, no los Avisos automáticos.

El dueño de recordatorios utiliza la sesión ya existente y consulta solo la prórroga y condición verificadas del cliente elegido. Conserva el texto, el estado y el cálculo de fecha única o de cargos pertinentes B2. No se modifica el saldo, no se notifica un pago en revisión y no se manda ningún mensaje desde Admin. El panel visible muestra un borrador y un enlace directo a WhatsApp; sin número registrado permite elegir contacto. Al fallar o exceder el plazo, se puede reintentar. No se cambia CSS, teléfono registrado, permisos, Edge, cron, Misiones ni Mi Espacio.

Validación reproducible: `npm run verify`; `node scripts/admin-manual-reminder-browser.mjs` con Playwright y Chromium (si se necesita, `GX_CHROMIUM_PATH`). Sesión sintética y navegación externa completamente interceptada: fecha única, B2 sin cargos futuros, ausencia de número, error y recuperación, plazo excedido y comprobante en revisión. El clic abre un destino simulado, sin enviar a WhatsApp real. Pruebas del candidato Admin: 69/69.

Reversa: revertir únicamente el commit de este ajuste, con base `c5c86a157bfae3871b05430fc476e60140c8af7e`. No restaurar todo el repo ni volver a activar el aviso de prueba de ViX (acción de datos independiente).
