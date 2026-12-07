import 'dart:io';
import 'package:gymads/app/core/utils/app_logger.dart';
import 'supabase/supabase_storage_provider.dart';

/// Proveedor abstracto para operaciones de almacenamiento
///
/// Esta clase actúa como intermediario entre el repositorio y el servicio específico,
/// permitiendo cambiar fácilmente la implementación (Supabase, Firebase, etc.)
class StorageProvider {
  final SupabaseStorageProvider _provider = SupabaseStorageProvider();

  /// Sube una foto y devuelve su ruta privada.
  Future<String> uploadUserPhoto(File photoFile) {
    AppLogger.info('StorageProvider', 'Subiendo foto de cliente');
    return _provider.uploadUserPhoto(photoFile);
  }
}
