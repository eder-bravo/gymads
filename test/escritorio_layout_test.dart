import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:gymads/app/modules/home/controllers/resumen_del_dia.dart';
import 'package:gymads/app/data/models/ingreso_model.dart';
import 'package:gymads/app/data/models/access_log_model.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:showcaseview/showcaseview.dart';
import 'package:gymads/app/core/permissions/permissions.dart';
import 'package:gymads/app/core/widgets/diseno_escritorio.dart';
import 'package:gymads/app/core/widgets/escaner_automatico.dart';
import 'package:gymads/app/core/widgets/menu_lateral.dart';
import 'package:gymads/app/global_widgets/app_header.dart';
import 'package:gymads/app/routes/app_pages.dart';
import 'package:gymads/app/modules/configuracion/views/agregar_lector_view.dart';
import 'package:gymads/app/modules/configuracion/controllers/agregar_lector_controller.dart';
import 'package:gymads/app/data/services/lector_ble_service.dart';
import 'package:gymads/app/data/models/product_model.dart';
import 'package:gymads/app/data/models/user_model.dart';
import 'package:gymads/app/data/models/staff_profile_model.dart';
import 'package:gymads/app/data/services/tenant_context_service.dart';
import 'package:gymads/app/data/services/welcome_tour_service.dart';
import 'package:gymads/app/global_widgets/cliente_card.dart';
import 'package:gymads/app/global_widgets/cliente_form_dialog.dart';
import 'package:gymads/app/modules/home/controllers/home_controller.dart';
import 'package:gymads/app/modules/home/views/home_view.dart';
import 'package:gymads/app/modules/inventario/controllers/inventario_controller.dart';
import 'package:gymads/app/modules/inventario/views/inventario_view.dart';
import 'package:gymads/app/modules/point_of_sale/controllers/point_of_sale_controller.dart';
import 'package:gymads/app/modules/point_of_sale/views/point_of_sale_view.dart';
import 'package:gymads/app/modules/point_of_sale/widgets/ficha_producto.dart';
import 'package:gymads/app/modules/point_of_sale/widgets/lista_carrito.dart';
import 'package:gymads/core/theme/app_theme.dart';

import 'herramientas/resumen_de_prueba.dart';

const _escritorio = TargetPlatformVariant(
    {TargetPlatform.macOS, TargetPlatform.windows, TargetPlatform.linux});
const _capturas = bool.fromEnvironment('CAPTURAS_ESCRITORIO');
final _imagen = GlobalKey();

class _Inicio extends HomeController {
  final abiertos = <String>[];
  @override
  void goToPointOfSale() => abiertos.add('Vender');
  @override
  void goToAccessLogs() => abiertos.add('Entradas');
  @override
  void goToConfiguracion() => abiertos.add('Configuración');
  @override
  void onReady() {}
  @override
  Future<void> checkOnboarding() async {}
  @override
  bool can(Permission permiso) => true;
}

class _Venta extends PointOfSaleController {
  @override
  // ignore: must_call_super
  void onInit() {}
  @override
  void onReady() {}
}

class _Inventario extends InventarioController {
  @override
  // ignore: must_call_super
  void onInit() {}
  @override
  void onReady() {}
  @override
  bool can(Permission permiso) => true;
}

class _BleFalso extends LectorBleService {
  @override
  Stream<List<LectorCercano>> buscar({
    Duration duracion = const Duration(seconds: 15),
  }) =>
      const Stream.empty();
  @override
  Future<void> detenerBusqueda() async {}
  @override
  Future<void> desconectar() async {}
}

class _Asistente extends AgregarLectorController {
  _Asistente() : super(ble: _BleFalso());
  @override
  void onReady() {}
}

/// Una sesión abierta con todos los permisos: con ella aparece la barra
/// lateral de escritorio.
class _Tenant extends GetxService implements TenantContextService {
  @override
  final staffProfileRx = Rx<StaffProfileModel?>(null);
  @override
  bool get isAuthenticated => true;
  @override
  bool can(Permission permiso) => true;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// La app con Inicio y una pantalla sencilla por sección, para navegar con
/// la barra lateral.
Future<void> _mostrarApp(WidgetTester tester, {bool claro = false}) async {
  tester.view.physicalSize = const Size(1920, 1000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final tema = claro ? AppTheme.claro : AppTheme.oscuro;
  GetPage seccion(String ruta, String titulo) => GetPage(
        name: ruta,
        page: () => ScaffoldAdaptable(
          appBar: GymAppBar(title: titulo),
          body: Text('Pantalla de $titulo'),
        ),
      );
  await tester.pumpWidget(GetMaterialApp(
    theme: _capturas
        ? tema.copyWith(
            textTheme: tema.textTheme.apply(fontFamily: 'Roboto'),
            primaryTextTheme: tema.primaryTextTheme.apply(fontFamily: 'Roboto'),
          )
        : tema,
    builder: (context, child) => RepaintBoundary(
      key: _imagen,
      child: VentanaEscritorio(child: child!),
    ),
    initialRoute: Routes.HOME,
    navigatorObservers: [MenuLateral.observador],
    getPages: [
      GetPage(name: Routes.HOME, page: () => const HomeView()),
      seccion(Routes.CLIENTES, 'Clientes'),
      seccion(Routes.ABONAR, 'Abonar'),
      seccion(Routes.POINT_OF_SALE, 'Vender'),
      seccion(Routes.INVENTARIO, 'Inventario'),
      seccion(Routes.PRODUCT_FORM, 'Producto'),
      seccion(Routes.INGRESOS, 'Ingresos'),
      seccion(Routes.ACCESS_LOGS, 'Entradas'),
      seccion(Routes.CONFIGURACION, 'Configuración'),
    ],
  ));
  await tester.pumpAndSettle();
}

List<Product> _productos() => List.generate(
    12,
    (i) => Product(
          id: '$i',
          name: [
            'Agua natural 1 L',
            'Barra de proteína',
            'Bebida isotónica',
            'Toalla deportiva'
          ][i % 4],
          barcode: '1234567890$i',
          price: 15 + i * 5,
          stock: 12 + i,
          isActive: true,
          createdAt: DateTime(2026),
          updatedAt: DateTime(2026),
        ));

Future<void> _tamano(WidgetTester tester, Size size) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  await tester.pumpAndSettle();
}

Future<void> _mostrar(WidgetTester tester, Widget child,
    {double escala = 1,
    bool claro = false,
    bool protegerVentana = true}) async {
  tester.view.physicalSize = const Size(1920, 1000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final tema = claro ? AppTheme.claro : AppTheme.oscuro;
  await tester.pumpWidget(GetMaterialApp(
    theme: _capturas
        ? tema.copyWith(
            textTheme: tema.textTheme.apply(fontFamily: 'Roboto'),
            primaryTextTheme: tema.primaryTextTheme.apply(fontFamily: 'Roboto'),
          )
        : tema,
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context)
          .copyWith(textScaler: TextScaler.linear(escala)),
      child: RepaintBoundary(
          key: _imagen,
          child: protegerVentana ? VentanaEscritorio(child: child!) : child!),
    ),
    home: child,
  ));
  await tester.pumpAndSettle();
}

