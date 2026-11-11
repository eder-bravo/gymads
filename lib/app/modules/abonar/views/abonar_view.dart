import 'package:gymads/app/core/widgets/diseno_escritorio.dart';
import 'package:gymads/app/core/utils/plataforma_app.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:gymads/core/theme/app_colors.dart';
import 'package:gymads/app/core/widgets/cached_user_image.dart';
import 'package:gymads/app/core/widgets/tour_step.dart';
import 'package:gymads/app/global_widgets/app_header.dart';

import '../../../core/widgets/refrescable.dart';
import '../controllers/abonar_controller.dart';
import '../../../data/models/user_model.dart';
import '../../../data/repositories/codigo_abono_libre_repository.dart';
import '../vigencia.dart';
import 'cobrar_visita_view.dart';
import '../../../core/widgets/centrado_desplazable.dart';
import 'package:gymads/app/core/widgets/formulario.dart';
import 'package:gymads/app/core/widgets/metodo_de_pago.dart';
import 'package:gymads/app/core/utils/referencia_de_pago.dart';

class AbonarView extends GetView<AbonarController> {
  const AbonarView({super.key});

  @override
  Widget build(BuildContext context) {
    final c = context.colores;
    return ScaffoldAdaptable(
      anchoMaximo:
          PlataformaApp.pantallaGrande ? ScaffoldAdaptable.anchoSeccion : 800,
      backgroundColor: c.backgroundColor,
      appBar: GymAppBar(
        title: 'Abonar',
        actions: [
          // Solo mientras se busca: con un cobro a medias o ya hecho, el botón
          // no recargaría nada de lo que hay en pantalla.
          Obx(() {
            final buscando = !controller.isSuccess.value &&
                controller.selectedClient.value == null;
            if (!buscando) return const SizedBox.shrink();
            return IconButton(
              icon: const Icon(Icons.refresh),
              onPressed: controller.refrescar,
              tooltip: 'Actualizar',
            );
          }),
        ],
      ),
      // Builder: en escritorio, el ancho que se mide es el del contenido, sin
      // la barra lateral.
      body: SafeArea(
        child: Builder(
          builder: (context) => Obx(() {
            if (controller.isSuccess.value) {
              return _buildSuccessState(context);
            }

            if (controller.selectedClient.value == null) {
              return _buildSearchState(context);
            }

            if (PlataformaApp.pantallaGrande) {
              return _formularioTableta(context,
                  dosColumnas: _dosColumnas(context));
            }
            return _buildAbonarForm(context);
          }),
        ),
      ),
      // El botón de cobrar, fijo abajo y con el monto: siempre a la vista.
      bottomNavigationBar: Builder(
        builder: (context) => Obx(() {
          final cobrando = !controller.isSuccess.value &&
              controller.selectedClient.value != null;
          if (!cobrando || _dosColumnas(context)) {
            return const SizedBox.shrink();
          }
          return _botonCobrar(context, directo: PlataformaApp.pantallaGrande);
        }),
      ),
    );
  }

  /// En tableta acostada y en escritorio el cobro va en dos columnas: los
  /// pasos y, al lado, el resumen con el botón de cobrar.
  static bool _dosColumnas(BuildContext context) =>
      PlataformaApp.pantallaGrande && MediaQuery.sizeOf(context).width >= 820;

