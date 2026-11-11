import 'dart:io';
import 'package:gymads/app/core/utils/app_logger.dart';
import 'supabase/supabase_storage_provider.dart';

/// Proveedor abstracto para operaciones de almacenamiento
///
/// Esta clase actúa como intermediario entre el repositorio y el servicio específico,
/// permitiendo cambiar fácilmente la implementación (Supabase, Firebase, etc.)
class StorageProvider {
  final SupabaseStorageProvider _provider = SupabaseStorageProvider();

  /// Sube una foto y devuelve la ruta privada o null si hubo error.
  Future<String?> uploadUserPhoto(File photoFile) async {
    try {
      AppLogger.info('StorageProvider',
          'Iniciando proceso de subida de foto desde StorageProvider');

      return await _provider.uploadUserPhoto(photoFile);
    } catch (e) {
      AppLogger.error(
          'StorageProvider', 'Error en StorageProvider.uploadUserPhoto', e);
      return null;
    }
  }
}
