import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:gymads/app/data/services/access_log_service.dart';
import 'package:gymads/app/data/services/tenant_context_service.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _GimnasioDePrueba extends GetxService implements TenantContextService {
  @override
  String get currentGymId => 'gimnasio';

  @override
  String get currentBranchId => 'sucursal';

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

http.Response _json(Object body, [int status = 200]) => http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json'},
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late http.Response Function(http.Request) responder;
  final cuando = DateTime(2026, 11, 17, 10);
  final entrada = {
    'access_type': 'entrada',
    'access_time': cuando.toIso8601String()
  };

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    Get.put<TenantContextService>(_GimnasioDePrueba());
    await Supabase.initialize(
      url: 'https://test.supabase.co',
      publishableKey: 'test-key',
      debug: false,
      authOptions: const FlutterAuthClientOptions(
        localStorage: EmptyLocalStorage(),
        detectSessionInUri: false,
        autoRefreshToken: false,
      ),
      httpClient: MockClient((request) async {
        expect(request.url.path, '/rest/v1/access_logs');
        final response = responder(request);
        return http.Response.bytes(
          response.bodyBytes,
          response.statusCode,
          headers: response.headers,
          request: request,
        );
      }),
    );
  });

  tearDownAll(() async {
    await Supabase.instance.dispose();
    Get.reset();
  });

  Future<String?> registrar() => AccessLogService.registerAccess(
        userId: 'cliente',
        userName: 'Cliente de prueba',
        userNumber: '01',
        method: 'rfid_background',
        staffUser: 'Recepción',
        cuando: cuando,
      );

  test('una entrada confirmada devuelve el tipo de acceso', () async {
    responder = (request) {
      if (request.method == 'GET') return _json([]);
      expect(request.method, 'POST');
      expect(jsonDecode(request.body), containsPair('access_type', 'entrada'));
      return _json([entrada], 201);
    };

    expect(await registrar(), 'entrada');
  });

  test('una entrada ya registrada no vuelve a escribir', () async {
    responder = (request) {
      expect(request.method, 'GET');
      return _json([entrada]);
    };

    expect(await registrar(), isNull);
  });

  test('un fallo al guardar se propaga al flujo RFID', () async {
    responder = (request) => request.method == 'GET'
        ? _json([])
        : _json({'message': 'Fallo de escritura', 'code': 'XX000'}, 500);

    await expectLater(
      registrar(),
      throwsA(
          isA<PostgrestException>().having((e) => e.code, 'código', 'XX000')),
    );
  });

  test(
      'un conflicto concurrente exige comprobar que la entrada quedó registrada',
      () async {
    var intentosDeEscritura = 0;
    responder = (request) {
      if (request.method == 'GET') {
        return _json(intentosDeEscritura == 0 ? [] : [entrada]);
      }
      intentosDeEscritura++;
      return _json({'message': 'Entrada duplicada', 'code': '23505'}, 409);
    };

    expect(await registrar(), isNull);
    expect(intentosDeEscritura, 1);
  });

  test('un conflicto sin registro confirmado sigue siendo un fallo', () async {
    responder = (request) => request.method == 'GET'
        ? _json([])
        : _json({'message': 'Conflicto de escritura', 'code': '23505'}, 409);

    await expectLater(registrar(), throwsA(isA<PostgrestException>()));
  });
}
