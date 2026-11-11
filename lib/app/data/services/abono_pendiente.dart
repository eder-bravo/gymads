import 'dart:convert';

import 'package:get/get.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'tenant_context_service.dart';

/// Conserva la solicitud original aunque la respuesta se pierda o se cierre la
/// pantalla. La clave separa gimnasios, sucursales, empleados y clientes.
class AbonoPendiente {
  AbonoPendiente._(this._clave);

  final String _clave;
  static Future<void> _escritura = Future<void>.value();

  static AbonoPendiente? deSesionActual(String clienteId) {
    if (!Get.isRegistered<TenantContextService>()) return null;
    final perfil = TenantContextService.to.staffProfile;
    if (perfil == null) return null;
    final ambito = [perfil.gymId, perfil.branchId, perfil.userId, clienteId];
    return AbonoPendiente._('abono_pendiente_${jsonEncode(ambito)}');
  }

  Future<Map<String, dynamic>?> leer() async {
    await _escritura;
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    return _leer(prefs);
  }

  Map<String, dynamic>? _leer(SharedPreferences prefs) {
    final texto = prefs.getString(_clave);
    return texto == null ? null : jsonDecode(texto) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> reservar(Map<String, dynamic> solicitud) {
    return _cambiar((prefs) async {
      final existente = _leer(prefs);
      if (existente != null) return existente;
      if (!await prefs.setString(_clave, jsonEncode(solicitud))) {
        throw StateError('No se pudo guardar el abono pendiente');
      }
      return solicitud;
    });
  }

  Future<void> quitar(Object? operacion) => _cambiar((prefs) async {
        if (_leer(prefs)?['p_operacion'] == operacion &&
            !await prefs.remove(_clave)) {
          throw StateError('No se pudo quitar el abono pendiente');
        }
      });

  Future<T> _cambiar<T>(Future<T> Function(SharedPreferences) tarea) {
    final resultado = _escritura.then((_) async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      return tarea(prefs);
    });
    _escritura = resultado.then<void>((_) {}, onError: (Object _) {});
    return resultado;
  }
}
