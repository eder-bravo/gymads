import 'dart:io';
import 'dart:typed_data';

import 'package:gymads/app/core/utils/app_logger.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../../../core/services/image_compression_service.dart';
import '../../../core/utils/fallo_al_guardar.dart';
import '../../config/supabase_config.dart';
import '../../services/supabase_service.dart';
import '../../services/tenant_query_helper.dart';

class SupabaseStorageProvider {
  /// Sube una foto nueva y devuelve su ruta dentro del bucket privado.
  Future<String> uploadUserPhoto(File photoFile) async {
    final gymId = TenantQueryHelper.gymIdOrNull;
    final branchId = TenantQueryHelper.branchIdOrNull;
    if (gymId == null || branchId == null) {
      throw const GuardadoFallido(
          'No pudimos identificar tu sucursal. Vuelve a iniciar sesión.');
    }

    final Uint8List bytes;
    try {
      bytes = await ImageCompressionService.prepararFotoDeCliente(photoFile);
    } catch (e) {
      AppLogger.error(
          'SupabaseStorageProvider', 'No se pudo preparar la foto', e);
      throw const GuardadoFallido(
          'No se pudo preparar la foto. Vuelve a tomarla e intenta guardarla.');
    }

    final path = 'users/$gymId/$branchId/${const Uuid().v4()}.jpg';
    try {
      await SupabaseService.client.storage
          .from(SupabaseConfig.bucketName)
          .uploadBinary(
            path,
            bytes,
            fileOptions: const FileOptions(contentType: 'image/jpeg'),
          );
      return path;
    } on StorageException catch (e) {
      AppLogger.error('SupabaseStorageProvider', 'No se pudo subir la foto', e);
      if (e.statusCode == '401' || e.statusCode == '403') {
        throw const GuardadoFallido(
            'Tu sesión no tiene acceso para guardar fotos en esta sucursal.');
      }
      throw const GuardadoFallido(
          'El servidor no pudo guardar la foto. Intenta de nuevo.');
    }
  }
}
