import 'package:gymads/app/core/widgets/diseno_escritorio.dart';
import 'package:gymads/app/core/utils/plataforma_app.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../core/utils/app_logger.dart';
import '../../../core/utils/fallo_al_guardar.dart';
import '../../../core/utils/referencia_de_pago.dart';
import '../../../core/utils/snackbar_helper.dart';
import '../../../core/widgets/centrado_desplazable.dart';
import '../../../core/widgets/espera_global.dart';
import '../../../core/widgets/formulario.dart';
import '../../../core/widgets/metodo_de_pago.dart';
import '../../../data/services/carrito_guardado.dart';
import '../../../global_widgets/app_header.dart';
import '../../ingresos/controllers/ingresos_controller.dart';

/// Lo que se manda al registrar una visita.
typedef DatosVisita = ({
  String operacion,
  String? nombre,
  double monto,
  String metodoPago,
  String? referencia,
});

/// Registra la visita. Si no se pudo, lanza el error (la espera lo muestra).
typedef RegistrarVisita = Future<void> Function(DatosVisita datos);

/// Abre "Cobrar visita". [precioDia] es el precio por día configurado: llena
/// el monto, que se puede cambiar.
Future<void> abrirCobrarVisita({double? precioDia}) async {
  final double? cobrada;
  if (PlataformaApp.pantallaGrande) {
    // En una ventana no hay ruta que libere el controlador al cerrarse.
    Get.put(CobrarVisitaController(precioDia: precioDia));
    try {
      cobrada = await abrirFormulario<double>(() => const CobrarVisitaView());
    } finally {
      Get.delete<CobrarVisitaController>();
    }
  } else {
    cobrada = await Get.to<double>(
      () => const CobrarVisitaView(),
      binding: BindingsBuilder(() {
        Get.put(CobrarVisitaController(precioDia: precioDia));
      }),
    );
  }
  if (cobrada != null) {
    SnackbarHelper.success(
        'Visita cobrada', '${dinero(cobrada)} · entrada anotada');
  }
}

/// Registra la visita en la base de datos: su cobro en Ingresos y su entrada
/// en Entradas, en una sola operación (`registrar_visita`).
Future<void> registrarVisitaEnSupabase(DatosVisita d) async {
  try {
    await Supabase.instance.client
        .rpc('registrar_visita_con_recibo', params: _solicitudDeVisita(d));
  } on PostgrestException catch (e) {
    if (e.message.contains('sin_permiso')) {
      throw const GuardadoFallido('Tu rol no puede cobrar visitas.');
    }
    rethrow;
  }
  // Ingresos, si está abierto; Entradas y los demás teléfonos se enteran
  // solos por la actualización en vivo.
  unawaited(IngresosController.refreshIngresosGlobally());
}

Map<String, dynamic> _solicitudDeVisita(DatosVisita visita) => {
      'p_operacion': visita.operacion,
      'p_nombre': visita.nombre,
      'p_monto': visita.monto,
      'p_metodo_pago': visita.metodoPago,
      'p_referencia': visita.referencia,
    };

DatosVisita _visitaDeSolicitud(Map<String, dynamic> solicitud) => (
      operacion: solicitud['p_operacion'] as String,
      nombre: solicitud['p_nombre'] as String?,
      monto: (solicitud['p_monto'] as num).toDouble(),
      metodoPago: solicitud['p_metodo_pago'] as String,
      referencia: solicitud['p_referencia'] as String?,
    );

/// Cobrar el día a quien viene a probar, sin registrarlo como cliente.
class CobrarVisitaController extends GetxController with ReferenciaDePago {
  CobrarVisitaController({
    this.precioDia,
    RegistrarVisita? registrar,
    CarritoGuardado? almacen,
  })  : _registrar = registrar ?? registrarVisitaEnSupabase,
        _almacen = almacen ??
            (registrar == null ? CarritoGuardado.deSesionActual() : null),
        _requiereAlmacen = registrar == null;

  final double? precioDia;
  final RegistrarVisita _registrar;
  final CarritoGuardado? _almacen;
  final bool _requiereAlmacen;
  final pendiente = Rxn<DatosVisita>();
  final revisando = false.obs;
  final errorAlRevisar = false.obs;

  @override
  void onInit() {
    super.onInit();
    if (_almacen != null) unawaited(revisarPendiente());
  }

