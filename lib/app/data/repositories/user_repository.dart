import 'dart:async';
import 'dart:io';
import 'package:gymads/app/core/utils/app_logger.dart';
import 'package:gymads/app/core/utils/fallo_al_guardar.dart';
import 'package:gymads/app/data/services/supabase_service.dart';
import 'package:gymads/app/data/services/tenant_query_helper.dart';
import 'package:gymads/app/data/models/user_model.dart';
import 'package:gymads/app/data/providers/api_provider.dart';
import 'package:gymads/app/data/providers/storage_provider.dart';

/// Repositorio para la gestión de usuarios
/// Esta clase implementa la lógica de negocio relacionada con usuarios
/// y utiliza un ApiProvider para acceder a los datos
class UserRepository {
  final ApiProvider _apiProvider;
  final StorageProvider _storageProvider = StorageProvider();

  UserRepository(this._apiProvider);

  /// Obtiene un usuario por su ID
  Future<UserModel?> getUserById(String id) async {
    try {
      final response = await _apiProvider.get(id);
      if (response['error'] || response['data'] == null) {
        AppLogger.error('UserRepository', 'Fallo al obtener usuario por ID');
        return null;
      }

      return UserModel.fromJson(response['data']);
    } catch (e) {
      AppLogger.error('UserRepository', 'Fallo al obtener usuario', e);
      return null;
    }
  }

  /// El cliente con la tarjeta [rfidUid], o null si ninguno la tiene.
  ///
  /// Si no se pudo preguntar (sin internet, el servidor no contestó) lanza
  /// [ErrorAlBuscarTarjeta]: antes devolvía null igual que "no existe", y el
  /// aviso decía "Tarjeta no registrada" a un cliente que sí lo estaba.
  Future<UserModel?> getUserByRfid(String rfidUid) async {
    // Verificar si el provider es SupabaseApiProvider para usar el método específico
    final Map<String, dynamic> response;

    if (_apiProvider.runtimeType.toString().contains('SupabaseApiProvider')) {
      final supabaseProvider = _apiProvider as dynamic;
      response = await supabaseProvider.getUserByRfid(rfidUid);
    } else {
      // Fallback para otros providers: buscar en toda la lista
      response = await _apiProvider.getAll();

      if (response['error'] == true || response['data'] is! List) {
        AppLogger.error('UserRepository', 'Respuesta inválida al buscar por RFID');
        throw const ErrorAlBuscarTarjeta();
      }

      // Buscar el usuario que coincida con el rfid_card
      for (final item in response['data'] as List) {
        if (item is Map<String, dynamic> && item['rfid_card'] == rfidUid) {
          return UserModel.fromJson(item);
        }
      }
      return null;
    }

    // Procesar respuesta del método específico
    if (response['error'] == true) {
      AppLogger.error('UserRepository', 'Fallo al buscar usuario por RFID');
      throw const ErrorAlBuscarTarjeta();
    }

    final userData = response['data'];
    if (userData == null) return null;
    if (userData is Map<String, dynamic>) {
      return UserModel.fromJson(userData);
    }

    AppLogger.error('UserRepository', 'Formato de datos inesperado al buscar por RFID');
    throw const ErrorAlBuscarTarjeta();
  }

  /// Obtiene un usuario por su número de usuario (userNumber)
  Future<UserModel?> getUserByNumber(String userNumber) async {
    try {
      // Verificar si el provider es SupabaseApiProvider para usar el método específico
      Map<String, dynamic> response;
      
      if (_apiProvider.runtimeType.toString().contains('SupabaseApiProvider')) {
        final supabaseProvider = _apiProvider as dynamic;
        response = await supabaseProvider.getUserByNumber(userNumber);
      } else {
        // Fallback para otros providers: buscar en toda la lista
        response = await _apiProvider.getAll();

        if (response['error'] == true || response['data'] == null) {
          AppLogger.error('UserRepository', 'Respuesta inválida al buscar por número');
          return null;
        }

        final data = response['data'];
        if (data is! List) {
          AppLogger.error('UserRepository', 'Formato de datos inesperado al buscar por número');
          return null;
        }

        // Buscar el usuario que coincida con el userNumber
        for (var item in data) {
          if (item is Map<String, dynamic> && item['user_number'] == userNumber) {
            return UserModel.fromJson(item);
          }
        }

        return null;
      }

      // Procesar respuesta del método específico
      if (response['error'] == true) {
        AppLogger.error('UserRepository', 'Fallo al buscar usuario por número');
        return null;
      }

      if (response['data'] == null) {
        return null;
      }

      final userData = response['data'];
      if (userData is Map<String, dynamic>) {
        return UserModel.fromJson(userData);
      }

      AppLogger.error('UserRepository', 'Formato de datos inesperado al buscar por número');
      return null;
    } catch (e) {
      AppLogger.error('UserRepository', 'Fallo al buscar usuario por número', e);
      return null;
    }
  }

