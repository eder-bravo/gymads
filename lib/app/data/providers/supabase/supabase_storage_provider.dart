import 'dart:io';

import 'package:gymads/app/core/utils/app_logger.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../../../core/services/image_compression_service.dart';
import '../../config/supabase_config.dart';
import '../../services/supabase_service.dart';
import '../../services/tenant_query_helper.dart';

class SupabaseStorageProvider {
  /// Sube una foto nueva y devuelve su ruta dentro del bucket privado.
  Future<String?> uploadUserPhoto(File photoFile) async {
    final gymId = TenantQueryHelper.gymIdOrNull;
    final branchId = TenantQueryHelper.branchIdOrNull;
    if (gymId == null || branchId == null) return null;

    try {
      final bytes = await ImageCompressionService.compressBytes(
        imageBytes: await photoFile.readAsBytes(),
      );
      final path = 'users/$gymId/$branchId/${const Uuid().v4()}.jpg';
      await SupabaseService.client.storage
          .from(SupabaseConfig.bucketName)
          .uploadBinary(
            path,
            bytes,
            fileOptions: const FileOptions(contentType: 'image/jpeg'),
          );
      return path;
    } catch (e) {
      AppLogger.error('SupabaseStorageProvider', 'No se pudo subir la foto', e);
      return null;
    }
  }
}
