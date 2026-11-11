import '../models/ingreso_model.dart';
import 'package:gymads/app/core/utils/app_logger.dart';
import '../providers/ingreso_provider.dart';
import 'supabase_service.dart';

typedef ResultadoAbono = ({String estado, DateTime? vence, DateTime? pagado});

/// Servicio para gestionar la lógica de ingresos
class IngresoService {
  final IngresoProvider _ingresoProvider;

  IngresoService({required IngresoProvider ingresoProvider})
      : _ingresoProvider = ingresoProvider;

  /// Registra la vigencia y su ingreso en la misma operación del servidor.
  Future<ResultadoAbono> registrarAbono(Map<String, dynamic> solicitud,
      {String? pin}) async {
    final respuesta = await SupabaseService.client.rpc<Map<String, dynamic>>(
      'registrar_abono',
      params: {...solicitud, 'p_pin': pin},
    );
    final estado = respuesta['estado'] as String;
    if (!const {
      'ok', 'precios_cambiaron', 'cliente_no_disponible', 'pin_requerido',
      'pin_incorrecto', 'demasiados_intentos', 'sin_codigo',
    }.contains(estado)) {
      throw const FormatException('Respuesta de abono desconocida');
    }
    return (
      estado: estado,
      vence: estado == 'ok' ? DateTime.parse(respuesta['vence'] as String) : null,
      pagado:
          estado == 'ok' ? DateTime.parse(respuesta['pagado'] as String) : null,
    );
  }

  /// Calcula y registra el ingreso por registro de nuevo cliente
  Future<bool> registrarIngresoNuevoCliente({
    required String clienteId,
    required String clienteNombre,
    required String tipoMembresia,
    required double precioRegistro,
    required double precioMembresia,
    required String metodoPago,
    required String usuarioStaff,
    String? notas,
  }) async {
    try {
      double montoBase = precioRegistro + precioMembresia;
      double montoFinal = montoBase;

      final ingreso = IngresoModel(
        clienteId: clienteId,
        clienteNombre: clienteNombre,
        concepto: 'registro',
        tipoMembresia: tipoMembresia,
        montoBase: precioMembresia,
        cuotaRegistro: precioRegistro,
        descuento: 0.0,
        montoFinal: montoFinal,
        metodoPago: metodoPago,
        fecha: DateTime.now(),
        usuarioStaff: usuarioStaff,
        notas: notas,
      );

      final result = await _ingresoProvider.createIngreso(ingreso);
      return result;
    } catch (e) {
      AppLogger.error('IngresoService', 'Error al registrar ingreso nuevo cliente', e);
      return false;
    }
  }

  /// Obtiene estadísticas de ingresos
  Future<EstadisticasIngresos> getEstadisticas({
    DateTime? fechaInicio,
    DateTime? fechaFin,
  }) async {
    return await _ingresoProvider.getEstadisticas(
      fechaInicio: fechaInicio,
      fechaFin: fechaFin,
    );
  }

  /// Obtiene lista de ingresos con filtros
  Future<List<IngresoModel>> getIngresos({
    DateTime? fechaInicio,
    DateTime? fechaFin,
    String? concepto,
    String? metodoPago,
    int limit = 100,
  }) async {
    return await _ingresoProvider.getIngresos(
      fechaInicio: fechaInicio,
      fechaFin: fechaFin,
      concepto: concepto,
      metodoPago: metodoPago,
      limit: limit,
    );
  }

  /// Las ventas de productos del periodo (para "Productos vendidos").
  Future<List<IngresoModel>> getVentasDeProductos({
    DateTime? fechaInicio,
    DateTime? fechaFin,
  }) =>
      _ingresoProvider.getVentasDeProductos(
        fechaInicio: fechaInicio,
        fechaFin: fechaFin,
      );

  /// Obtiene datos para gráficas por período
  Future<Map<String, double>> getIngresosPorPeriodo({
    required DateTime fechaInicio,
    required DateTime fechaFin,
    required String agrupacion,
  }) async {
    return await _ingresoProvider.getIngresosPorPeriodo(
      fechaInicio: fechaInicio,
      fechaFin: fechaFin,
      agrupacion: agrupacion,
    );
  }

  /// Elimina un ingreso (solo para casos especiales de corrección)
  Future<bool> eliminarIngreso(String id) async {
    return await _ingresoProvider.deleteIngreso(id);
  }
}
