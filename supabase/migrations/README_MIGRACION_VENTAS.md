# Registro y recuperación de cobros de caja

Probar `20261110020000_registrar_venta_atomica.sql` y `20261110030000_recuperar_cobro_visita.sql` en una base de prueba con el esquema del gimnasio. Coordinar la aplicación de ambas con la actualización de los equipos de caja. Las versiones anteriores ya no podrán registrar ventas de productos ni cobrar visitas tras el cambio. Se conservan los movimientos históricos.

La app guarda el intento de cobro por gimnasio, sucursal y usuario en el equipo antes de enviarlo. Si se pierde la respuesta, volver a **Vender** o **Cobrar visita** con la misma cuenta y equipo y confirmar el cobro pendiente. Si ya se registró, la operación devuelve el recibo original. Si sigue pendiente, vuelve a intentar el mismo registro. Cambiar de equipo no traslada el intento.

Verificar en pruebas el reintento tras un corte de red, dos cajas vendiendo el mismo producto, un cambio de precio mientras el carrito está abierto, un faltante de stock y que el reintento de una visita deje una sola entrada. La prueba SQL usa una base aislada: `psql -f test/venta_atomica_test.sql`.