  Future<void> revisarPendiente() async {
    final almacen = _almacen;
    if (almacen == null || revisando.value) return;
    revisando.value = true;
    try {
      final solicitud = await almacen.leerVisitaPendiente();
      if (isClosed) return;
      pendiente.value =
          solicitud == null ? null : _visitaDeSolicitud(solicitud);
      errorAlRevisar.value = false;
    } catch (e) {
      AppLogger.error('CobrarVisita', 'No se pudo recuperar el cobro', e);
      if (!isClosed) errorAlRevisar.value = true;
    } finally {
      if (!isClosed) revisando.value = false;
    }
  }

  final nombreCtrl = TextEditingController();
  late final montoCtrl = TextEditingController(
    text: precioDia == null || precioDia! <= 0 ? '' : _formatear(precioDia!),
  );

  final metodoPago = 'efectivo'.obs;
  final guardando = false.obs;
  final error = RxnString();

  bool get usaReferenciaPago => metodosConReferencia.contains(metodoPago.value);

  static String _formatear(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2);

  double? get monto => double.tryParse(montoCtrl.text.trim());

  void setMetodoPago(String metodo) {
    if (guardando.value || pendiente.value != null) return;
    metodoPago.value = metodo;
    limpiarReferencia();
  }

  /// Devuelve el monto cobrado si salió bien (para el aviso), o null.
  Future<double?> cobrar() async {
    if (isClosed ||
        guardando.value ||
        revisando.value ||
        errorAlRevisar.value) {
      return null;
    }
    error.value = null;
    final almacen = _almacen;
    if (almacen == null && _requiereAlmacen) {
      error.value = 'No se pudo abrir la caja. Vuelve a iniciar sesión.';
      return null;
    }

    final anterior = pendiente.value;
    final m = anterior?.monto ?? monto;
    if (m == null || !m.isFinite || m <= 0) {
      error.value = 'Escribe el monto de la visita';
      return null;
    }

    guardando.value = true;
    try {
      final nombre = nombreCtrl.text.trim();
      final candidata = anterior ??
          (
            operacion: const Uuid().v4(),
            nombre: nombre.isEmpty ? null : nombre,
            monto: m,
            metodoPago: metodoPago.value,
            referencia: usaReferenciaPago ? referenciaParaGuardar : null,
          );
      final solicitud = almacen == null
          ? candidata
          : _visitaDeSolicitud(
              await almacen.reservarVisita(_solicitudDeVisita(candidata)));
      if (isClosed) return null;
      pendiente.value = solicitud;
      final hecho = await EsperaGlobal.to.guardar(
        () async {
          await _registrar(solicitud);
          return true;
        },
        queHace: 'cobrar la visita',
        generico:
            'No se pudo confirmar la visita. Puedes reintentar el mismo cobro.',
      );
      if (hecho == null || isClosed) return null;
      await almacen?.resolverVisita(solicitud.operacion);
      if (isClosed) return null;
      pendiente.value = null;
      return solicitud.monto;
    } catch (e) {
      AppLogger.error('CobrarVisita', 'No se pudo confirmar la visita', e);
      if (!isClosed) {
        error.value = 'No se pudo confirmar la visita. Intenta de nuevo.';
      }
      return null;
    } finally {
      if (!isClosed) guardando.value = false;
    }
  }

  @override
  void onClose() {
    nombreCtrl.dispose();
    montoCtrl.dispose();
    super.onClose();
  }
}

class CobrarVisitaView extends GetView<CobrarVisitaController> {
  const CobrarVisitaView({super.key});