  /// Obtiene todos los usuarios de la sucursal actual
  Future<List<UserModel>> getAllUsers() async {
    try {
      final response = await _apiProvider.getAll();

      if (response['error'] || response['data'] == null) {
        AppLogger.error('UserRepository', 'Fallo al obtener la lista de usuarios');
        return [];
      }

      final data = response['data'];
      if (data is! List) {
        AppLogger.error('UserRepository', 'Formato de datos inesperado en la lista de usuarios');
        return [];
      }

      final List<UserModel> users = [];

      for (var item in data) {
        if (item is Map<String, dynamic>) {
          try {
            users.add(UserModel.fromJson(item));
          } catch (e) {
            AppLogger.error('UserRepository', 'Fallo al procesar un usuario de la lista', e);
          }
        }
      }

      return users;
    } catch (e) {
      AppLogger.error('UserRepository', 'Fallo al obtener la lista de usuarios', e);
      return [];
    }
  }

  /// Crea un cliente y lo devuelve guardado (con su id y la URL de su foto).
  /// Si no se puede, lanza una excepción con el motivo ([GuardadoFallido],
  /// [NumeroDeClienteEnUso], o el error de conexión / [TimeoutException]).
  ///
  /// - La foto es obligatoria si se tomó: si no se puede subir, el cliente NO
  ///   se crea (antes se creaba sin foto, en silencio).
  /// - Idempotente: si un intento anterior sí se guardó pero la respuesta no
  ///   llegó (mala señal) y se vuelve a intentar, el número de cliente ya
  ///   existe con ese mismo cliente: se devuelve ese en vez de fallar.
  Future<UserModel> crearCliente(UserModel user, {File? photoFile}) async {
    if (photoFile != null) {
      user = user.copyWith(photoUrl: await _subirFoto(photoFile));
    }

    try {
      final fila = await SupabaseService.client
          .from('users')
          .insert(TenantQueryHelper.withTenant(user.toJson()))
          .select('id')
          .single()
          .timeout(limiteAlGuardar);
      await _limpiarCaptura(photoFile);
      // Con su foto ya subida: quien lo recibe (Abonar) la muestra.
      return user.copyWith(id: fila['id'] as String);
    } catch (e) {
      final indice = restriccionUnicaViolada(e);
      if (indice == 'idx_users_branch_rfid_card') {
        throw const GuardadoFallido('Esa tarjeta ya es de otro cliente.');
      }
      if (indice == 'idx_users_branch_user_number') {
        final existente = await _clientePorNumero(user.userNumber);
        if (existente != null && esElMismoAlta(existente, user)) {
          await _limpiarCaptura(photoFile);
          return existente;
        }
        throw const NumeroDeClienteEnUso();
      }
      rethrow;
    }
  }

  /// Compatibilidad: como [crearCliente], pero null si falla.
  Future<String?> addUser(UserModel user, {File? photoFile}) async {
    try {
      return (await crearCliente(user, photoFile: photoFile)).id;
    } catch (e) {
      AppLogger.error('UserRepository', 'Fallo al crear el usuario', e);
      return null;
    }
  }

  /// Sube la foto de un cliente. Si no se puede, lanza [GuardadoFallido]: sin
  /// foto no se guarda nada.
  Future<String> _subirFoto(File foto) async {
    if (!await foto.exists()) {
      throw const GuardadoFallido(
          'La foto ya no está disponible. Vuelve a tomarla.');
    }
    String? url;
    try {
      url = await _storageProvider
          .uploadUserPhoto(foto)
          .timeout(limiteAlGuardar);
    } on TimeoutException {
      url = null;
    }
    if (url == null) {
      throw const GuardadoFallido(
          'No se pudo guardar la foto. Revisa tu conexión e intenta de nuevo.');
    }
    return url;
  }

  /// Conserva la captura para un reintento hasta que se confirme el guardado.
  /// La BD se encarga de retirar cualquier archivo subido que quede sin usar.
  Future<void> _limpiarCaptura(File? foto) async {
    if (foto == null) return;
    try {
      if (await foto.exists()) await foto.delete();
    } catch (_) {
      AppLogger.warning('UserRepository', 'No se pudo limpiar la captura local');
    }
  }