  Widget _buildSearchState(BuildContext context) {
    if (PlataformaApp.pantallaGrande) return _busquedaTableta(context);
    final c = context.colores;
    return Padding(
      padding: const EdgeInsets.all(24.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Visita de un día: se cobra sin registrarlo como cliente.
          TourStep(
            tourKey: controller.keyVisita,
            title: 'Cobrar una visita',
            description: 'Cobra un día a alguien que no es cliente.',
            isFirstStep: true,
            child: Obx(() {
              final precio = controller.prices.value?.priceDay;
              final boton = OutlinedButton.icon(
                onPressed: () => abrirCobrarVisita(precioDia: precio),
                icon: const Icon(Icons.confirmation_number_outlined, size: 20),
                label: Text(precio == null
                    ? 'Cobrar visita'
                    : 'Cobrar visita · ${pesos(precio)}'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.accent,
                  side: BorderSide(color: AppColors.accent.withOpacity(0.5)),
                  // En escritorio, del ancho de su texto y a la derecha:
                  // la búsqueda del cliente es lo principal de la pantalla.
                  minimumSize: PlataformaApp.pantallaGrande
                      ? const Size(0, 48)
                      : const Size.fromHeight(48),
                  padding: PlataformaApp.pantallaGrande
                      ? const EdgeInsets.symmetric(horizontal: 20)
                      : null,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12)),
                  textStyle: const TextStyle(
                      fontSize: 15, fontWeight: FontWeight.w600),
                ),
              );
              return PlataformaApp.pantallaGrande
                  ? Align(alignment: Alignment.centerRight, child: boton)
                  : boton;
            }),
          ),
          const SizedBox(height: 16),
          TourStep(
            tourKey: controller.keyBuscar,
            title: 'Busca al cliente',
            description:
                'Busca por nombre o teléfono, o pasa su tarjeta por el lector.',
            child: AppSearchField(
              hintText: 'Buscar cliente...',
              controller: controller.searchController,
              keyboardType: TextInputType.phone,
            ),
          ),
          const SizedBox(height: 16),
          Expanded(
            child: TourStep(
              tourKey: controller.keyResultados,
              title: 'Cobra su membresía',
              description: '${PlataformaApp.toca} un cliente para cobrarle.',
              isLastStep: true,
              child: Obx(() {
                if (controller.isLoadingClients.value) {
                  return const Center(
                      child:
                          CircularProgressIndicator(color: AppColors.accent));
                }

                if (controller.searchResults.isEmpty) {
                  return Refrescable.centrado(
                    onRefresh: controller.refrescar,
                    child: Text(
                      controller.searchController.text.trim().isEmpty
                          ? 'No hay clientes registrados'
                          : 'No se encontraron resultados',
                      style: TextStyle(color: c.textSecondary),
                    ),
                  );
                }

                return Refrescable(
                  onRefresh: controller.refrescar,
                  child: ListView.builder(
                    itemCount: controller.searchResults.length,
                    itemBuilder: (context, index) {
                      final client = controller.searchResults[index];
                      return Card(
                        color: c.cardBackground,
                        margin: const EdgeInsets.only(bottom: 8),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12)),
                        child: LayoutBuilder(builder: (context, limites) {
                          final escala =
                              MediaQuery.textScalerOf(context).scale(14) / 14;
                          if (limites.maxWidth < 280 * escala) {
                            return InkWell(
                              onTap: () => controller.selectClient(client),
                              borderRadius: BorderRadius.circular(12),
                              child: Padding(
                                padding: const EdgeInsets.all(16),
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    Align(
                                      alignment: Alignment.centerLeft,
                                      child: UserThumbnail(
                                        imageUrl: client.photoUrl,
                                        userName: client.name,
                                        size: 40,
                                      ),
                                    ),
                                    const SizedBox(height: 12),
                                    Text(client.name,
                                        style: TextStyle(
                                            color: c.textPrimary,
                                            fontWeight: FontWeight.bold)),
                                    Text('Tel: ${client.phone}',
                                        style:
                                            TextStyle(color: c.textSecondary)),
                                  ],
                                ),
                              ),
                            );
                          }
                          return ListTile(
                            onTap: () => controller.selectClient(client),
                            leading: UserThumbnail(
                              imageUrl: client.photoUrl,
                              userName: client.name,
                              size: 40,
                            ),
                            title: Text(
                              client.name,
                              style: TextStyle(
                                  color: c.textPrimary,
                                  fontWeight: FontWeight.bold),
                            ),
                            subtitle: Text(
                              'Tel: ${client.phone}',
                              style: TextStyle(color: c.textSecondary),
                            ),
                            trailing: const Icon(Icons.arrow_forward_ios,
                                size: 16, color: AppColors.accent),
                          );
                        }),
                      );
                    },
                  ),
                );
              }),
            ),
          ),
        ],
      ),
    );
  }

  /// Buscar cliente en tableta y escritorio: el buscador con "Cobrar visita" al lado y los
  /// clientes en tarjetas grandes (2 o 3 por fila) con su foto y cómo está su
  /// membresía. Una lista de filas delgadas dejaba casi toda la pantalla
  /// vacía. Tocar una tarjeta abre el cobro, como en el teléfono.
  Widget _busquedaTableta(BuildContext context) {
    final c = context.colores;
    final escala = MediaQuery.textScalerOf(context).scale(14) / 14;
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Buscador con "Cobrar visita" al lado; si la ventana es angosta,
          // el botón va arriba, a la derecha.
          LayoutBuilder(builder: (context, limites) {
            final buscador = TourStep(
              tourKey: controller.keyBuscar,
              title: 'Busca al cliente',
              description: 'Busca por nombre o teléfono, o pasa su '
                  'tarjeta por el lector.',
              child: AppSearchField(
                hintText: 'Buscar cliente...',
                controller: controller.searchController,
                keyboardType: TextInputType.phone,
              ),
            );
            final visita = TourStep(
              tourKey: controller.keyVisita,
              title: 'Cobrar una visita',
              description: 'Cobra un día a alguien que no es cliente.',
              isFirstStep: true,
              child: Obx(() {
                final precio = controller.prices.value?.priceDay;
                return OutlinedButton.icon(
                  onPressed: () => abrirCobrarVisita(precioDia: precio),
                  icon:
                      const Icon(Icons.confirmation_number_outlined, size: 22),
                  label: Text(precio == null
                      ? 'Cobrar visita'
                      : 'Cobrar visita · ${pesos(precio)}'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.accent,
                    side: BorderSide(color: AppColors.accent.withOpacity(0.5)),
                    minimumSize: const Size(0, 56),
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14)),
                    textStyle: const TextStyle(
                        fontSize: 16, fontWeight: FontWeight.w600),
                  ),
                );
              }),
            );
            if (limites.maxWidth >= 560 * escala) {
              return Row(children: [
                Expanded(child: buscador),
                const SizedBox(width: 16),
                visita,
              ]);
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Align(alignment: Alignment.centerRight, child: visita),
                const SizedBox(height: 12),
                buscador,
              ],
            );
          }),
          const SizedBox(height: 20),
          Expanded(
            child: TourStep(
              tourKey: controller.keyResultados,
              title: 'Cobra su membresía',
              description: '${PlataformaApp.toca} un cliente para cobrarle.',
              isLastStep: true,
              child: Obx(() {
                if (controller.isLoadingClients.value) {
                  return const Center(
                      child:
                          CircularProgressIndicator(color: AppColors.accent));
                }
                if (controller.searchResults.isEmpty) {
                  return Refrescable.centrado(
                    onRefresh: controller.refrescar,
                    child: Text(
                      controller.searchController.text.trim().isEmpty
                          ? 'No hay clientes registrados'
                          : 'No se encontraron resultados',
                      style: TextStyle(color: c.textSecondary, fontSize: 16),
                    ),
                  );
                }
                final ahora = DateTime.now();
                final clientes = controller.searchResults.toList();
                // Como una rejilla, pero cada fila mide lo que necesitan sus
                // tarjetas: una fecha larga ocupa dos renglones en vez de
                // cortarse. En escritorio, tarjetas un poco más anchas.
                // Con letra grande, menos tarjetas por fila.
                final maximo = (PlataformaApp.escritorio ? 380.0 : 340.0) *
                    escala.clamp(1.0, 1.5);
                return LayoutBuilder(builder: (context, limites) {
                  final columnas =
                      (limites.maxWidth / (maximo + 16)).ceil().clamp(1, 12);
                  return Refrescable(
                    onRefresh: controller.refrescar,
                    child: ListView.separated(
                      padding: const EdgeInsets.only(bottom: 24),
                      itemCount: (clientes.length / columnas).ceil(),
                      separatorBuilder: (_, __) => const SizedBox(height: 16),
                      itemBuilder: (context, fila) => IntrinsicHeight(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            for (var i = 0; i < columnas; i++) ...[
                              if (i > 0) const SizedBox(width: 16),
                              Expanded(
                                child: fila * columnas + i < clientes.length
                                    ? _TarjetaCliente(
                                        cliente: clientes[fila * columnas + i],
                                        situacion: situacionDe(
                                            clientes[fila * columnas + i],
                                            ahora,
                                            resumida: true),
                                        onTap: () => controller.selectClient(
                                            clientes[fila * columnas + i]),
                                      )
                                    : const SizedBox.shrink(),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  );
                });
              }),
            ),
          ),
        ],
      ),
    );
  }

  /// El cobro en tres pasos, de arriba abajo: cuánto tiempo, cómo paga y el
  /// resumen. Solo uno está abierto; los ya hechos se cierran y muestran lo
  /// elegido, con "Cambiar" para volver. El botón de abajo ([_botonCobrar])
  /// dice "Continuar" hasta el resumen, y ahí "Cobrar $…".
  Widget _buildAbonarForm(BuildContext context) {
    final client = controller.selectedClient.value!;
    return ListView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
      children: [
        _cabeceraCliente(context, client),
        const SizedBox(height: 20),
        Obx(() => _seccionPaso(
              context,
              1,
              '¿Cuánto tiempo paga?',
              hecho: '${controller.periodoElegido} · '
                  '${pesos(controller.montoAbono)}',
              contenido: () => _pasoTiempo(context),
            )),
        Obx(() => _seccionPaso(
              context,
              2,
              '¿Cómo paga?',
              hecho: nombreMetodoDePago(controller.paymentMethod.value),
              contenido: () => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SelectorMetodoPago(
                    metodos: controller.paymentMethods,
                    elegido: controller.paymentMethod.value,
                    onElegir: controller.setPaymentMethod,
                  ),
                  if (controller.usaReferenciaPago)
                    Padding(
                      padding: const EdgeInsets.only(top: 16),
                      child: CampoReferenciaPago(controlador: controller),
                    ),
                ],
              ),
            )),
        Obx(() => _seccionPaso(
              context,
              3,
              'Resumen',
              hecho: '',
              contenido: () => _resumen(context),
            )),
      ],
    );
  }

  /// El cobro en tableta y escritorio: con espacio de sobra no hace falta ir paso por
  /// paso. Todo está abierto a la vez y se cobra directo, sin "Continuar".
  /// Acostada, el resumen y el botón quedan fijos a la derecha; de pie, el
  /// resumen va al final y el botón abajo.
  Widget _formularioTableta(BuildContext context, {required bool dosColumnas}) {
    final c = context.colores;
    final client = controller.selectedClient.value!;
    final pasos = ListView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
      children: [
        _cabeceraCliente(context, client),
        const SizedBox(height: 20),
        _paso(context, 1, '¿Cuánto tiempo paga?'),
        Obx(() => _pasoTiempo(context)),
        const SizedBox(height: 24),
        _paso(context, 2, '¿Cómo paga?'),
        Obx(() => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Las fichas grandes, como en el cobro de Vender: cobrar se
                // ve igual en toda la app.
                SelectorMetodoPago(
                  grande: true,
                  metodos: controller.paymentMethods,
                  elegido: controller.paymentMethod.value,
                  onElegir: controller.setPaymentMethod,
                ),
                if (controller.usaReferenciaPago)
                  Padding(
                    padding: const EdgeInsets.only(top: 16),
                    child: CampoReferenciaPago(controlador: controller),
                  ),
              ],
            )),
        if (!dosColumnas) ...[
          const SizedBox(height: 24),
          _paso(context, 3, 'Resumen'),
          Obx(() => _resumen(context)),
        ],
      ],
    );
    if (!dosColumnas) return pasos;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(child: pasos),
        Container(
          width: 360,
          // En escritorio el contenido no llega a la orilla de la ventana:
          // una tarjeta con margen en vez de un panel pegado a la derecha.
          margin: PlataformaApp.escritorio
              ? const EdgeInsets.fromLTRB(8, 16, 16, 16)
              : null,
          decoration: PlataformaApp.escritorio
              ? BoxDecoration(
                  color: c.cardBackground,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: c.divisor),
                )
              : BoxDecoration(
                  color: c.cardBackground,
                  border: Border(left: BorderSide(color: c.divisor)),
                ),
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _paso(context, 3, 'Resumen'),
              Expanded(
                child: SingleChildScrollView(
                  child: Obx(() => _resumen(context)),
                ),
              ),
              const SizedBox(height: 16),
              Obx(() => _botonCobrar(context, directo: true, enPanel: true)),
            ],
          ),
        ),
      ],
    );
  }

  /// Un paso del cobro. Ya hecho: cerrado, con palomita, lo elegido y
  /// "Cambiar". Abierto: su título y su contenido. Por venir: solo el
  /// título, apagado, para que se vea qué sigue.
  Widget _seccionPaso(
    BuildContext context,
    int numero,
    String titulo, {
    required String hecho,
    required Widget Function() contenido,
  }) {
    final c = context.colores;
    final actual = controller.pasoActual.value;
    final Widget cuerpo;

    if (numero < actual) {
      cuerpo = Material(
        color: c.cardBackground,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () => controller.irAPaso(numero),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
            child: Row(
              children: [
                const Icon(Icons.check_circle,
                    color: AppColors.success, size: 28),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        titulo,
                        style: TextStyle(color: c.textSecondary, fontSize: 13),
                      ),
                      Text(
                        hecho,
                        style: TextStyle(
                          color: c.textPrimary,
                          fontSize: 17,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ),
                TextButton(
                  onPressed: () => controller.irAPaso(numero),
                  child: const Text('Cambiar'),
                ),
              ],
            ),
          ),
        ),
      );
    } else {
      final abierto = numero == actual;
      cuerpo = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _paso(context, numero, titulo, apagado: !abierto),
          if (abierto) contenido(),
        ],
      );
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: AnimatedSize(
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
        alignment: Alignment.topCenter,
        child: cuerpo,
      ),
    );
  }

  /// Quién paga: foto grande, nombre y cómo está su membresía en palabras.
  Widget _cabeceraCliente(BuildContext context, UserModel client) {
    final c = context.colores;
    final situacion = situacionDe(client, DateTime.now(),
        resumida: PlataformaApp.pantallaGrande);
    final color = situacion.vencido ? AppColors.error : c.textSecondary;
    return Row(
      children: [
        UserThumbnail(
          imageUrl: client.photoUrl,
          userName: client.name,
          size: 72,
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                client.name,
                style: TextStyle(
                  fontSize: 21,
                  fontWeight: FontWeight.bold,
                  color: c.titleColor,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                situacion.texto,
                style: TextStyle(
                  color: color,
                  fontSize: 15,
                  fontWeight:
                      situacion.vencido ? FontWeight.w600 : FontWeight.normal,
                ),
              ),
              if (situacion.detalle != null)
                Text(
                  situacion.detalle!,
                  style: TextStyle(color: c.textSecondary, fontSize: 14),
                ),
            ],
          ),
        ),
        if (PlataformaApp.pantallaGrande)
          TextButton.icon(
            onPressed: controller.clearSelection,
            icon: const Icon(Icons.swap_horiz, size: 18),
            label: const Text('Cambiar cliente'),
            style: TextButton.styleFrom(
              foregroundColor: c.textSecondary,
              textStyle:
                  const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
            ),
          )
        else
          IconButton(
            onPressed: controller.clearSelection,
            icon: Icon(Icons.close, color: c.textSecondary),
            tooltip: 'Cambiar cliente',
          ),
      ],
    );
  }

  /// "① ¿Cuánto tiempo paga?": el número en un círculo y el título grande.
  Widget _paso(BuildContext context, int numero, String titulo,
      {bool apagado = false}) {
    final c = context.colores;
    final color = apagado ? c.textSecondary.withOpacity(0.5) : AppColors.accent;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        children: [
          Container(
            width: 28,
            height: 28,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: color,
              shape: BoxShape.circle,
            ),
            child: Text(
              '$numero',
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.bold,
                fontSize: 15,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              titulo,
              style: TextStyle(
                color: apagado ? c.textSecondary : c.textPrimary,
                fontSize: 17,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Paso 1. Con abono libre se escribe la cantidad, se elige la unidad y
  /// después se captura el precio de cada periodo para calcular el total.
  Widget _pasoTiempo(BuildContext context) {
    final c = context.colores;
    final fijo = controller.isPrecioFijo.value;
    final periodos =
        fijo ? controller.periodosConPrecio : controller.durationTypes;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (controller.hayCostosFijos) ...[
          _pestanasModo(context, fijo),
          const SizedBox(height: 14),
        ],
        if (!fijo) ...[
          TextField(
            key: const Key('cantidad_libre'),
            controller: controller.cantidadLibreController,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            style: TextStyle(
              color: c.textPrimary,
              fontSize: 24,
              fontWeight: FontWeight.bold,
            ),
            decoration: const InputDecoration(labelText: '¿Cuántos periodos?'),
          ),
          const SizedBox(height: 18),
          Text('Elige el periodo',
              style: TextStyle(color: c.textSecondary, fontSize: 16)),
          const SizedBox(height: 10),
        ],
        LayoutBuilder(builder: (context, medidas) {
          final ancho = (medidas.maxWidth - 10) / 2;
          return Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (final p in periodos)
                SizedBox(
                    width: ancho, child: _tarjetaPeriodo(context, p, fijo)),
            ],
          );
        }),
        if (fijo) ...[
          const SizedBox(height: 18),
          _cuantos(context),
        ] else ...[
          const SizedBox(height: 18),
          TextField(
            key: const Key('monto_libre'),
            controller: controller.montoLibreController,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp(r'^\d+\.?\d{0,2}'))
            ],
            style: TextStyle(
              color: c.textPrimary,
              fontSize: 24,
              fontWeight: FontWeight.bold,
            ),
            decoration: InputDecoration(
              labelText:
                  'Precio por ${periodoEnPalabras(1, controller.durationType.value).substring(2)}',
              prefixText: '\$ ',
              prefixStyle: const TextStyle(
                color: AppColors.accent,
                fontSize: 24,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          if (controller.durationValue.value > 0 &&
              controller.montoLibre.value > 0) ...[
            const SizedBox(height: 16),
            Text(
              '${controller.periodoElegido} × ${pesos(controller.montoLibre.value)} = ${pesos(controller.montoAbono)}',
              key: const Key('total_libre'),
              style: TextStyle(
                color: c.textPrimary,
                fontSize: 18,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ],
      ],
    );
  }

  /// "Costo fijo | Abono libre", como dos botones grandes.
  Widget _pestanasModo(BuildContext context, bool fijo) {
    final c = context.colores;
    // El mostrador necesita el código del encargado para pasar a libre.
    final conCandado =
        controller.necesitaCodigoParaLibre && !controller.libreAutorizado.value;
    Widget pestana(String texto, bool valor) {
      final elegida = fijo == valor;
      final candado = !valor && conCandado;
      final estilo = TextStyle(
        fontSize: 15,
        fontWeight: elegida ? FontWeight.bold : FontWeight.w500,
        color: elegida ? Colors.white : c.textSecondary,
      );
      return Expanded(
        child: Material(
          color: elegida ? AppColors.accent : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          child: InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: () => candado
                ? _pedirCodigo(context)
                : controller.setPrecioFijo(valor),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: candado
                  ? Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.lock_outline, size: 16, color: estilo.color),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(texto,
                              textAlign: TextAlign.center, style: estilo),
                        ),
                      ],
                    )
                  : Text(texto, textAlign: TextAlign.center, style: estilo),
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: c.contraste.withOpacity(0.04),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: c.contraste.withOpacity(0.10)),
      ),
      child: Row(children: [
        pestana('Costo fijo', true),
        pestana('Abono libre', false),
      ]),
    );
  }

  /// Pide el código del encargado para cobrar este abono libre. Sin código
  /// configurado, explica dónde se crea.
  Future<void> _pedirCodigo(BuildContext context) async {
    final hay = await controller.codigoRepository.hayCodigo();
    if (hay == false) {
      await Get.dialog<void>(AlertDialog(
        scrollable: true,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Aún no hay código'),
        content: const Text(
          'El dueño o el encargado lo crea en Configuración › Precios de '
          'abonos.',
          style: TextStyle(height: 1.35),
        ),
        actions: [
          BotonGuardar(
              texto: 'Entendido', compacto: true, onPressed: () => Get.back()),
        ],
      ));
      return;
    }
    await Get.dialog<void>(_DialogoCodigo(controller: controller));
  }

  /// Una opción de periodo: singular con costo fijo, unidad con abono libre.
  Widget _tarjetaPeriodo(BuildContext context, String periodo, bool fijo) {
    final c = context.colores;
    final elegida = controller.durationType.value == periodo;
    final precio = controller.prices.value?.priceFor(periodo);
    return Material(
      color: elegida ? AppColors.accent.withOpacity(0.12) : c.cardBackground,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: elegida ? AppColors.accent : c.borde,
          width: elegida ? 2 : 1,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => controller.setDurationType(periodo),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 14, 10, 14),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      fijo ? periodoEnPalabras(1, periodo) : periodo,
                      style: TextStyle(
                        color: c.textPrimary,
                        fontSize: 17,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (fijo && precio != null)
                      Text(
                        pesos(precio),
                        style: const TextStyle(
                          color: AppColors.accent,
                          fontSize: 20,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                  ],
                ),
              ),
              if (elegida)
                const Icon(Icons.check_circle, color: AppColors.accent),
            ],
          ),
        ),
      ),
    );
  }

  /// "¿Cuántos?  [ − ]  2 meses  [ + ]", con botones grandes.
  Widget _cuantos(BuildContext context) {
    final c = context.colores;
    Widget boton(IconData icono, String ayuda, VoidCallback? accion) {
      return Material(
        color: c.cardBackground,
        shape: CircleBorder(side: BorderSide(color: c.borde)),
        child: IconButton(
          onPressed: accion,
          tooltip: ayuda,
          icon: Icon(icono, size: 26),
          color: AppColors.accent,
          constraints: const BoxConstraints(minWidth: 52, minHeight: 52),
        ),
      );
    }

    return Row(
      children: [
        Expanded(
          child: Text(
            '¿Cuántos?',
            style: TextStyle(color: c.textSecondary, fontSize: 16),
          ),
        ),
        boton(
          Icons.remove,
          'Uno menos',
          controller.durationValue.value > 1
              ? controller.decrementDuration
              : null,
        ),
        SizedBox(
          width: 104,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              controller.periodoElegido,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: c.textPrimary,
                fontSize: 18,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ),
        boton(Icons.add, 'Uno más', controller.incrementDuration),
      ],
    );
  }

  /// Paso 3: como un recibo. Qué paga, cuánto y hasta cuándo queda pagado.
  Widget _resumen(BuildContext context) {
    final c = context.colores;
    final fijo = controller.isPrecioFijo.value;
    final precio = controller.configuredPrice;
    final total = controller.totalAmount;
    final inscripcion = controller.inscripcionACobrar;
    final hasta = controller.calculateNewExpirationDate();

    Widget renglon(String izquierda, String derecha, {bool grande = false}) {
      final estilo = TextStyle(
        color: grande ? c.textPrimary : c.textSecondary,
        fontSize: grande ? 20 : 16,
        fontWeight: grande ? FontWeight.bold : FontWeight.normal,
      );
      final monto = Text(derecha,
          style: grande
              ? estilo.copyWith(color: AppColors.accent, fontSize: 24)
              : estilo);
      if (!PlataformaApp.pantallaGrande) {
        return Row(
          children: [
            Expanded(child: Text(izquierda, style: estilo)),
            monto,
          ],
        );
      }
      // En el panel lateral (360) con texto grande, el monto se achica en vez
      // de salirse.
      return LayoutBuilder(
        builder: (context, limites) => Row(
          children: [
            Expanded(child: Text(izquierda, style: estilo)),
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: limites.maxWidth * 0.6),
              child: FittedBox(fit: BoxFit.scaleDown, child: monto),
            ),
          ],
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: c.cardBackground,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: c.borde),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Cliente nuevo: la inscripción, marcada; se puede quitar.
          if (controller.aplicaInscripcion) ...[
            _casillaInscripcion(context),
            const SizedBox(height: 14),
          ],
          renglon(
            '${controller.periodoElegido} × ${pesos(fijo ? (precio ?? 0) : controller.montoLibre.value)}',
            pesos(controller.montoAbono),
          ),
          if (inscripcion > 0) ...[
            const SizedBox(height: 8),
            renglon('Inscripción', pesos(inscripcion)),
          ],
          Divider(height: 24, color: c.divisor),
          renglon('Total', pesos(total), grande: true),
          const SizedBox(height: 14),
          Row(
            children: [
              const Icon(Icons.event_available, color: AppColors.success),
              const SizedBox(width: 10),
              Expanded(
                child: Text.rich(
                  TextSpan(children: [
                    const TextSpan(text: 'Pagado hasta: '),
                    TextSpan(
                      text: fechaLarga(hasta, conDia: true),
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ]),
                  style: TextStyle(color: c.textPrimary, fontSize: 16),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// "Cobrar inscripción · $200", marcada por defecto. El monto es el del
  /// gimnasio: aquí solo se decide si se cobra.
  Widget _casillaInscripcion(BuildContext context) {
    final c = context.colores;
    final marcada = controller.cobrarInscripcion.value;
    final radio = BorderRadius.circular(12);
    return Material(
      color: marcada ? AppColors.accent.withOpacity(0.08) : Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: radio,
        side: BorderSide(
            color: marcada ? AppColors.accent.withOpacity(0.5) : c.borde),
      ),
      child: InkWell(
        key: const Key('casilla_inscripcion'),
        borderRadius: radio,
        onTap: controller.cobrarInscripcion.toggle,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(4, 8, 12, 8),
          child: Row(
            children: [
              Checkbox(
                value: marcada,
                activeColor: AppColors.accent,
                onChanged: (v) =>
                    controller.cobrarInscripcion.value = v ?? false,
              ),
              const SizedBox(width: 4),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Cobrar inscripción · ${pesos(controller.precioInscripcion)}',
                      style: TextStyle(
                        color: c.textPrimary,
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Cliente nuevo: se cobra una sola vez.',
                      style: TextStyle(color: c.textSecondary, fontSize: 14),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// El botón de abajo, siempre en el mismo lugar: "Continuar" mientras se
  /// llenan los pasos y "Cobrar $1,000" en el resumen. Si falta algo, apagado
  /// y diciendo qué.
  ///
  /// [directo] (tableta y escritorio, con todo a la vista): cobra sin pasar por
  /// "Continuar". [enPanel]: dentro del resumen lateral, a todo lo ancho.
  Widget _botonCobrar(BuildContext context,
      {bool directo = false, bool enPanel = false}) {
    final c = context.colores;
    final pendiente = controller.montoPendiente;
    final pideCodigo = controller.codigoPendiente.value;
    final falta = controller.faltaParaCobrar;
    final enResumen = directo || controller.pasoActual.value == 3;
    final String texto;
    final VoidCallback? alPulsar;
    if (pendiente != null) {
      texto = pideCodigo
          ? 'Autorizar abono pendiente'
          : 'Confirmar abono de ${pesos(pendiente)}';
      alPulsar = pideCodigo
          ? () => _pedirCodigo(context)
          : controller.procesarAbono;
    } else {
      texto = !enResumen
          ? 'Continuar'
          : falta == null ? 'Cobrar ${pesos(controller.totalAmount)}' : 'Cobrar';
      alPulsar = falta == null
          ? (enResumen ? controller.procesarAbono : controller.continuar)
          : null;
    }
    final contenido = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: enPanel
          ? CrossAxisAlignment.stretch
          : PlataformaApp.pantallaGrande
              ? CrossAxisAlignment.end
              : CrossAxisAlignment.center,
      children: [
        if (pendiente != null)
          const Padding(
            padding: EdgeInsets.only(bottom: 8),
            child: Text('Se conservarán los datos del cobro anterior.'),
          )
        else if (falta != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              falta,
              style: TextStyle(color: c.textSecondary, fontSize: 15),
            ),
          ),
        BotonGuardar(
          texto: texto,
          guardando: controller.isLoading.value,
          onPressed: alPulsar,
        ),
      ],
    );
    return enPanel ? contenido : PieDeFormulario(child: contenido);
  }

  Widget _buildSuccessState(BuildContext context) {
    final c = context.colores;
    final client = controller.selectedClient.value!;
    final vence = client.expirationDate;
    return CentradoDesplazable(
      child: Padding(
        padding: const EdgeInsets.all(32.0),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                UserThumbnail(
                  imageUrl: client.photoUrl,
                  userName: client.name,
                  size: 110,
                ),
                Positioned(
                  right: -6,
                  bottom: -6,
                  child: Container(
                    decoration: BoxDecoration(
                      color: c.backgroundColor,
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(Icons.check_circle,
                        size: 44, color: AppColors.success),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 28),
            Text(
              '¡Listo!',
              style: TextStyle(
                fontSize: 30,
                fontWeight: FontWeight.bold,
                color: c.titleColor,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              vence == null
                  ? 'Se registró el pago de ${client.name}.'
                  : '${client.name} quedó pagado hasta el '
                      '${fechaLarga(vence)}.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 17, color: c.textSecondary),
            ),
            const SizedBox(height: 40),
            BotonGuardar(
              texto: 'Abonar a otro cliente',
              onPressed: controller.clearSelection,
            ),
          ],
        ),
      ),
    );
  }
}

/// Un cliente en la búsqueda de tableta: foto, nombre y cómo está su
/// membresía. Las vencidas llevan el borde y el estado en rojo, para verlas
/// de un vistazo.
class _TarjetaCliente extends StatelessWidget {
  const _TarjetaCliente({
    required this.cliente,
    required this.situacion,
    required this.onTap,
  });

  final UserModel cliente;
  final Situacion situacion;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colores;
    final vencido = situacion.vencido;
    // Sin fecha de vencimiento todavía no ha pagado: ni verde ni rojo.
    final nuevo = cliente.expirationDate == null;
    final color = vencido
        ? AppColors.error
        : nuevo
            ? c.textSecondary
            : AppColors.success;
    final radio = BorderRadius.circular(16);
    return Material(
      color: c.cardBackground,
      shape: RoundedRectangleBorder(
        borderRadius: radio,
        side: BorderSide(
          color: vencido ? AppColors.error.withOpacity(0.45) : c.borde,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  UserThumbnail(
                    imageUrl: cliente.photoUrl,
                    userName: cliente.name,
                    size: 56,
                  ),
                  const Spacer(),
                  const Icon(Icons.arrow_forward_ios,
                      size: 18, color: AppColors.accent),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                cliente.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: c.textPrimary,
                  fontSize: 17,
                  fontWeight: FontWeight.bold,
                ),
              ),
              // El estado abajo, a la misma altura en toda la fila.
              const SizedBox(height: 10),
              const Spacer(),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    vencido
                        ? Icons.event_busy_outlined
                        : nuevo
                            ? Icons.person_add_alt_outlined
                            : Icons.event_available_outlined,
                    size: 18,
                    color: color,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    // Sin límite de renglones: la fila crece con la tarjeta.
                    child: Text(
                      situacion.texto,
                      style: TextStyle(
                        color: vencido ? AppColors.error : c.textPrimary,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
              if (situacion.detalle != null)
                Padding(
                  padding: const EdgeInsets.only(top: 2, left: 24),
                  child: Text(
                    situacion.detalle!,
                    style: TextStyle(color: c.textSecondary, fontSize: 14),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// "Autorización del encargado": su código para cobrar un abono libre. Se
/// comprueba en el servidor y autoriza solo este cobro.
class _DialogoCodigo extends StatefulWidget {
  const _DialogoCodigo({required this.controller});

  final AbonarController controller;

  @override
  State<_DialogoCodigo> createState() => _DialogoCodigoState();
}

class _DialogoCodigoState extends State<_DialogoCodigo> {
  final _pin = TextEditingController();
  bool _revisando = false;
  String? _error;

  @override
  void dispose() {
    _pin.dispose();
    super.dispose();
  }

  Future<void> _autorizar() async {
    if (_revisando) return;
    if (_pin.text.trim().length < 4) {
      setState(() => _error = 'Escribe el código (4 a 6 números).');
      return;
    }
    setState(() {
      _revisando = true;
      _error = null;
    });
    final resultado = await widget.controller.autorizarConCodigo(_pin.text);
    if (!mounted) return;
    if (resultado == ResultadoAutorizacion.ok) {
      Get.back();
      return;
    }
    setState(() {
      _revisando = false;
      _pin.clear();
      _error = switch (resultado) {
        ResultadoAutorizacion.incorrecto => 'Código incorrecto.',
        ResultadoAutorizacion.demasiadosIntentos =>
          'Demasiados intentos. Espera unos minutos.',
        ResultadoAutorizacion.sinCodigo =>
          'Aún no hay código. Se crea en Configuración › Precios de abonos.',
        _ => 'No se pudo revisar. Revisa tu conexión.',
      };
    });
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        scrollable: true,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Autorización del encargado'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Pide al encargado que escriba su código.',
              style: TextStyle(height: 1.35),
            ),
            const SizedBox(height: 16),
            TextField(
              key: const Key('codigo_encargado'),
              controller: _pin,
              autofocus: true,
              obscureText: true,
              keyboardType: TextInputType.number,
              maxLength: 6,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _autorizar(),
              style: const TextStyle(fontSize: 22, letterSpacing: 6),
              decoration: InputDecoration(
                labelText: 'Código del encargado',
                prefixIcon: const Icon(Icons.lock_outline),
                counterText: '',
                errorText: _error,
                errorMaxLines: 3,
              ),
            ),
          ],
        ),
        actions: [
          BotonCancelar(onPressed: () => Get.back()),
          BotonGuardar(
            texto: 'Autorizar',
            compacto: true,
            guardando: _revisando,
            onPressed: _autorizar,
          ),
        ],
      );
}
