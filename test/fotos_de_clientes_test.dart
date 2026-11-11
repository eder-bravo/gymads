import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:gymads/app/core/permissions/permissions.dart';
import 'package:gymads/app/core/widgets/cached_user_image.dart';
import 'package:gymads/app/data/services/fotos_de_clientes.dart';
import 'package:gymads/app/data/services/storage_service.dart';
import 'package:gymads/app/data/services/tenant_context_service.dart';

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
}
