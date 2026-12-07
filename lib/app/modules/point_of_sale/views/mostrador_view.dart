import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:gymads/app/core/utils/plataforma_app.dart';
import 'package:gymads/app/core/widgets/centrado_desplazable.dart';
import 'package:gymads/app/core/widgets/formulario.dart';
import 'package:gymads/app/core/widgets/metodo_de_pago.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../core/widgets/cabecera_con_lista.dart';
import '../../../core/widgets/escaner_automatico.dart';
import '../../../core/widgets/refrescable.dart';
import '../../../core/widgets/tour_step.dart';
import '../../../data/models/product_model.dart';
import '../../../global_widgets/app_header.dart';
import '../controllers/point_of_sale_controller.dart';
import '../widgets/cobro.dart';
import '../widgets/ficha_producto.dart';
import '../widgets/lista_carrito.dart';
import '../widgets/resumen_totales.dart';

/// El mostrador conserva a la vista la venta mientras se eligen los
/// productos y se cobra. En escritorio, el catálogo se lee primero.
class MostradorView extends GetView<PointOfSaleController> {
  const MostradorView({super.key});

  @override
  Widget build(BuildContext context) {
    final c = context.colores;
    final escritorio = PlataformaApp.escritorio;
    return LayoutBuilder(builder: (context, limites) {
      final anchoVenta = escritorio
          ? (limites.maxWidth * 0.30).clamp(276.0, 360.0)
          : (limites.maxWidth * 0.36).clamp(300.0, 420.0);
      return Obx(() {
        final etapa = controller.etapa;
        final panelVenta = [
          SizedBox(
            key: const ValueKey('venta'),
            width: anchoVenta,
            child: TourStep(
              tourKey: controller.keyCarrito,
              title: 'Tu venta',
              description:
                  'Revisa las cantidades y el total. Abajo puedes ir a cobrar.',
              isLastStep: true,
              child: const _PanelVenta(),
            ),
          ),
          VerticalDivider(width: 1, thickness: 1, color: c.divisor),
        ];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (!escritorio && etapa != EtapaVenta.listo) ...panelVenta,
                  // Al volver el ticket, el buscador conserva lo escrito.
                  const Expanded(
                    key: ValueKey('escenario'),
                    child: _Escenario(),
                  ),
                  if (escritorio && etapa != EtapaVenta.listo)
                    ...panelVenta.reversed,
                ],
              ),
            ),
            if (!escritorio || etapa != EtapaVenta.productos)
              const _BarraDeAcciones(),
          ],
        );
      });
    });
  }
}

/// El ticket: los productos de la venta y, al pie, las cuentas.
class _PanelVenta extends GetView<PointOfSaleController> {
  const _PanelVenta();

