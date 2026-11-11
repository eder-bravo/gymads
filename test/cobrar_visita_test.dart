import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:gymads/app/core/utils/fallo_al_guardar.dart';
import 'package:gymads/app/core/widgets/espera_global.dart';
import 'package:gymads/app/data/models/ingreso_model.dart';
import 'package:gymads/app/data/services/carrito_guardado.dart';
import 'package:gymads/app/modules/abonar/views/cobrar_visita_view.dart';
import 'package:gymads/core/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tearDown(() {
    EsperaGlobal.to.reiniciar();
    Get.reset();
  });

  Future<CobrarVisitaController> abrir(
    WidgetTester tester, {
    double? precioDia,
    RegistrarVisita? registrar,
  }) async {
    tester.view.physicalSize = const Size(390, 1200) * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final c = Get.put(CobrarVisitaController(
      precioDia: precioDia,
      registrar: registrar ?? (_) async {},
    ));
    await tester.pumpWidget(GetMaterialApp(
      theme: AppTheme.claro,
      builder: (context, child) => CapaDeEspera(child: child!),
      home: const CobrarVisitaView(),
    ));
    return c;
  }

  testWidgets('el monto sale con el precio por día y se puede cambiar',
      (tester) async {
    final c = await abrir(tester, precioDia: 50);
    expect(c.montoCtrl.text, '50');
    expect(
        find.text(
            'Se usa el precio por día. Puedes cambiarlo para esta visita.'),
        findsOneWidget);
    await tester.enterText(find.byKey(const Key('monto_visita')), '65.5');
    expect(c.monto, 65.5);
  });

  testWidgets('sin precio por día hay que escribir el monto', (tester) async {
    var llamadas = 0;
    await abrir(tester, registrar: (_) async {
      llamadas++;
    });
    expect(
        find.text('Escribe cuánto cobrarás por esta visita.'), findsOneWidget);
    expect(
        find
            .descendant(
                of: find.byKey(const Key('monto_visita')),
                matching: find.text('\$'))
            .hitTestable(),
        findsOneWidget);
    await tester.tap(find.text('Cobrar visita').last);
    await tester.pump();
    expect(find.text('Escribe el monto de la visita'), findsOneWidget);
    expect(llamadas, 0);
  });

  testWidgets('la referencia solo aparece con tarjeta o transferencia',
      (tester) async {
    await abrir(tester, precioDia: 50);
    expect(find.text('Escanear referencia'), findsNothing);
    await tester.tap(find.text('Transferencia'));
    await tester.pump();
    expect(find.text('Escanear referencia'), findsOneWidget);
    await tester.tap(find.text('Efectivo'));
    await tester.pump();
    expect(find.text('Escanear referencia'), findsNothing);
  });

  testWidgets(
      'manda nombre, monto, método y referencia, dice "Guardando…" y si '
      'falla lo explica', (tester) async {
    final respuesta = Completer<void>();
    DatosVisita? enviado;
    final c = await abrir(tester, precioDia: 50, registrar: (d) {
      enviado = d;
      return respuesta.future;
    });

    await tester.enterText(
        find.widgetWithText(TextField, 'Nombre (opcional)'), '  Juan  ');
    await tester.tap(find.text('Tarjeta de débito'));
    await tester.pump();
    c.setReferenciaPago('004521');
    await tester.tap(find.text('Cobrar visita').last);
    await tester.pump();

    expect(find.text('Guardando…'), findsOneWidget);
    expect(enviado!.nombre, 'Juan');
    expect(enviado!.monto, 50);
    expect(enviado!.metodoPago, 'tarjeta_debito');
    expect(enviado!.referencia, '004521');

    respuesta.completeError(
        const GuardadoFallido('Tu rol no puede cobrar visitas.'));
    await tester.pump(EsperaGlobal.minimo);
    await tester.pump();
    expect(find.text('No se pudo cobrar la visita'), findsOneWidget);
    expect(find.text('Tu rol no puede cobrar visitas.'), findsOneWidget);
    // Lo mismo daría lo mismo: no se ofrece reintentar.
    expect(find.text('Reintentar'), findsNothing);
    await tester.tap(find.text('Entendido'));
    await tester.pumpAndSettle();
    expect(find.text('No se pudo cobrar la visita'), findsNothing);
    // El formulario sigue con lo capturado.
    expect(c.nombreCtrl.text, '  Juan  ');
  });

  testWidgets('sin nombre y en efectivo no manda nombre ni referencia',
      (tester) async {
    DatosVisita? enviado;
    final c = await abrir(tester, precioDia: 40, registrar: (d) async {
      enviado = d;
    });
    c.setReferenciaPago('no-debe-ir');
    final cobrada = c.cobrar();
    await tester.pump(EsperaGlobal.minimo);
    expect(await cobrada, 40);
    expect(enviado!.nombre, isNull);
    expect(enviado!.referencia, isNull);
    expect(enviado!.metodoPago, 'efectivo');
  });

  test('al reabrir recupera la visita pendiente y mantiene el importe original',
      () async {
    SharedPreferences.setMockInitialValues({});
    final directorio = await Directory.systemTemp.createTemp('gymone-visita-');
    addTearDown(() => directorio.delete(recursive: true));
    CarritoGuardado caja() => CarritoGuardado(
          gymId: 'gym',
          userId: 'cajera',
          branchId: 'sede',
          directorio: () async => directorio,
        );
    final intentos = <DatosVisita>[];
    Future<void> registrar(DatosVisita datos) async {
      intentos.add(datos);
      if (intentos.length == 1) {
        throw TimeoutException('Se perdió la respuesta');
      }
    }

    final anterior = CobrarVisitaController(
        precioDia: 50, registrar: registrar, almacen: caja());
    anterior.nombreCtrl.text = 'Juan';
    expect(await anterior.cobrar(), isNull);
    anterior.onClose();

    final regreso = CobrarVisitaController(
        precioDia: 80, registrar: registrar, almacen: caja());
    await regreso.revisarPendiente();
    expect(regreso.pendiente.value?.monto, 50);
    expect(await regreso.cobrar(), 50);
    expect(intentos, hasLength(2));
    expect(intentos.last, intentos.first);
    expect(await caja().leerVisitaPendiente(), isNull);
    regreso.onClose();
  });

  test('en Ingresos una visita se lee "Visita"', () {
    final i = IngresoModel.fromJson({
      'concepto': 'visita',
      'cliente_nombre': 'Visita · Juan',
      'tipo_membresia': 'Visita',
      'monto_base': 50,
      'monto_final': 50,
      'metodo_pago': 'efectivo',
      'usuario_staff': 'Ana',
      'fecha': DateTime(2026, 9, 29).toIso8601String(),
    });
    expect(i.conceptoDescripcion, 'Visita');
    expect(i.clienteId, isNull);
  });
}