Future<void> _capturar(WidgetTester tester, String nombre) async {
  if (!_capturas) return;
  await tester.runAsync(() async {
    final boundary =
        _imagen.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final img = await boundary.toImage();
    final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
    final carpeta = Directory('build/capturas_escritorio');
    await carpeta.create(recursive: true);
    await File('${carpeta.path}/$nombre.png')
        .writeAsBytes(bytes!.buffer.asUint8List());
    img.dispose();
  });
}

void main() {
  late ShowcaseView tour;
  setUpAll(() async {
    // Para inspección visual opcional se usan las fuentes del SDK instalado.
    if (_capturas) {
      final carpeta = Platform.environment['FUENTES_CAPTURA']!;
      for (final nombre in ['Roboto', 'MaterialIcons']) {
        final archivo = nombre == 'Roboto'
            ? 'Roboto-Regular.ttf'
            : 'MaterialIcons-Regular.otf';
        final loader = FontLoader(nombre)
          ..addFont(File('$carpeta/$archivo')
              .readAsBytes()
              .then(ByteData.sublistView));
        await loader.load();
      }
    }
  });
  setUp(() {
    // Inicio de escritorio muestra lo de hoy: datos fijos de prueba.
    Get.put(resumenDePrueba());
    tour = ShowcaseView.register();
    WelcomeTourService.recorridoEnCurso.value = false;
  });
  tearDown(() {
    tour.unregister();
    Get.reset();
  });

  testWidgets('inicio distribuye los accesos y cabe al reducir la ventana',
      (tester) async {
    Get.put<TenantContextService>(_Tenant());
    Get.put<HomeController>(_Inicio());
    await _mostrar(tester, const HomeView());
    // Los números de hoy en una fila.
    expect(tester.getTopLeft(find.text('\$4,350')).dy,
        tester.getTopLeft(find.text('38')).dy);
    await _capturar(tester, 'inicio-amplio');
    for (final size in [
      const Size(1280, 720),
      const Size(800, 600),
      const Size(600, 430),
      const Size(480, 360),
      const Size(216, 360)
    ]) {
      await _tamano(tester, size);
      expect(find.text('Inventario'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
    await _mostrar(tester, const HomeView(), escala: 2);
    for (final size in [const Size(480, 360), const Size(216, 360)]) {
      await _tamano(tester, size);
      expect(tester.takeException(), isNull);
    }
  }, variant: _escritorio);

  testWidgets('inicio cabe con 55 puntos disponibles en el encabezado',
      (tester) async {
    Get.put<TenantContextService>(_Tenant());
    Get.put<HomeController>(_Inicio());
    for (final escala in [1.0, 2.0]) {
      await _mostrar(tester, const HomeView(),
          escala: escala, protegerVentana: false);
      tester.view.devicePixelRatio = 2;
      // 103 puntos de ventana menos los 24 de margen a cada lado: 55.
      for (final ancho in [103.0, 104.0, 168.0, 480.0]) {
        tester.view.physicalSize = Size(ancho * 2, 720);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull,
            reason: 'Inicio con ancho $ancho y texto al ${escala * 100} %');
        expect(find.text('Inicio'), findsOneWidget);
      }
    }
  }, variant: _escritorio);

  testWidgets('el panel muestra la hora de entradas y cobros como se guardó',
      (tester) async {
    // La base regresa la hora del gimnasio marcada como UTC (así la guarda la
    // app). Antes se pasaba a hora local: 4:23 p. m. salía 10:23 a. m.
    final hoy = DateTime.now();
    final utc = DateTime.utc(hoy.year, hoy.month, hoy.day, 16, 23);
    Get.delete<ResumenDelDia>(force: true);
    Get.put(ResumenDelDia(
      cobrosDeHoy: () async => [
        IngresoModel(
          clienteNombre: 'Leo',
          concepto: 'renovacion',
          tipoMembresia: 'Mensual',
          montoBase: 100,
          montoFinal: 100,
          metodoPago: 'efectivo',
          fecha: DateTime.utc(hoy.year, hoy.month, hoy.day, 13, 20),
          usuarioStaff: 'Recepción',
        ),
      ],
      accesosDeHoy: () async => [
        AccessLogModel(
          id: '1',
          userId: '1',
          userName: 'Leo',
          userNumber: '1',
          accessType: 'entrada',
          method: 'rfid',
          staffUser: 'Recepción',
          accessTime: utc,
          createdAt: utc,
        ),
      ],
      clientes: () async => [],
      precioDelDia: () async => null,
    ));
    Get.put<TenantContextService>(_Tenant());
    Get.put<HomeController>(_Inicio());
    await _mostrarApp(tester);
    await _tamano(tester, const Size(1920, 1000));
    expect(find.text('4:23 p. m.'), findsOneWidget);
    expect(find.text('1:20 p. m.'), findsOneWidget);
    expect(find.text('10:23 a. m.'), findsNothing);
  }, variant: _escritorio);

  testWidgets('el recorrido de Inicio enseña el panel, la barra y sus atajos',
      (tester) async {
    Get.put<TenantContextService>(_Tenant());
    final inicio = Get.put<HomeController>(_Inicio());
    await _mostrarApp(tester);
    await _tamano(tester, const Size(1280, 800));
    const atajo = MenuLateral.textoAtajo;
    // Cada paso, por un trozo de su texto, en el orden en que debe salir.
    final esperados = [
      'Te enseñamos lo principal',
      'Lo cobrado, quién entró y quién vence pronto',
      'Lo que más se hace en el mostrador',
      'Las últimas entradas y cobros',
      'Ábrela y llévala a un monitor extra',
      // ⌘1 es Inicio: las secciones siguen desde ⌘2.
      'Tus miembros y cuándo vence su abono. Atajo: ${atajo('2')}.',
      'Cobra y renueva membresías. Atajo: ${atajo('3')}.',
      'Atajo: ${atajo('4')}.',
      'Atajo: ${atajo('5')}.',
      'Atajo: ${atajo('6')}.',
      'Quién entró y a qué hora. Atajo: ${atajo('7')}.',
      'precios y lector. Atajo: ${atajo(',')}.',
      'Oculta la barra para que la pantalla use todo el ancho',
    ];
    // El botón para abrir la pantalla para clientes, junto a Actualizar.
    expect(find.widgetWithText(OutlinedButton, 'Pantalla para clientes'),
        findsOneWidget);
    expect(inicio.tourSteps, hasLength(esperados.length));
    // La burbuja se mueve sin parar: se avanza a mano, sin pumpAndSettle.
    Future<void> esperar() async {
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 300));
      }
    }

    tour.startShowCase(inicio.tourSteps);
    await esperar();
    for (var i = 0; i < esperados.length; i++) {
      expect(find.textContaining(esperados[i]), findsOneWidget,
          reason: 'paso ${i + 1}');
      final ultimo = i == esperados.length - 1;
      await tester.tap(find.text(ultimo ? 'Entendido' : 'Siguiente'));
      await esperar();
    }
    expect(tour.isShowcaseRunning, isFalse);
    expect(tester.takeException(), isNull);
  }, variant: _escritorio);

  testWidgets('el panel del día cabe en la ventana sin desplazarse',
      (tester) async {
    Get.put<TenantContextService>(_Tenant());
    Get.put<HomeController>(_Inicio());
    await _mostrarApp(tester);
    // Lo del panel (no las listas de la barra lateral ni de cada tarjeta).
    final panel = find.descendant(
        of: find.byType(HomeView),
        matching: find.byType(SingleChildScrollView));
    // Laptop, monitor grande y una ventana de 1440×900.
    for (final tamano in [
      const Size(1280, 800),
      const Size(2560, 1410),
      const Size(1440, 900),
    ]) {
      await _tamano(tester, tamano);
      expect(panel, findsNothing, reason: '$tamano');
      expect(find.text('Últimas entradas'), findsOneWidget);
      expect(find.text('Carlos Ruiz').hitTestable(), findsWidgets);
      expect(tester.takeException(), isNull, reason: '$tamano');
    }
    // Ventana mínima con letra al 200 %: no cabe y se desplaza, sin errores.
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await _tamano(tester, const Size(960, 600));
    expect(panel, findsOneWidget);
    expect(tester.takeException(), isNull);
  }, variant: _escritorio);

  testWidgets('los atajos funcionan en Venta e Inventario', (tester) async {
    // Las dos escuchan el escáner de códigos, que envuelve toda la pantalla y
    // se queda con el foco: los atajos de la barra no recibían las teclas.
    Get.put<TenantContextService>(_Tenant());
    Get.put<HomeController>(_Inicio());
    Get.put<PointOfSaleController>(_Venta())
        .availableProducts
        .addAll(_productos());
    final inventario = Get.put<InventarioController>(_Inventario());
    inventario.products.addAll(_productos());
    inventario.filterProducts();
    await _mostrarApp(tester);
    await _tamano(tester, const Size(1920, 1000));
    final modificador = defaultTargetPlatform == TargetPlatform.macOS
        ? LogicalKeyboardKey.meta
        : LogicalKeyboardKey.control;
    Future<void> atajo(LogicalKeyboardKey tecla) async {
      await tester.sendKeyDownEvent(modificador);
      await tester.sendKeyEvent(tecla);
      await tester.sendKeyUpEvent(modificador);
      await tester.pumpAndSettle();
    }

    Future<void> abrir(String ruta) async {
      Get.to(
        () => ruta == Routes.POINT_OF_SALE
            ? const PointOfSaleView()
            : const InventarioView(),
        routeName: ruta,
      );
      await tester.pumpAndSettle();
      expect(find.byType(EscanerAutomatico), findsOneWidget);
    }

    for (final ruta in [Routes.POINT_OF_SALE, Routes.INVENTARIO]) {
      await abrir(ruta);
      await atajo(LogicalKeyboardKey.digit2);
      expect(Get.currentRoute, Routes.CLIENTES, reason: ruta);
      await atajo(LogicalKeyboardKey.digit1);
      expect(Get.currentRoute, Routes.HOME, reason: ruta);

      await abrir(ruta);
      await atajo(LogicalKeyboardKey.comma);
      expect(Get.currentRoute, Routes.CONFIGURACION, reason: ruta);
      await atajo(LogicalKeyboardKey.digit1);

      // Ocultar y mostrar la barra.
      await abrir(ruta);
      await atajo(LogicalKeyboardKey.keyB);
      expect(MenuLateral.oculto.value, isTrue, reason: ruta);
      await atajo(LogicalKeyboardKey.keyB);
      expect(MenuLateral.oculto.value, isFalse, reason: ruta);
      await atajo(LogicalKeyboardKey.digit1);
    }

    // Con un diálogo encima, no: se queda en el diálogo.
    await abrir(Routes.POINT_OF_SALE);
    Get.dialog(const AlertDialog(content: Text('¿Seguro?')));
    await tester.pumpAndSettle();
    await atajo(LogicalKeyboardKey.digit2);
    expect(find.text('¿Seguro?'), findsOneWidget);
    expect(Get.isDialogOpen, isTrue);
    Get.back();
    await tester.pumpAndSettle();
    expect(Get.currentRoute, Routes.POINT_OF_SALE);

    // También mientras se escribe en el buscador de Venta.
    await tester.tap(find.byType(TextField).first);
    await tester.pumpAndSettle();
    await atajo(LogicalKeyboardKey.digit5);
    expect(Get.currentRoute, Routes.INVENTARIO);
    expect(tester.takeException(), isNull);
  }, variant: _escritorio);

  testWidgets('venta conserva búsqueda, foco y cantidades al redimensionar',
      (tester) async {
    final controller = Get.put<PointOfSaleController>(_Venta());
    controller.availableProducts.addAll(_productos());
    await _mostrar(tester, const PointOfSaleView());
    await controller.addProductToCart(controller.availableProducts.first);
    await tester.pumpAndSettle();
    expect(find.byType(ListaCarrito), findsOneWidget);
    await tester.tap(find.byType(TextField));
    await tester.enterText(find.byType(TextField), 'Agua');
    await tester.pumpAndSettle();
    final editable = tester.state<EditableTextState>(find.byType(EditableText));
    await _capturar(tester, 'venta-amplia');
    for (final size in [
      const Size(900, 700),
      const Size(700, 430),
      const Size(480, 360),
      const Size(1920, 1000)
    ]) {
      await _tamano(tester, size);
      expect(tester.state<EditableTextState>(find.byType(EditableText)),
          same(editable));
      expect(editable.widget.focusNode.hasFocus, isTrue);
      expect(editable.widget.controller.text, 'Agua');
      expect(controller.totalUnidades, 1);
      expect(tester.takeException(), isNull);
    }
    // El lector sigue capturando al cambiar el tamaño de la ventana.
    for (final caracter in '12345678900'.split('')) {
      await tester.sendKeyEvent(
          LogicalKeyboardKey.findKeyByKeyId(caracter.codeUnitAt(0))!,
          character: caracter);
      await tester.pump(const Duration(milliseconds: 5));
    }
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(controller.totalUnidades, 2);
    // Se agrega desde los productos: la venta ya no tiene +.
    expect(find.byTooltip('Uno más'), findsNothing);
    await tester.tap(find.byWidgetPredicate((widget) =>
        widget is FichaProducto &&
        widget.producto.id == controller.availableProducts.first.id));
    await tester.pumpAndSettle();
    expect(controller.totalUnidades, 3);
    // El panel principal pasa a "¿Cómo paga?" y el ticket queda a la derecha.
    await tester.tap(find.text('Ir a cobrar'));
    await tester.pumpAndSettle();
    expect(find.text('¿Cómo paga?'), findsOneWidget);
    expect(find.byType(ListaCarrito), findsOneWidget);
    expect(find.byTooltip('Uno menos'), findsNothing);
    await _capturar(tester, 'venta-cobro');
    await tester.tap(find.text('Tarjeta de débito'));
    await tester.pumpAndSettle();
    await _capturar(tester, 'venta-cobro-tarjeta');
    await tester.tap(find.text('Regresar a la venta'));
    await tester.pumpAndSettle();
    // El buscador conserva lo escrito.
    expect(find.byType(EditableText), findsOneWidget);
    expect(
        tester.widget<EditableText>(find.byType(EditableText)).controller.text,
        'Agua');
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  }, variant: _escritorio);

  testWidgets(
      'inventario cabe en ventanas amplias y bajas, con texto aumentado',
      (tester) async {
    final controller = Get.put<InventarioController>(_Inventario());
    controller.products.addAll(_productos());
    controller.filterProducts();
    controller.inventoryStats.assignAll(
        {'totalProducts': 12, 'totalStock': 210, 'totalValue': 8500.0});
    await _mostrar(tester, const InventarioView(), claro: true);
    await _capturar(tester, 'inventario-columnas');
    await _mostrar(tester, const InventarioView(), escala: 2, claro: true);
    expect(tester.takeException(), isNull);
    await _capturar(tester, 'inventario-amplio');
    for (final size in [
      const Size(1000, 650),
      const Size(700, 430),
      const Size(480, 360)
    ]) {
      await _tamano(tester, size);
      expect(tester.takeException(), isNull);
    }
  }, variant: _escritorio);

  testWidgets('venta permite cobrar con texto aumentado y poca altura',
      (tester) async {
    final controller = Get.put<PointOfSaleController>(_Venta());
    controller.availableProducts.addAll(_productos());
    await _mostrar(tester, const PointOfSaleView(), escala: 2);
    await controller.addProductToCart(controller.availableProducts.first);
    await tester.pumpAndSettle();
    // Desde la ventana amplia hasta el mínimo que permite el sistema.
    for (final size in [const Size(1480, 800), VentanaEscritorio.minimo]) {
      await _tamano(tester, size);
      expect(find.text('Ir a cobrar').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
    await tester.tap(find.text('Ir a cobrar'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    // La barra de abajo queda fija: el botón de cobrar sigue a la vista.
    expect(find.textContaining('Cobrar \$').hitTestable(), findsOneWidget);
    await tester.ensureVisible(find.text('Efectivo'));
    await tester.pumpAndSettle();
    expect(find.text('Efectivo').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  }, variant: _escritorio);

  testWidgets(
      'formulario conserva datos y foco, y permite llegar al final en ventana baja',
      (tester) async {
    final campos = List.generate(6, (_) => TextEditingController());
    addTearDown(() {
      for (final c in campos) {
        c.dispose();
      }
    });
    await _mostrar(
        tester,
        ClienteFormDialog(
          nombreController: campos[0],
          phoneController: campos[1],
          emailController: campos[2],
          addressController: campos[3],
          userNumberController: campos[4],
          rfidController: campos[5],
          fullScreen: true,
          onSave: (_, __) {},
        ));
    final nombre = find.widgetWithText(TextFormField, 'Nombre completo *');
    await tester.tap(nombre);
    await tester.enterText(nombre, 'María González');
    await tester.pumpAndSettle();
    final foco = FocusManager.instance.primaryFocus;
    await _capturar(tester, 'formulario-amplio');
    await _tamano(tester, VentanaEscritorio.minimo);
    expect(campos[0].text, 'María González');
    expect(FocusManager.instance.primaryFocus, same(foco));
    await tester.drag(find.byType(ListView).first, const Offset(0, -600));
    await tester.pumpAndSettle();
    expect(find.text('Guardar cliente').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  }, variant: _escritorio);

  test('la escala crece con la ventana, en pasos y con tope', () {
    expect(VentanaEscritorio.escalaPara(const Size(1280, 800)), 1.0);
    expect(VentanaEscritorio.escalaPara(VentanaEscritorio.minimo), 1.0);
    expect(VentanaEscritorio.escalaPara(const Size(1920, 1050)), 1.3);
    expect(VentanaEscritorio.escalaPara(const Size(2560, 1410)), 1.6);
    expect(VentanaEscritorio.escalaPara(const Size(5120, 2880)), 1.6);
  });

  testWidgets('maximizada, la interfaz crece en proporción y conserva estado',
      (tester) async {
    Get.put<TenantContextService>(_Tenant());
    Get.put<HomeController>(_Inicio());
    await _mostrar(tester, const HomeView());
    await _tamano(tester, const Size(1280, 800));
    final normal = tester.getSize(find.text('Clientes'));
    await _tamano(tester, const Size(2560, 1410));
    expect(MediaQuery.sizeOf(tester.element(find.text('Clientes'))),
        const Size(1600, 881.25));
    final grande = tester.getSize(find.text('Clientes'));
    expect(grande.height, normal.height);
    // getSize es local: el tamaño real en pantalla se mide con su rectángulo.
    final rect = tester.getRect(find.text('Clientes'));
    expect(rect.height, closeTo(normal.height * 1.6, 0.5));
    expect(tester.takeException(), isNull);
    await _capturar(tester, 'inicio-maximizada');
  }, variant: _escritorio);

  testWidgets('escritorio: barra lateral, panel del día y atajos',
      (tester) async {
    Get.put<TenantContextService>(_Tenant());
    final inicio = Get.put<HomeController>(_Inicio()) as _Inicio;
    // Sombras reales para la captura (en pruebas se dibujan como un borde).
    debugDisableShadows = !_capturas;
    await _mostrarApp(tester);
    await _tamano(tester, const Size(2560, 1410));
    expect(find.byType(MenuLateral), findsOneWidget);
    // Los números de hoy.
    expect(find.text('\$4,350'), findsOneWidget);
    expect(find.text('38'), findsOneWidget);
    expect(find.text('5'), findsOneWidget);
    // Cada sección en la barra, con su nombre.
    for (final seccion in [
      'Inicio',
      'Clientes',
      'Abonar',
      'Vender',
      'Inventario',
      'Ingresos',
      'Entradas',
      'Configuración',
    ]) {
      expect(find.text(seccion), findsWidgets, reason: seccion);
    }
    // Accesos rápidos y actividad de hoy.
    expect(find.text('Un día · \$50.00'), findsOneWidget);
    expect(find.text('Últimas entradas'), findsOneWidget);
    expect(find.text('Últimos cobros'), findsOneWidget);
    expect(find.text('Vencen esta semana'), findsOneWidget);
    expect(find.text('Laura Gómez'), findsOneWidget);
    expect(find.text('Vence hoy'), findsOneWidget);
    expect(find.text('Vence mañana'), findsOneWidget);
    // Lo más reciente primero; las vencidas y lejanas no aparecen.
    expect(find.text('Venta de producto'), findsOneWidget);
    expect(find.text('Lucía Vargas'), findsNothing);
    expect(find.text('Andrés Molina'), findsNothing);
    expect(find.text('Cobrar'), findsNWidgets(5));
    await _capturar(tester, 'inicio-panel');

    await tester.tap(find.text('Nueva venta'));
    await tester.tap(find.text('38'));
    await tester.pump();
    expect(inicio.abiertos, ['Vender', 'Entradas']);

    // Clic en la barra: la sección se abre encima de Inicio, resaltada y sin
    // flecha atrás.
    await tester.tap(find.text('Vender'));
    await tester.pumpAndSettle();
    expect(Get.currentRoute, Routes.POINT_OF_SALE);
    expect(find.text('Pantalla de Vender'), findsOneWidget);
    expect(find.byType(BackButton), findsNothing);
    final vender = tester.widget<Text>(find.text('Vender').last);
    expect(vender.style!.fontWeight, FontWeight.w700);
    await _capturar(tester, 'seccion-con-barra');

    final mac = defaultTargetPlatform == TargetPlatform.macOS;
    final modificador =
        mac ? LogicalKeyboardKey.meta : LogicalKeyboardKey.control;
    Future<void> atajo(LogicalKeyboardKey tecla) async {
      await tester.sendKeyDownEvent(modificador);
      await tester.sendKeyEvent(tecla);
      await tester.sendKeyUpEvent(modificador);
      await tester.pumpAndSettle();
    }

    // ⌘/Ctrl + 5 es la quinta sección (Inventario); coma, Configuración.
    await atajo(LogicalKeyboardKey.digit5);
    expect(Get.currentRoute, Routes.INVENTARIO);
    // Una subpantalla sigue marcando su sección y sí lleva flecha atrás.
    Get.toNamed(Routes.PRODUCT_FORM);
    await tester.pumpAndSettle();
    expect(find.byType(BackButton), findsOneWidget);
    expect(tester.widget<Text>(find.text('Inventario').last).style!.fontWeight,
        FontWeight.w700);
    // Una pantalla sin nombre (un detalle) marca la sección de la que se
    // abrió, aunque Inicio, debajo, se redibuje al cambiar la ventana.
    Get.to(() => const ScaffoldAdaptable(body: Text('Detalle')));
    await tester.pumpAndSettle();
    await _tamano(tester, const Size(2400, 1350));
    expect(tester.widget<Text>(find.text('Inventario').last).style!.fontWeight,
        FontWeight.w700);
    expect(tester.widget<Text>(find.text('Inicio').last).style!.fontWeight,
        FontWeight.w500);
    await _tamano(tester, const Size(2560, 1410));
    await atajo(LogicalKeyboardKey.comma);
    expect(Get.currentRoute, Routes.CONFIGURACION);
    // Al volver a Inicio no quedan pantallas apiladas.
    await atajo(LogicalKeyboardKey.digit1);
    expect(Get.currentRoute, Routes.HOME);
    expect(find.text('Accesos rápidos'), findsOneWidget);
    expect(Navigator.of(tester.element(find.text('Accesos rápidos'))).canPop(),
        isFalse);
    expect(tester.takeException(), isNull);

    await _mostrarApp(tester, claro: true);
    await _tamano(tester, const Size(2560, 1410));
    await _capturar(tester, 'inicio-panel-claro');
    await _tamano(tester, VentanaEscritorio.minimo);
    expect(tester.takeException(), isNull);
    await _capturar(tester, 'inicio-panel-minimo');
    await tester.pumpWidget(const SizedBox());
    debugDisableShadows = true;
  }, variant: _escritorio);

  testWidgets(
      'volver a Inicio reemplazando la pila no pide datos a mitad del dibujo',
      (tester) async {
    Get.put<TenantContextService>(_Tenant());
    Get.put<HomeController>(_Inicio());
    await _mostrarApp(tester);
    // Así regresa a Inicio el asistente de modo de cobro: por un momento
    // hay dos Inicio montados.
    Get.toNamed(Routes.CLIENTES);
    await tester.pumpAndSettle();
    Get.offAllNamed(Routes.HOME);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    Get.offAllNamed(Routes.HOME);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('\$4,350'), findsOneWidget);
  }, variant: _escritorio);

  testWidgets('la barra lateral se oculta y se vuelve a mostrar',
      (tester) async {
    Get.put<TenantContextService>(_Tenant());
    Get.put<HomeController>(_Inicio());
    MenuLateral.oculto.value = false;
    addTearDown(() => MenuLateral.oculto.value = false);
    await _mostrarApp(tester);
    await _tamano(tester, const Size(1280, 800));
    expect(find.byType(MenuLateral), findsOneWidget);
    expect(find.byType(RielDelMenu), findsNothing);
    final anchoConMenu = tester.getSize(find.byType(ConMenuLateral)).width;
    expect(anchoConMenu, closeTo(1280 - MenuLateral.ancho - 1, 1));
    // El botón dice lo que hace al pasar el mouse.
    final ocultar =
        find.byTooltip('Ocultar menú (${MenuLateral.textoAtajo('B')})');
    expect(ocultar, findsOneWidget);

    await tester.tap(ocultar);
    await tester.pumpAndSettle();
    expect(MenuLateral.oculto.value, isTrue);
    expect(find.byType(MenuLateral), findsNothing);
    expect(find.byType(RielDelMenu), findsOneWidget);
    // El contenido aprovecha el ancho que se liberó.
    final anchoSinMenu = tester.getSize(find.byType(ConMenuLateral)).width;
    expect(anchoSinMenu, closeTo(1280 - MenuLateral.anchoRiel - 1, 1));
    expect(anchoSinMenu, greaterThan(anchoConMenu));
    // Las secciones siguen a un clic, con su nombre y su atajo al pasar el
    // mouse.
    final n =
        MenuLateral.visibles().indexWhere((s) => s.ruta == Routes.CLIENTES);
    final clientes =
        find.byTooltip('Clientes (${MenuLateral.textoAtajo('${n + 1}')})');
    expect(clientes, findsOneWidget);
    expect(find.byTooltip('Configuración (${MenuLateral.textoAtajo(',')})'),
        findsOneWidget);
    await tester.tap(clientes);
    await tester.pumpAndSettle();
    expect(Get.currentRoute, Routes.CLIENTES);
    // Sigue oculto en la otra pantalla, y se muestra con el botón de la franja.
    expect(find.byType(RielDelMenu), findsOneWidget);
    await tester
        .tap(find.byTooltip('Mostrar menú (${MenuLateral.textoAtajo('B')})'));
    await tester.pumpAndSettle();
    expect(MenuLateral.oculto.value, isFalse);
    expect(find.byType(MenuLateral), findsOneWidget);

    // El atajo ⌘/Ctrl + B hace lo mismo.
    final mac = defaultTargetPlatform == TargetPlatform.macOS;
    final modificador =
        mac ? LogicalKeyboardKey.meta : LogicalKeyboardKey.control;
    Future<void> atajo() async {
      await tester.sendKeyDownEvent(modificador);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyB);
      await tester.sendKeyUpEvent(modificador);
      await tester.pumpAndSettle();
    }

    await atajo();
    expect(MenuLateral.oculto.value, isTrue);
    await atajo();
    expect(MenuLateral.oculto.value, isFalse);
    expect(tester.takeException(), isNull);
  }, variant: _escritorio);

  testWidgets('oculto, el menú cabe con texto grande y en la ventana mínima',
      (tester) async {
    Get.put<TenantContextService>(_Tenant());
    Get.put<HomeController>(_Inicio());
    MenuLateral.oculto.value = true;
    addTearDown(() => MenuLateral.oculto.value = false);
    await _mostrarApp(tester);
    for (final size in [
      const Size(2560, 1410),
      VentanaEscritorio.minimo,
      const Size(800, 500),
    ]) {
      await _tamano(tester, size);
      expect(find.byType(RielDelMenu), findsOneWidget, reason: '$size');
      expect(tester.takeException(), isNull, reason: '$size');
    }
    await _capturar(tester, 'menu-oculto');
  }, variant: _escritorio);

  testWidgets('la barra lateral no va en ventanas modales', (tester) async {
    Get.put<TenantContextService>(_Tenant());
    await _mostrar(tester, const ScaffoldAdaptable(body: SizedBox.expand()));
    expect(find.byType(MenuLateral), findsOneWidget);
    abrirFormulario(
        () => const ScaffoldAdaptable(body: Text('Formulario de prueba')));
    await tester.pumpAndSettle();
    expect(find.text('Formulario de prueba'), findsOneWidget);
    expect(find.byType(MenuLateral), findsOneWidget);
    // Sin sesión tampoco hay barra.
    await tester.pumpWidget(const SizedBox());
    Get.reset();
    await _mostrar(tester, const ScaffoldAdaptable(body: SizedBox.expand()));
    expect(find.byType(MenuLateral), findsNothing);
  }, variant: _escritorio);

  testWidgets('venta e inventario maximizados, sin desbordes', (tester) async {
    final venta = Get.put<PointOfSaleController>(_Venta());
    venta.availableProducts.addAll(_productos());
    await _mostrar(tester, const PointOfSaleView());
    await venta.addProductToCart(venta.availableProducts.first);
    await tester.tap(find.byType(TextField));
    await tester.enterText(find.byType(TextField), 'Agua');
    await _tamano(tester, const Size(2560, 1410));
    await _capturar(tester, 'venta-maximizada');
    await _tamano(tester, VentanaEscritorio.minimo);
    expect(find.text('Ir a cobrar').hitTestable(), findsOneWidget);
    await _tamano(tester, const Size(2560, 1410));
    final editable = tester.state<EditableTextState>(find.byType(EditableText));
    expect(editable.widget.controller.text, 'Agua');
    expect(editable.widget.focusNode.hasFocus, isTrue);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    Get.reset();

    final inventario = Get.put<InventarioController>(_Inventario());
    inventario.products.addAll(_productos());
    inventario.filterProducts();
    inventario.inventoryStats.assignAll(
        {'totalProducts': 12, 'totalStock': 210, 'totalValue': 8500.0});
    await _mostrar(tester, const InventarioView(), claro: true);
    await _tamano(tester, const Size(2560, 1410));
    expect(tester.takeException(), isNull);
    await _capturar(tester, 'inventario-maximizado');
  }, variant: _escritorio);

  testWidgets('formulario abre como ventana modal y se cierra con su botón',
      (tester) async {
    final campos = List.generate(6, (_) => TextEditingController());
    addTearDown(() {
      for (final c in campos) {
        c.dispose();
      }
    });
    await _mostrar(tester, const Scaffold(body: SizedBox.expand()));
    await _tamano(tester, const Size(1280, 800));
    abrirFormulario(() => ClienteFormDialog(
          nombreController: campos[0],
          phoneController: campos[1],
          emailController: campos[2],
          addressController: campos[3],
          userNumberController: campos[4],
          rfidController: campos[5],
          fullScreen: true,
          onSave: (_, __) {},
        ));
    await tester.pumpAndSettle();
    final ventana = find.byType(VentanaFormulario);
    expect(ventana, findsOneWidget);
    expect(
        tester.getSize(find.byType(ClienteFormDialog)), const Size(720, 680));
    expect(find.text('Guardar cliente').hitTestable(), findsOneWidget);
    await _capturar(tester, 'formulario-ventana');
    // En la ventana mínima la ventana modal se ajusta y sigue cabiendo.
    await _tamano(tester, VentanaEscritorio.minimo);
    expect(find.text('Guardar cliente').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(find.byTooltip('Cerrar'));
    await tester.pumpAndSettle();
    expect(ventana, findsNothing);
  }, variant: _escritorio);

  testWidgets('Escape cierra la ventana modal de un formulario',
      (tester) async {
    await _mostrar(tester, const Scaffold(body: SizedBox.expand()));
    abrirFormulario(() => const Scaffold(body: Text('Formulario de prueba')));
    await tester.pumpAndSettle();
    expect(find.byType(VentanaFormulario), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(VentanaFormulario), findsNothing);
  }, variant: _escritorio);

  testWidgets('inventario: acciones con texto y clic en la fila para editar',
      (tester) async {
    final controller = Get.put<InventarioController>(_Inventario());
    controller.products.addAll(_productos().take(2));
    controller.filterProducts();
    await _mostrar(tester, const InventarioView());
    // Nada importante queda detrás de un ícono solo.
    expect(find.text('Nuevo producto'), findsOneWidget);
    expect(find.text('Categorías'), findsNothing);
    expect(find.text('Editar'), findsNWidgets(2));
    expect(find.text('Stock'), findsNWidgets(2));
    expect(find.text('Más'), findsNWidgets(2));
    expect(find.byIcon(Icons.more_vert), findsNothing);
    // Clic en la ficha (no en un botón): abre el producto para editarlo.
    await tester.tap(find.text('Barra de proteína'));
    await tester.pumpAndSettle();
    expect(find.byType(VentanaFormulario), findsOneWidget);
    expect(find.text('Editar producto'), findsOneWidget);
    expect(find.text('Cancelar'), findsOneWidget);
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    expect(find.byType(VentanaFormulario), findsNothing);
    expect(tester.takeException(), isNull);
  }, variant: _escritorio);

  testWidgets('el asistente del lector tiene "Cancelar" a la vista',
      (tester) async {
    final c = Get.put<AgregarLectorController>(_Asistente());
    c.redes.assignAll(const [RedWifi('Gimnasio Centro', rssi: -50)]);
    c.paso.value = PasoAgregar.elegirRed;
    await _mostrar(
        tester,
        Builder(
            builder: (context) => Scaffold(
                  body: Center(
                    child: TextButton(
                      onPressed: () => Get.to(() => const AgregarLectorView()),
                      child: const Text('abrir'),
                    ),
                  ),
                )));
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();
    expect(find.byType(AgregarLectorView), findsOneWidget);
    expect(find.byIcon(Icons.computer), findsOneWidget);
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    expect(find.byType(AgregarLectorView), findsNothing);
  }, variant: _escritorio);

  testWidgets('lista adapta columnas sin recortar tarjetas con nombres largos',
      (tester) async {
    Future<void> mostrar({double escala = 1}) => _mostrar(
        tester,
        escala: escala,
        ScaffoldAdaptable(
          anchoMaximo: 1200,
          body: ListaAdaptable(
              itemCount: 3,
              itemBuilder: (_, i) => ClienteCard(
                    cliente: UserModel(
                        id: '$i',
                        name: 'María Fernanda González Rodríguez',
                        phone: '8112345678',
                        userNumber: '$i',
                        joinDate: DateTime(2026),
                        daysRemaining: 12),
                    onTap: () {},
                  )),
        ));
    final tarjetas = find.byType(ClienteCard);
    await mostrar();
    expect(tester.getTopLeft(tarjetas.at(0)).dy,
        tester.getTopLeft(tarjetas.at(1)).dy);
    // En la ventana mínima siguen cabiendo dos tarjetas por fila.
    await _tamano(tester, VentanaEscritorio.minimo);
    expect(tester.getTopLeft(tarjetas.at(0)).dy,
        tester.getTopLeft(tarjetas.at(1)).dy);
    expect(tester.takeException(), isNull);
    // Con el texto al doble ya no: una por fila, sin recortar.
    await mostrar(escala: 2);
    await _tamano(tester, VentanaEscritorio.minimo);
    expect(tester.getTopLeft(tarjetas.at(1)).dy,
        greaterThan(tester.getTopLeft(tarjetas.at(0)).dy));
    expect(tester.takeException(), isNull);
  }, variant: _escritorio);
}
