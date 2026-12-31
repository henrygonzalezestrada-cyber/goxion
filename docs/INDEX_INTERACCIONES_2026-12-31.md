# Index · 31 de diciembre de 2026

Alcance oficial de esta entrega en las rutas mensual y multifecha. El controlador compartido mantiene los permisos y los importes oficiales. Se añade protección al consultar una cuenta que todavía no devuelve saldo. No se modifica el motor financiero.

- Transferencia conserva los indicadores de banco y permite copiar directamente la CLABE del frente activo. Se bloquea la copia durante el desplazamiento. El importe con centavos tiene una acción independiente.
- Transferencia y Comprobante permiten gestos entre pestañas. Se conserva la imagen en memoria para el mismo pago. Se verifican cliente, periodo, importe y alcance antes de enviar. Cambiar y Quitar son acciones independientes.
- Mis pagos permite buscar entre los movimientos cargados y abrir su mes. El detalle de ajustes identifica descuentos y cargos. Se excluyen los avisos del laboratorio, el menú de secciones y el selector redundante con nombres de bancos.
- Comprobación local en Chromium móvil, datos y portapapeles simulados. En ambas rutas se eligió el segundo banco, se copiaron 18 dígitos y se recuperaron la selección y el comprobante tras alternar pestañas. Sin envíos reales. Pasaron index3-production-contract y index3-documents-contract.
- Reversión selectiva desde 71fefacd2c1d23a3c9edae453e27bc48ec8566fd de index.html, preview/integracion-b2/index.html y assets/js/index/index3-ui.js. Se conservan los archivos y las rutas de Mi Espacio oficial.