  @override
  Widget build(BuildContext context) {
    final c = context.colores;
    return ColoredBox(
      color: c.cardBackground,
      child: Obx(() {
        final etapa = controller.etapa;
        final items = controller.cartItems.toList();
        final cobrando = etapa == EtapaVenta.cobro;
        final escritorio = PlataformaApp.escritorio;
        final efectivo = controller.selectedPaymentMethod == 'efectivo';
        final recibido = controller.receivedAmount;
        final encabezado = [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 10),
            child: Semantics(
              header: true,
              child: Text(
                'Venta actual',
                style: TextStyle(
                  color: c.textPrimary,
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ),
          Divider(height: 1, color: c.divisor),
        ];
        final vacia = escritorio
            ? Padding(
                padding: const EdgeInsets.all(20),
                child: Row(
                  children: [
                    Icon(Icons.shopping_basket_outlined,
                        size: 22, color: c.textSecondary),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text('Aún no hay productos',
                          style:
                              TextStyle(color: c.textSecondary, fontSize: 16)),
                    ),
                  ],
                ),
              )
            : Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.shopping_basket_outlined,
                        size: 48, color: c.textHint),
                    const SizedBox(height: 12),
                    Text(
                      'Escanea o elige productos para comenzar',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: c.textSecondary, fontSize: 15),
                    ),
                  ],
                ),
              );
        final lista = Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: ListaCarrito(
            items: items,
            conUnoMas: false,
            // Mientras se cobra no se cambia: se regresa a la venta para
            // corregirla.
            onCambiarCantidad: cobrando
                ? null
                : (item, cantidad) =>
                    controller.updateCartItemQuantity(item.productId, cantidad),
          ),
        );
        final cuentas = items.isEmpty
            ? null
            : Container(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 16),
                decoration: BoxDecoration(
                  color: c.containerBackground,
                  border: Border(top: BorderSide(color: c.divisor)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ResumenTotales(
                      unidades: controller.totalUnidades,
                      subtotal: controller.totalAmount,
                      descuento: controller.discountAmount,
                      total: controller.finalAmount,
                      recibido: cobrando && efectivo && recibido > 0
                          ? recibido
                          : null,
                      cambio:
                          cobrando && efectivo && controller.changeAmount >= 0
                              ? controller.changeAmount
                              : null,
                    ),
                    if (escritorio && !cobrando) ...[
                      const SizedBox(height: 16),
                      FilledButton.icon(
                        onPressed: controller.bloqueaEdicion
                            ? null
                            : controller.irACobrar,
                        icon: const Icon(Icons.arrow_forward),
                        label: const Text('Ir a cobrar'),
                        style: FilledButton.styleFrom(
                          minimumSize: const Size.fromHeight(52),
                          visualDensity: VisualDensity.standard,
                          textStyle:
                              Theme.of(context).textTheme.labelLarge?.copyWith(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w700,
                                  ),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 16, vertical: 12),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12)),
                        ),
                      ),
                      const SizedBox(height: 4),
                      TextButton(
                        onPressed: () => _vaciarVenta(controller),
                        style: TextButton.styleFrom(
                          foregroundColor: c.textSecondary,
                          minimumSize: const Size(0, 48),
                        ),
                        child: const Text('Vaciar venta'),
                      ),
                    ],
                  ],
                ),
              );
        return LayoutBuilder(builder: (context, limites) {
          final escala = MediaQuery.textScalerOf(context).scale(14) / 14;
          if (limites.maxHeight < 400 * escala) {
            final cuentasFijas = escritorio && !cobrando && cuentas != null;
            final contenido = SingleChildScrollView(
              primary: false,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ...encabezado,
                  if (items.isEmpty) vacia else lista,
                  if (cuentas != null && !cuentasFijas) cuentas,
                ],
              ),
            );
            if (!cuentasFijas) return contenido;
            // En una ventana baja, deja espacio para desplazar los productos
            // y conserva el total junto al botón para ir a cobrar.
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: contenido),
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: math.max(0, limites.maxHeight - 72),
                  ),
                  child: SingleChildScrollView(primary: false, child: cuentas),
                ),
              ],
            );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ...encabezado,
              Expanded(
                child: items.isEmpty && !escritorio
                    ? CentradoDesplazable(child: vacia)
                    : SingleChildScrollView(
                        child: items.isEmpty ? vacia : lista),
              ),
              if (cuentas != null) cuentas,
            ],
          );
        });
      }),
    );
  }
}

/// El área principal cambia según el momento de la venta. Los productos
/// solo se esconden al cobrar (no se desmontan): el buscador conserva lo
/// escrito al regresar.
class _Escenario extends GetView<PointOfSaleController> {
  const _Escenario();

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final etapa = controller.etapa;
      return Stack(
        fit: StackFit.expand,
        children: [
          Offstage(
            offstage: etapa != EtapaVenta.productos,
            child: TickerMode(
              enabled: etapa == EtapaVenta.productos,
              child: ExcludeFocus(
                excluding: etapa != EtapaVenta.productos,
                child: const _Productos(),
              ),
            ),
          ),
          if (etapa == EtapaVenta.cobro) const _Cobro(),
          if (etapa == EtapaVenta.listo) const _Listo(),
        ],
      );
    });
  }
}

/// El título grande de cada momento, como "Favor de escanear artículo".
class _Titulo extends StatelessWidget {
  const _Titulo(this.texto);

  final String texto;

  @override
  Widget build(BuildContext context) {
    final c = context.colores;
    // Ancho completo: la cabecera de los productos centra lo que no lo es.
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 6),
      child: Text(
        texto,
        style: TextStyle(
          color: c.titleColor,
          fontSize: 24,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }
}

class _Productos extends GetView<PointOfSaleController> {
  const _Productos();

