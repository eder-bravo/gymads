# Registro atómico de abonos

Coordinar la aplicación de `20261110010000_registrar_abono_atomico.sql` con la distribución de la app actualizada. Desde ese momento, Abonar requiere la nueva versión de la app. Las escrituras separadas de las versiones anteriores quedan bloqueadas.

La función confirma en una sola transacción la vigencia, el ingreso y el recibo del intento. Si se pierde la respuesta, volver al cobro del mismo cliente con la misma cuenta en el dispositivo y elegir **Confirmar abono**. Si el cobro ya se registró, se recupera su recibo. Si sigue pendiente y requiere código, la app vuelve a pedirlo.

La migración protege los abonos nuevos. Los casos anteriores en los que se actualizó la membresía sin registrar el ingreso requieren conciliación por separado.

Para comprobar los permisos y la reversión ante fallos en un PostgreSQL aislado, ejecutar `psql -f test/abono_atomico_test.sql`.
