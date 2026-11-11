import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:get/get.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/utils/app_logger.dart';
import '../models/sale_model.dart';
import 'tenant_context_service.dart';

/// Borrador de productos y cobros pendientes de caja por gimnasio, sede y usuario.
class CarritoGuardado {
  CarritoGuardado({
    required String gymId,
    required String userId,
    String? branchId,
    Future<Directory> Function()? directorio,
  })  : _clave = 'pos_cart_${jsonEncode([gymId, branchId, userId])}',
        _directorio = directorio;

  final String _clave;
  final Future<Directory> Function()? _directorio;
  String get _claveCaja => '${_clave}_caja';
  static Future<void> _escrituras = Future<void>.value();

  static CarritoGuardado? deSesionActual() {
    if (!Get.isRegistered<TenantContextService>()) return null;
    final perfil = TenantContextService.to.staffProfileRx.value;
    if (perfil == null) return null;
    return CarritoGuardado(
      gymId: perfil.gymId,
      userId: perfil.userId,
      branchId: perfil.branchId,
      directorio: kIsWeb ? null : getApplicationSupportDirectory,
    );
  }

  Future<File> _archivo() async {
    final dir = await _directorio!();
    final nombre = sha256.convert(utf8.encode(_claveCaja));
    return File(p.join(dir.path, 'caja', '$nombre.json'));
  }

  Future<Map<String, dynamic>> _leerEstado() async {
    if (_directorio != null) {
      final archivo = await _archivo();
      if (await archivo.exists()) {
        return jsonDecode(await archivo.readAsString()) as Map<String, dynamic>;
      }
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    final estado = prefs.getString(_claveCaja);
    if (estado != null) return jsonDecode(estado) as Map<String, dynamic>;

    // Los carritos de versiones anteriores solo tenían un borrador.
    final anterior = prefs.getString(_clave);
    if (anterior == null) return {};
    try {
      return {'borrador': jsonDecode(anterior)};
    } on FormatException {
      return {};
    }
  }

  Future<void> _escribirEstado(Map<String, dynamic> estado) async {
    final texto = jsonEncode(estado);
    if (_directorio != null) {
      final archivo = await _archivo();
      await archivo.parent.create(recursive: true);
      final temporal = File('${archivo.path}.tmp');
      await temporal.writeAsString(texto, flush: true);
      await temporal.rename(archivo.path);
      return;
    }
    final prefs = await SharedPreferences.getInstance();
    if (!await prefs.setString(_claveCaja, texto)) {
      throw StateError('No se pudo guardar el estado de la caja');
    }
  }

  Future<Sale?> leerVentaPendiente() async {
    await _escrituras;
    return _ventaDe(await _leerEstado());
  }

  Sale? _ventaDe(Map<String, dynamic> estado) {
    final datos = estado['pendiente'];
    if (datos == null) return null;
    final venta = Sale.fromJson(datos as Map<String, dynamic>);
    if (venta.id == null || venta.id!.isEmpty || venta.items.isEmpty) {
      throw const FormatException('Venta pendiente inválida');
    }
    return venta;
  }

  /// Persiste los datos exactos antes de contactar al servidor.
  Future<Sale> reservarVenta(Sale venta) => _cambiar(() async {
        final estado = await _leerEstado();
        final anterior = _ventaDe(estado);
        if (anterior != null) return anterior;
        estado['pendiente'] = venta.toJson();
        await _escribirEstado(estado);
        return venta;
      });

  Future<void> resolverVenta(String id, {required bool cobrada}) =>
      _cambiar(() async {
        final estado = await _leerEstado();
        if (_ventaDe(estado)?.id != id) return;
        // El borrador y el intento se cierran en una sola escritura.
        estado.remove('pendiente');
        if (cobrada) estado.remove('borrador');
        await _escribirEstado(estado);
      });

  Future<Map<String, dynamic>?> leerVisitaPendiente() async {
    await _escrituras;
    return (await _leerEstado())['visita'] as Map<String, dynamic>?;
  }

  Future<Map<String, dynamic>> reservarVisita(Map<String, dynamic> visita) =>
      _cambiar(() async {
        final estado = await _leerEstado();
        final anterior = estado['visita'] as Map<String, dynamic>?;
        if (anterior != null) return anterior;
        estado['visita'] = visita;
        await _escribirEstado(estado);
        return visita;
      });

  Future<void> resolverVisita(String id) => _cambiar(() async {
        final estado = await _leerEstado();
        if ((estado['visita'] as Map<String, dynamic>?)?['p_operacion'] != id) {
          return;
        }
        estado.remove('visita');
        await _escribirEstado(estado);
      });

  Future<T> _cambiar<T>(Future<T> Function() tarea) {
    final resultado = _escrituras.then((_) => tarea());
    _escrituras = resultado.then<void>((_) {}, onError: (Object _) {});
    return resultado;
  }

  Future<({List<SaleItem> items, double descuento, double impuesto})?>
      leer() async {
    await _escrituras;
    try {
      final datos = (await _leerEstado())['borrador'] as Map<String, dynamic>?;
      if (datos == null) return null;
      final items = (datos['items'] as List)
          .map((item) => SaleItem.fromJson(item as Map<String, dynamic>))
          .toList();
      final descuento = (datos['descuento'] as num).toDouble();
      final impuesto = (datos['impuesto'] as num).toDouble();
      if (!descuento.isFinite ||
          descuento < 0 ||
          !impuesto.isFinite ||
          impuesto < 0 ||
          items.any((item) =>
              item.productId.isEmpty ||
              item.quantity <= 0 ||
              !item.unitPrice.isFinite ||
              item.unitPrice < 0)) {
        throw const FormatException('Carrito inválido');
      }
      return (
        items: items
            .map((item) => item.copyWith(quantity: item.quantity))
            .toList(),
        descuento: descuento,
        impuesto: impuesto,
      );
    } catch (e) {
      AppLogger.error('CarritoGuardado', 'No se pudo recuperar el carrito', e);
      return null;
    }
  }

  Future<void> guardar(
    List<SaleItem> items, {
    required double descuento,
    required double impuesto,
  }) {
    // Captura el borrador ahora: el controlador puede cerrarse o cambiar luego.
    final borrador = items.isEmpty
        ? null
        : {
            'items': items.map((item) => item.toJson()).toList(),
            'descuento': descuento,
            'impuesto': impuesto,
          };
    return _cambiar(() async {
      final estado = await _leerEstado();
      if (estado['pendiente'] != null) return;
      estado['borrador'] = borrador;
      await _escribirEstado(estado);
    }).catchError((Object e) {
      AppLogger.error('CarritoGuardado', 'No se pudo guardar el carrito', e);
    });
  }
}