  @override
  Widget build(BuildContext context) {
    final c = context.colores;
    final escritorio = PlataformaApp.escritorio;
    return CabeceraConLista(
      cabecera: [
        if (!escritorio) ...[
          const _Titulo('Escanea o elige un producto'),
          // En la tableta el paso del recorrido es el de la cámara.
          if (PlataformaApp.lectorDeTeclado)
            const AvisoEscanerAutomatico(soloTrasLeer: true),
        ],
        Padding(
          padding: escritorio
              ? const EdgeInsets.fromLTRB(20, 12, 20, 0)
              : const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: TourStep(
            tourKey: controller.keyBuscar,
            isFirstStep: escritorio,
            title: 'Buscador',
            description: 'Busca por nombre o código.',
            child: BusquedaConEscaner(
              child: AppSearchField(
                  hintText: escritorio ? null : 'Buscar productos...',
                  labelText: escritorio ? 'Buscar por nombre o código' : null,
                  onChanged: controller.searchProducts),
            ),
          ),
        ),
        if (escritorio)
          TourStep(
            tourKey: controller.keyEscanear,
            title: 'Escanear productos',
            description:
                'Usa tu lector: cada lectura agrega una unidad a la venta.',
            child: const AvisoEscanerAutomatico(),
          ),
      ],
      lista: TourStep(
        tourKey: controller.keyProductos,
        title: 'Tus productos',
        description: PlataformaApp.escritorio
            ? 'Haz clic en un producto para agregarlo. Con clic derecho lo '
                'fijas arriba.'
            : 'Toca un producto para agregarlo. Déjalo presionado para '
                'fijarlo arriba.',
        child: Obx(() {
          if (controller.isLoading) {
            return const Center(
              child: CircularProgressIndicator(color: AppColors.accent),
            );
          }
          final productos = controller.filteredProducts;
          if (productos.isEmpty) {
            return Refrescable.centrado(
              onRefresh: controller.refrescar,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (!escritorio) ...[
                    Icon(Icons.inventory_2_outlined,
                        size: 64, color: c.textSecondary),
                    const SizedBox(height: 16),
                  ],
                  Text(
                    escritorio && controller.availableProducts.isNotEmpty
                        ? 'No encontramos productos con esa búsqueda'
                        : 'No hay productos disponibles',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: c.textSecondary),
                  ),
                ],
              ),
            );
          }
          final escala = (MediaQuery.textScalerOf(context).scale(16) / 16)
              .clamp(1.0, double.infinity);
          return Refrescable(
            onRefresh: controller.refrescar,
            child: LayoutBuilder(builder: (context, limites) {
              const espacio = 12.0;
              final anchoFicha = 176 + 64 * (escala - 1);
              final columnas = math.max(
                  1,
                  ((limites.maxWidth - 40 + espacio) / (anchoFicha + espacio))
                      .floor());
              return GridView.builder(
                padding: EdgeInsets.fromLTRB(
                    escritorio ? 20 : 16, 0, escritorio ? 20 : 16, 16),
                gridDelegate: escritorio
                    ? SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: columnas,
                        crossAxisSpacing: espacio,
                        mainAxisSpacing: espacio,
                        mainAxisExtent: 196 * escala,
                      )
                    : SliverGridDelegateWithMaxCrossAxisExtent(
                        maxCrossAxisExtent: 200,
                        crossAxisSpacing: espacio,
                        mainAxisSpacing: espacio,
                        mainAxisExtent: 196 * escala,
                      ),
                itemCount: productos.length,
                itemBuilder: (context, i) => _ficha(productos[i]),
              );
            }),
          );
        }),
      ),
    );
  }

  Widget _ficha(Product product) => Obx(() => FichaProducto(
        producto: product,
        cantidad: controller.cartItems
                .firstWhereOrNull((i) => i.productId == product.id)
                ?.quantity ??
            0,
        fijado: controller.isPinned(product.id),
        onAgregar: () => controller.addProductToCart(product),
        onFijar: () => controller.togglePinned(product),
      ));
}

class _Cobro extends GetView<PointOfSaleController> {
  const _Cobro();

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      child: Align(
        alignment: Alignment.topLeft,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const _Titulo('¿Cómo paga?'),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    AvisoFaltantes(controller: controller),
                    Obx(() => SelectorMetodoPago(
                          grande: true,
                          metodos: controller.paymentMethods,
                          elegido: controller.selectedPaymentMethod,
                          onElegir: controller.setPaymentMethod,
                        )),
                    const SizedBox(height: 24),
                    PagoSegunMetodo(controller: controller),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Listo extends GetView<PointOfSaleController> {
  const _Listo();

  @override
  Widget build(BuildContext context) {
    final venta = controller.ultimaVenta;
    if (venta == null) return const SizedBox.shrink();
    return CentradoDesplazable(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: VentaListaContenido(venta: venta),
      ),
    );
  }
}

/// Abajo, a todo lo ancho: lo que se puede hacer en este momento. A la
/// izquierda lo secundario (vaciar, regresar); a la derecha, el botón
/// principal y, junto a él, lo que falta para poder pulsarlo.
///
/// La barra mide siempre lo mismo: si creciera con el aviso, la venta y el
/// total brincarían al cambiar de forma de pago.
class _BarraDeAcciones extends GetView<PointOfSaleController> {
  const _BarraDeAcciones();

