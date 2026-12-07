import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:gymads/app/core/utils/fallo_al_guardar.dart';
import 'package:gymads/app/core/permissions/permissions.dart';
import 'package:gymads/app/core/widgets/cached_user_image.dart';
import 'package:gymads/app/data/services/fotos_de_clientes.dart';
import 'package:gymads/app/data/services/storage_service.dart';
import 'package:gymads/app/data/services/tenant_context_service.dart';
import 'package:gymads/app/data/providers/supabase/supabase_storage_provider.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image/image.dart' as img;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _AmbitoFotos extends GetxService implements TenantContextService {
  @override
  String? userId = 'persona-a';
  @override
  String? currentGymId = 'gimnasio-a';
  @override
  String? currentBranchId = 'sucursal-a';
  bool gestionarClientes = true;

  @override
  bool can(Permission permiso) =>
      permiso == Permission.gestionarClientes && gestionarClientes;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  // El bucket de las fotos sale de .env; en las pruebas, el de siempre.
  setUpAll(() => dotenv.testLoad(fileInput: 'SUPABASE_BUCKET_NAME=users'));
  tearDown(Get.reset);

  testWidgets('con la foto ya descargada se dibuja al instante, sin carga',
      (tester) async {
    final fotos = Get.put(FotosDeClientes());
    fotos.registrar('users/cliente_1.jpg', File('/tmp/cliente_1.jpg'));

    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(
        body: CachedUserImage(imageUrl: 'users/cliente_1.jpg', size: 120),
      ),
    ));

    // Sin esperar a nada: ni círculo de carga ni iniciales.
    expect(find.byType(CircularProgressIndicator), findsNothing);
    final caja = tester.widget<Container>(find.descendant(
        of: find.byType(CachedUserImage), matching: find.byType(Container)));
    final imagen = (caja.decoration! as BoxDecoration).image!.image;
    expect(imagen, FotosDeClientes.proveedor(File('/tmp/cliente_1.jpg')));
  });

  test('una foto que no se ha descargado no se inventa', () {
    final fotos = Get.put(FotosDeClientes());
    expect(fotos.archivo('users/otra.jpg'), isNull);
    expect(fotos.archivo(null), isNull);
  });

  test('la misma foto con distinto formato de enlace es la misma', () {
    final fotos = Get.put(FotosDeClientes());
    fotos.registrar('users/c.jpg', File('/tmp/c.jpg'));
    expect(fotos.archivo('users/c.jpg')?.path, '/tmp/c.jpg');
  });

  test('la caché de fotos separa cuentas y sucursales', () {
    final ambito = _AmbitoFotos();
    Get.put<TenantContextService>(ambito);
    final storage = StorageService.instance;
    const ruta = 'users/c.jpg';
    final primeraClave = storage.stableKey(ruta);
    expect(primeraClave, isNotNull);
    ambito.userId = 'persona-b';
    final segundaClave = storage.stableKey(ruta);
    expect(segundaClave, isNot(primeraClave));
    ambito.currentBranchId = 'sucursal-b';
    expect(storage.stableKey(ruta), isNot(segundaClave));
    ambito.gestionarClientes = false;
    expect(storage.stableKey(ruta), isNull);
  });

  group('Subida de fotos', () {
    final proveedor = SupabaseStorageProvider();
    late Directory carpeta;
    late List<http.Request> peticiones;
    late int estado;

    setUpAll(() async {
      SharedPreferences.setMockInitialValues({});
      await Supabase.initialize(
        url: 'https://gymone.test',
        publishableKey: 'clave-publica-de-prueba',
        debug: false,
        authOptions: const FlutterAuthClientOptions(
          localStorage: EmptyLocalStorage(),
          detectSessionInUri: false,
          autoRefreshToken: false,
        ),
        httpClient: MockClient((request) async {
          peticiones.add(request);
          final respuesta = estado == 200
              ? {'Key': request.url.path}
              : {'message': 'Acceso rechazado', 'statusCode': estado};
          return http.Response(
            jsonEncode(respuesta),
            estado,
            headers: {'content-type': 'application/json'},
            request: request,
          );
        }),
      );
    });

    setUp(() async {
      Get.put<TenantContextService>(_AmbitoFotos());
      carpeta = await Directory.systemTemp.createTemp('gymone-foto-');
      peticiones = [];
      estado = 200;
    });
    tearDown(() => carpeta.delete(recursive: true));
    tearDownAll(() => Supabase.instance.dispose());

    Future<File> prepararFoto() => File('${carpeta.path}/foto.png')
        .writeAsBytes(img.encodePng(img.Image(width: 16, height: 16)));

    test('convierte la captura a JPEG y la sube a la sucursal', () async {
      final ruta = await proveedor.uploadUserPhoto(await prepararFoto());
      expect(ruta, startsWith('users/gimnasio-a/sucursal-a/'));
      expect(ruta, endsWith('.jpg'));
      final peticion = peticiones.single;
      expect(peticion.url.path, '/storage/v1/object/users/$ruta');
      expect(latin1.decode(peticion.bodyBytes).toLowerCase(),
          contains('content-type: image/jpeg'));
    });

    test('una captura ilegible pide tomar otra antes de enviar', () async {
      final archivo =
          await File('${carpeta.path}/foto.jpg').writeAsBytes([1, 2, 3]);
      await expectLater(
        proveedor.uploadUserPhoto(archivo),
        throwsA(isA<GuardadoFallido>()
            .having((e) => e.mensaje, 'mensaje', contains('Vuelve a tomarla'))),
      );
      expect(peticiones, isEmpty);
    });

    test('un rechazo de Storage conserva el diagnóstico de acceso', () async {
      estado = 403;
      final archivo = await prepararFoto();
      await expectLater(
        proveedor.uploadUserPhoto(archivo),
        throwsA(isA<GuardadoFallido>()
            .having((e) => e.mensaje, 'mensaje', contains('no tiene acceso'))),
      );
      expect(peticiones, hasLength(1));
    });
  });
}
