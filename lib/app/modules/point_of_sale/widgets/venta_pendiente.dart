import 'package:flutter/material.dart';
import 'package:gymads/app/core/utils/plataforma_app.dart';
import 'package:gymads/app/core/utils/referencia_de_pago.dart';
import 'package:gymads/app/core/widgets/centrado_desplazable.dart';
import 'package:gymads/app/core/widgets/formulario.dart';

import '../../../data/models/sale_model.dart';

/// Mantiene a la vista los datos del cobro que se está verificando.
class VistaVentaPendiente extends StatelessWidget {
  const VistaVentaPendiente({
    super.key,
    required this.venta,
    required this.consultando,
    required this.onConsultar,
  });

  final Sale venta;
  final bool consultando;
  final VoidCallback onConsultar;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    return CentradoDesplazable(
      padding: const EdgeInsets.all(24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Venta pendiente de confirmación',
                style: tema.textTheme.headlineSmall),
            const SizedBox(height: 12),
            Text(
              '${dinero(venta.montoFinal)} · ${nombreMetodoDePago(venta.metodoPago)}',
              style: tema.textTheme.titleMedium,
            ),
            const SizedBox(height: 12),
            const Text(
                'Si la venta ya se registró, recuperarás su recibo. Si sigue pendiente, se intentará guardar con los mismos datos.'),
            const SizedBox(height: 24),
            BotonGuardar(
              texto: 'Confirmar venta pendiente',
              guardando: consultando,
              onPressed: onConsultar,
            ),
          ],
        ),
      ),
    );
  }
}