  @override
  Widget build(BuildContext context) {
    final c = context.colores;
    return Container(
      decoration: BoxDecoration(
        color: c.cardBackground,
        border: Border(top: BorderSide(color: c.divisor)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
          child: Obx(() {
            final etapa = controller.etapa;
            final vacia = controller.cartItems.isEmpty;
            final total = dinero(controller.finalAmount);
            final List<Widget> izquierda;
            final Widget principal;
            String? aviso;
            switch (etapa) {
              case EtapaVenta.productos:
                izquierda = [
                  TextButton.icon(
                    onPressed: vacia ? null : () => _vaciarVenta(controller),
                    icon: const Icon(Icons.delete_outline),
                    label: const Text('Vaciar venta'),
                    style: TextButton.styleFrom(
                      foregroundColor: AppColors.error,
                      minimumSize: const Size(0, 46),
                      textStyle: const TextStyle(
                          fontSize: 15, fontWeight: FontWeight.w600),
                    ),
                  ),
                ];
                principal = BotonGuardar(
                  texto: vacia ? 'Cobrar' : 'Cobrar $total',
                  icono: Icons.point_of_sale,
                  onPressed: vacia ? null : controller.irACobrar,
                );
              case EtapaVenta.cobro:
                aviso = controller.faltaParaCobrar;
                izquierda = [
                  TextButton.icon(
                    onPressed: controller.isProcessingPayment
                        ? null
                        : controller.regresarALaVenta,
                    icon: const Icon(Icons.arrow_back),
                    label: const Text('Regresar a la venta'),
                    style: TextButton.styleFrom(
                      foregroundColor: c.textSecondary,
                      minimumSize: const Size(0, 46),
                      textStyle: const TextStyle(
                          fontSize: 15, fontWeight: FontWeight.w600),
                    ),
                  ),
                ];
                principal = BotonGuardar(
                  texto: 'Cobrar $total',
                  icono: Icons.check,
                  guardando: controller.isProcessingPayment,
                  onPressed: aviso == null ? controller.processSale : null,
                );
              case EtapaVenta.listo:
                izquierda = const [];
                principal = BotonGuardar(
                  texto: 'Nueva venta',
                  icono: Icons.add_shopping_cart,
                  onPressed: controller.nuevaVenta,
                );
            }
            final textoAviso = aviso == null
                ? null
                : Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.info_outline,
                          size: 20, color: c.textSecondary),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          aviso,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.end,
                          style:
                              TextStyle(color: c.textSecondary, fontSize: 15),
                        ),
                      ),
                    ],
                  );
            // El mismo tamaño en todos los momentos de la venta.
            final boton = ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 240),
              child: SizedBox(height: 52, child: principal),
            );
            // En una fila: lo secundario a la izquierda, el botón principal
            // a la derecha. Con letra muy grande no caben: pasa a renglones,
            // todos a la derecha.
            if (MediaQuery.textScalerOf(context).scale(14) / 14 > 1.3) {
              return Wrap(
                alignment: WrapAlignment.end,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 12,
                runSpacing: 8,
                children: [
                  ...izquierda,
                  if (textoAviso != null) textoAviso,
                  principal
                ],
              );
            }
            // Dos grupos en los extremos (spaceBetween): lo secundario
            // pegado a la izquierda y el botón principal pegado a la
            // derecha, como el "Pagar" del súper. Antes el botón flotaba a
            // media barra: la izquierda apartaba espacio que no usaba.
            return Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Flexible(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final accion in izquierda) Flexible(child: accion),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Flexible(
                  flex: 2,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (textoAviso != null) ...[
                        Flexible(child: textoAviso),
                        const SizedBox(width: 16),
                      ],
                      boton,
                    ],
                  ),
                ),
              ],
            );
          }),
        ),
      ),
    );
  }
}

Future<void> _vaciarVenta(PointOfSaleController controller) async {
  final unidades = controller.totalUnidades;
  final confirmado = await Get.dialog<bool>(AlertDialog(
    title: const Text('Vaciar venta'),
    content: Text(unidades == 1
        ? '¿Quitar el producto de la venta?'
        : '¿Quitar los $unidades productos de la venta?'),
    actions: [
      BotonCancelar(onPressed: () => Get.back(result: false)),
      BotonGuardar(
        texto: 'Vaciar',
        compacto: true,
        color: AppColors.error,
        onPressed: () => Get.back(result: true),
      ),
    ],
  ));
  if (confirmado == true) controller.clearCart();
}
