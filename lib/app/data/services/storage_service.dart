import 'package:get/get.dart';
import 'package:gymads/app/core/utils/app_logger.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../core/permissions/permissions.dart';
import '../config/supabase_config.dart';
import 'tenant_context_service.dart';

/// Servicio centralizado para acceder a objetos de Supabase Storage con
/// **buckets privados + URLs firmadas**.
///
/// Reglas de diseño:
/// - El valor que la app guarda en la BD (p. ej. `user.photoUrl`) puede ser:
///     • una URL pública antigua  (`.../object/public/{bucket}/{path}`)
///     • una URL firmada          (`.../object/sign/{bucket}/{path}?token=`)
///     • o un path crudo          (`users/xxx.jpg`)
///   [signedUrl] extrae el path del objeto de cualquiera de esos formatos,
///   así **no hace falta migrar los datos existentes**.
/// - Las URLs firmadas se cachean por cuenta, sucursal y ruta (con margen antes de
///   expirar) para no llamar a `createSignedUrl` en cada rebuild.
/// - [stableKey] identifica el objeto dentro del ámbito de la cuenta: úsalo como `cacheKey` en
///   `cached_network_image` para que la rotación de la URL firmada NO
///   invalide el caché de disco/memoria de la imagen.
class StorageService {
  StorageService._();
  static final StorageService instance = StorageService._();

  SupabaseClient get _client => Supabase.instance.client;

  /// Vigencia de la URL firmada.
  static const Duration _ttl = Duration(hours: 2);

  /// Margen para refrescar antes de que expire (evita usar una URL casi vencida).
  static const Duration _refreshMargin = Duration(minutes: 10);

  final Map<String, _SignedEntry> _cache = {};

  /// Clave estable para la foto dentro del ámbito de la sesión actual.
  String? stableKey(String? stored, {String? bucket}) {
    final parsed = _parse(stored, bucket ?? SupabaseConfig.bucketName);
    return parsed == null ? null : _claveCache(parsed);
  }

  String? _claveCache(({String bucket, String path}) objeto) {
    final ruta = '${objeto.bucket}/${objeto.path}';
    if (!Get.isRegistered<TenantContextService>()) return ruta;

    final tenant = TenantContextService.to;
    if (!tenant.can(Permission.gestionarClientes)) return null;
    return '${tenant.userId}/${tenant.currentGymId}/${tenant.currentBranchId}/$ruta';
  }

  /// Devuelve una URL firmada válida para [stored], cacheada en memoria.
  /// Retorna null si no se puede resolver el path o falla la firma.
  Future<String?> signedUrl(
    String? stored, {
    String? bucket,
    Duration ttl = _ttl,
  }) async {
    final parsed = _parse(stored, bucket ?? SupabaseConfig.bucketName);
    if (parsed == null) {
      // Distinto de un fallo de firma: aquí el valor guardado no apunta a
      // ningún objeto reconocible.
      if (stored != null && stored.isNotEmpty) {
        AppLogger.warning('StorageService', 'No se reconoce la ruta guardada');
      }
      return null;
    }

    final key = _claveCache(parsed);
    if (key == null) return null;
    final now = DateTime.now();
    final cached = _cache[key];
    if (cached != null &&
        cached.expiresAt.subtract(_refreshMargin).isAfter(now)) {
      return cached.url;
    }

    try {
      final url = await _client.storage
          .from(parsed.bucket)
          .createSignedUrl(parsed.path, ttl.inSeconds);
      if (_claveCache(parsed) != key) return null;
      _cache[key] = _SignedEntry(url, now.add(ttl));
      return url;
    } catch (e) {
      AppLogger.error('StorageService', 'No se pudo firmar la foto', e);
      return null;
    }
  }

  /// `{bucket, path}` del objeto al que apunta [stored] (URL pública, firmada o
  /// path crudo), o null si no apunta a ninguno.
  ({String bucket, String path})? objeto(String? stored, {String? bucket}) =>
      _parse(stored, bucket ?? SupabaseConfig.bucketName);

  /// Invalida la URL firmada cacheada de [stored] (p. ej. tras re-subir la foto).
  void invalidate(String? stored, {String? bucket}) {
    final k = stableKey(stored, bucket: bucket);
    if (k != null) _cache.remove(k);
  }

  /// Extrae `{bucket, path}` de una URL pública/firmada/autenticada o un path crudo.
  ({String bucket, String path})? _parse(String? stored, String defaultBucket) {
    if (stored == null || stored.isEmpty) return null;

    const markers = [
      '/object/public/',
      '/object/sign/',
      '/object/authenticated/',
    ];
    for (final marker in markers) {
      final idx = stored.indexOf(marker);
      if (idx == -1) continue;
      var rest = stored.substring(idx + marker.length);
      final q = rest.indexOf('?'); // quitar query (?token=...)
      if (q != -1) rest = rest.substring(0, q);
      final slash = rest.indexOf('/');
      if (slash <= 0 || slash >= rest.length - 1) return null;
      return (
        bucket: rest.substring(0, slash),
        path: rest.substring(slash + 1)
      );
    }

    // No es una URL de storage → asumir que ya es un path dentro del bucket por defecto.
    if (stored.startsWith('http')) return null; // URL externa desconocida
    return (bucket: defaultBucket, path: stored);
  }
}

class _SignedEntry {
  final String url;
  final DateTime expiresAt;
  const _SignedEntry(this.url, this.expiresAt);
}