  Future<UserModel?> _clientePorNumero(String numero) async {
    try {
      var consulta = SupabaseService.client
          .from('users')
          .select()
          .eq('user_number', numero);
      final branchId = TenantQueryHelper.branchIdOrNull;
      if (branchId != null) consulta = consulta.eq('branch_id', branchId);
      final fila = await consulta.maybeSingle().timeout(limiteAlGuardar);
      return fila == null ? null : UserModel.fromJson(fila);
    } catch (_) {
      return null;
    }
  }

  /// Añade un nuevo usuario (versión original que devuelve bool para compatibilidad)
  Future<bool> addUserLegacy(UserModel user, {File? photoFile}) async {
    final userId = await addUser(user, photoFile: photoFile);
    return userId != null;
  }

  /// Agrega un usuario con ID específico
  Future<bool> addUserWithId(String id, UserModel user) async {
    try {
      final response = await _apiProvider.addDocument(id, user.toJson());
      return !response['error'];
    } catch (e) {
      AppLogger.error('UserRepository', 'Fallo al agregar usuario con ID específico', e);
      return false;
    }
  }

  /// Actualiza un cliente. Si no se puede, lanza una excepción con el motivo
  /// ([GuardadoFallido], o el error de conexión / [TimeoutException]).
  ///
  /// La foto solo se toca si se manda una nueva, y es obligatoria: si no se
  /// puede subir, no se guarda nada (antes se guardaba el resto con la foto
  /// vieja). Las ediciones sin captura conservan la foto vigente aunque el
  /// modelo se haya cargado antes de que otro dispositivo la reemplazara.
  Future<void> actualizarCliente(String id, UserModel user,
      {File? photoFile}) async {
    // Una edición de ficha puede venir de antes del último abono.
    final payload = user.toJson()
      ..remove('expiration_date')
      ..remove('last_payment_date')
      ..remove('is_active');
    if (photoFile == null) {
      payload.remove('photo_url');
    } else {
      payload['photo_url'] = await _subirFoto(photoFile);
    }

    final List<dynamic> filas;
    try {
      filas = await SupabaseService.client
          .from('users')
          .update(payload)
          .eq('id', id)
          .select('id')
          .timeout(limiteAlGuardar);
    } catch (e) {
      if (restriccionUnicaViolada(e) == 'idx_users_branch_rfid_card') {
        throw const GuardadoFallido('Esa tarjeta ya es de otro cliente.');
      }
      rethrow;
    }
    if (filas.isEmpty) {
      throw const GuardadoFallido('No se pudo guardar el cliente.');
    }

    await _limpiarCaptura(photoFile);
  }

  /// Compatibilidad (Abonar, check-in): como [actualizarCliente], pero
  /// devuelve false si falla.
  Future<bool> updateUser(String id, UserModel user, {File? photoFile}) async {
    try {
      await actualizarCliente(id, user, photoFile: photoFile);
      return true;
    } catch (e) {
      AppLogger.error('UserRepository', 'Fallo al actualizar el usuario', e);
      return false;
    }
  }

  /// Elimina un usuario por su ID
  Future<bool> deleteUser(String id) async {
    try {
      final response = await _apiProvider.delete(id);

      if (response['error']) {
        AppLogger.error('UserRepository', 'Fallo al eliminar el usuario');
        return false;
      }

      return true;
    } catch (e) {
      AppLogger.error('UserRepository', 'Fallo al eliminar el usuario', e);
      // Sale tal cual: quien borra necesita saber si fue la conexión.
      rethrow;
    }
  }
}

/// El número de cliente ya lo tiene OTRO cliente (no es un reintento del
/// mismo alta). Quien llama genera otro número y vuelve a intentar.
class NumeroDeClienteEnUso implements Exception {
  const NumeroDeClienteEnUso();
}

/// Si [existente] (el que ya tiene ese número) es el mismo alta que [nuevo]:
/// un intento anterior que sí se guardó aunque la respuesta no llegó.
bool esElMismoAlta(UserModel existente, UserModel nuevo) {
  String limpio(String? t) => (t ?? '').trim().toLowerCase();
  return limpio(existente.name) == limpio(nuevo.name) &&
      limpio(existente.phone) == limpio(nuevo.phone);
}

/// No se pudo saber de quién es una tarjeta (sin internet, o el servidor no
/// contestó). No es lo mismo que una tarjeta sin registrar.
class ErrorAlBuscarTarjeta implements Exception {
  const ErrorAlBuscarTarjeta();

  @override
  String toString() => 'No se pudo buscar la tarjeta';
}