  Future<void> _cobrar(BuildContext context) async {
    FocusScope.of(context).unfocus();
    final cobrada = await controller.cobrar();
    if (cobrada != null && context.mounted) Get.back(result: cobrada);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colores;
    return Obx(() {
      final guardando = controller.guardando.value;
      final pendiente = controller.pendiente.value;
      final revisando = controller.revisando.value;
      final errorAlRevisar = controller.errorAlRevisar.value;
      return PopScope(
        canPop: !guardando,
        child: ScaffoldAdaptable(
          anchoMaximo: 760,
          backgroundColor: c.backgroundColor,
          appBar: GymAppBar(
            title: 'Cobrar visita',
            leading: IconButton(
              icon: const Icon(Icons.close),
              tooltip: 'Cerrar',
              onPressed: guardando ? null : () => Get.back(),
            ),
          ),
          body: SafeArea(
            bottom: false,
            child: revisando
                ? const Center(child: CircularProgressIndicator())
                : errorAlRevisar || pendiente != null
                    ? _estadoDeRecuperacion(context, pendiente)
                    : ListView(
                        keyboardDismissBehavior:
                            ScrollViewKeyboardDismissBehavior.onDrag,
                        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                        children: [
                          const TituloSeccion(
                            'Visita de un día',
                            detalle: 'No se registra como cliente.',
                          ),
                          TextField(
                            controller: controller.nombreCtrl,
                            enabled: !guardando,
                            textCapitalization: TextCapitalization.words,
                            textInputAction: TextInputAction.next,
                            style: TextStyle(color: c.textPrimary),
                            decoration: const InputDecoration(
                              labelText: 'Nombre (opcional)',
                              prefixIcon: Icon(Icons.person_outline),
                            ),
                          ),
                          const SizedBox(height: 14),
                          TextField(
                            key: const Key('monto_visita'),
                            controller: controller.montoCtrl,
                            enabled: !guardando,
                            keyboardType: const TextInputType.numberWithOptions(
                                decimal: true),
                            inputFormatters: [
                              FilteringTextInputFormatter.allow(
                                  RegExp(r'^\d+\.?\d{0,2}')),
                            ],
                            style:
                                TextStyle(color: c.textPrimary, fontSize: 18),
                            decoration: InputDecoration(
                              labelText: 'Monto *',
                              prefixIcon: Center(
                                widthFactor: 1,
                                heightFactor: 1,
                                child: Text('\$',
                                    style: TextStyle(
                                        color: c.titleColor, fontSize: 18)),
                              ),
                              helperText: controller.precioDia == null ||
                                      controller.precioDia! <= 0
                                  ? 'Escribe cuánto cobrarás por esta visita.'
                                  : 'Se usa el precio por día. Puedes cambiarlo para esta visita.',
                              helperMaxLines: 6,
                            ),
                          ),
                          const SizedBox(height: 20),
                          Text('Método de pago',
                              style: TextStyle(
                                  color: c.textSecondary, fontSize: 14)),
                          const SizedBox(height: 10),
                          // En tableta y escritorio, las fichas grandes de Vender y
                          // Abonar.
                          SelectorMetodoPago(
                            grande: PlataformaApp.pantallaGrande,
                            metodos: metodosDePago,
                            elegido: controller.metodoPago.value,
                            onElegir:
                                guardando ? (_) {} : controller.setMetodoPago,
                          ),
                          if (controller.usaReferenciaPago) ...[
                            const SizedBox(height: 16),
                            CampoReferenciaPago(controlador: controller),
                          ],
                          if (controller.error.value != null) ...[
                            const SizedBox(height: 16),
                            Row(
                              children: [
                                const Icon(Icons.error_outline,
                                    color: AppColors.error, size: 20),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(controller.error.value!,
                                      style: const TextStyle(
                                          color: AppColors.error)),
                                ),
                              ],
                            ),
                          ],
                        ],
                      ),
          ),
          bottomNavigationBar: revisando
              ? null
              : PieDeFormulario(
                  alCancelar: guardando ? null : () => Get.back(),
                  child: BotonGuardar(
                    texto: errorAlRevisar
                        ? 'Revisar de nuevo'
                        : pendiente == null
                            ? 'Cobrar visita'
                            : 'Confirmar visita pendiente',
                    icono: Icons.confirmation_number_outlined,
                    guardando: guardando,
                    onPressed: errorAlRevisar
                        ? controller.revisarPendiente
                        : () => _cobrar(context),
                  ),
                ),
        ),
      );
    });
  }

  Widget _estadoDeRecuperacion(BuildContext context, DatosVisita? visita) {
    final error = controller.error.value;
    return CentradoDesplazable(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TituloSeccion(
            visita == null
                ? 'No se pudo revisar el cobro pendiente'
                : 'Visita pendiente de confirmación',
            detalle: visita == null
                ? 'Revisa el cobro antes de registrar una visita nueva.'
                : '${dinero(visita.monto)} · ${nombreMetodoDePago(visita.metodoPago)}',
          ),
          if (visita != null)
            const Text(
                'Se recuperará el recibo o se guardará la visita con los mismos datos.'),
          if (error != null) ...[
            const SizedBox(height: 16),
            Text(error, style: TextStyle(color: context.colores.textPrimary)),
          ],
        ],
      ),
    );
  }
}
