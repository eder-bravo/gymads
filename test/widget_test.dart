import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:gymads/app/modules/auth/controllers/auth_controller.dart';
import 'package:gymads/app/modules/auth/views/login_view.dart';
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'https://test.supabase.co',
      publishableKey: 'test-key',
      debug: false,
      authOptions: const FlutterAuthClientOptions(
        localStorage: EmptyLocalStorage(),
        detectSessionInUri: false,
        autoRefreshToken: false,
      ),
      httpClient:
          MockClient((_) => fail('El formulario vacío no consulta la API')),
    );
  });

  tearDown(Get.reset);
  tearDownAll(() => Supabase.instance.dispose());

  testWidgets('Inicio de sesión pide un correo al enviar el formulario vacío',
      (tester) async {
    Get.put(AuthController());
    await tester.binding.setSurfaceSize(const Size(390, 840));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(const GetMaterialApp(home: LoginView()));
    await tester.pumpAndSettle();

    final entrar = find.text('Entrar con correo');
    expect(entrar, findsOneWidget);
    await tester.tap(entrar);
    await tester.pumpAndSettle();

    expect(find.text('El correo es requerido'), findsOneWidget);
  });
}
