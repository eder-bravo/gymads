import 'package:flutter/material.dart';
import 'package:gymads/app/core/utils/app_logger.dart';
import 'package:get/get.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';
import '../../../core/utils/screen_tour_mixin.dart';
import '../../../core/widgets/escaner_codigo_view.dart';
import '../../../core/utils/snackbar_helper.dart';
import '../../../data/models/product_model.dart';
import '../../../data/models/sale_model.dart';
import '../../../data/repositories/product_repository.dart';
import '../../../data/repositories/sale_repository.dart';

import '../../../core/utils/referencia_de_pago.dart';
import '../../../data/services/tenant_context_service.dart';
import '../../../data/services/carrito_guardado.dart';
import '../../../data/services/welcome_tour_service.dart';
import '../../ingresos/controllers/ingresos_controller.dart';
import 'package:gymads/app/data/services/cambios_en_vivo_service.dart';
import 'package:gymads/app/core/widgets/espera_global.dart';
import 'package:gymads/app/core/widgets/formulario.dart';
import 'package:gymads/app/core/utils/plataforma_app.dart';

/// En qué va la venta en escritorio y tableta: el panel principal
/// cambia según esto (como el autocobro del súper). En el teléfono cada
/// momento es su propia pantalla.
enum EtapaVenta { productos, cobro, listo }

/// Lo que se cobró, para mostrarlo en "¡Listo!" después de vaciar el carrito.
class VentaTerminada {
  const VentaTerminada({
    required this.total,
    required this.metodo,
    required this.recibido,
    required this.cambio,
    required this.unidades,
  });

  final double total;
  final String metodo;
  final double recibido;
  final double cambio;
  final int unidades;
}

class PointOfSaleController extends GetxController
    with ScreenTourMixin, RecargaEnVivoMixin, ReferenciaDePago {
  PointOfSaleController({
    CarritoGuardado? carritoGuardado,
    SaleRepository? saleRepository,
  })  : _carritoGuardado = carritoGuardado,
        _saleRepositoryOverride = saleRepository;

  CarritoGuardado? _carritoGuardado;
  Future<void>? _cargaCarrito;
  bool _carritoModificado = false;
  final _ventaPendiente = Rxn<Sale>();
  final _revisandoCarrito = false.obs;
  final _errorDeCarrito = false.obs;

  Sale? get ventaPendiente => _ventaPendiente.value;
  bool get revisandoCarrito => _revisandoCarrito.value;
  bool get errorDeCarrito => _errorDeCarrito.value;
  bool get bloqueaEdicion =>
      ventaPendiente != null || errorDeCarrito || isProcessingPayment;

  /// Se comparte la misma carga entre el arranque y la primera interacción.
  Future<void> restaurarCarrito() => _cargaCarrito ??= _restaurarCarrito();

  Future<void> _restaurarCarrito() async {
    _carritoGuardado ??= CarritoGuardado.deSesionActual();
    _revisandoCarrito.value = true;
    try {
      _ventaPendiente.value = await _carritoGuardado?.leerVentaPendiente();
      final borrador = await _carritoGuardado?.leer();
      if (isClosed) return;
      if (_carritoModificado) {
        await guardarCarrito();
      } else if (borrador != null) {
        _cartItems.assignAll(borrador.items);
        _discountAmount.value = borrador.descuento;
        _taxRate.value = borrador.impuesto;
        _calculateTotals(guardar: false);
      }
      _errorDeCarrito.value = false;
    } catch (e) {
      AppLogger.error(
          'PointOfSaleController', 'No se pudo leer la venta pendiente', e);
      _errorDeCarrito.value = true;
    } finally {
      _revisandoCarrito.value = false;
    }
  }

  Future<void> reintentarLeerCarrito() async {
    if (revisandoCarrito) return;
    _cargaCarrito = null;
    await restaurarCarrito();
  }

  Future<void> guardarCarrito() async {
    _carritoModificado = true;
    await _carritoGuardado?.guardar(
      _cartItems,
      descuento: discountAmount,
      impuesto: taxRate,
    );
  }

  late final ProductRepository _productRepository = ProductRepository();
  final SaleRepository? _saleRepositoryOverride;
  late final SaleRepository _saleRepository =
      _saleRepositoryOverride ?? SaleRepository();

  // Estado del carrito
  final RxList<SaleItem> _cartItems = <SaleItem>[].obs;
  final RxDouble _totalAmount = 0.0.obs;
  final RxDouble _taxAmount = 0.0.obs;
  final RxDouble _discountAmount = 0.0.obs;
  final RxDouble _finalAmount = 0.0.obs;

  // Estado de la UI
  final RxBool _isLoading = false.obs;
  final RxBool _isProcessingPayment = false.obs;
  final RxString _selectedPaymentMethod = 'efectivo'.obs;
  final RxDouble _receivedAmount = 0.0.obs;
  final RxDouble _changeAmount = 0.0.obs;
  final Rx<EtapaVenta> _etapa = EtapaVenta.productos.obs;
  final Rxn<VentaTerminada> _ultimaVenta = Rxn<VentaTerminada>();

  // Lista de productos disponibles
  final RxList<Product> _availableProducts = <Product>[].obs;
  final RxString _searchQuery = ''.obs;

  /// Productos fijados arriba, los que más se venden. Se guardan por gimnasio
  /// en el dispositivo: es una comodidad del mostrador, no un dato del negocio.
  final RxSet<String> _pinnedProductIds = <String>{}.obs;

  /// Productos para los que ya se aceptó vender sin existencias en esta venta.
  /// Evita repetir el aviso en cada unidad del mismo producto. Se limpia con
  /// el carrito.
  final Set<String> _faltantesConfirmados = <String>{};

  // Configuración de impuestos
  final RxDouble _taxRate = 0.0.obs; // 0% por defecto, configurable

  // Getters
  List<SaleItem> get cartItems => _cartItems;

  /// Piezas en la venta: dos aguas y una barra son 3, no 2 renglones.
  int get totalUnidades => _cartItems.fold(0, (s, i) => s + i.quantity);
  double get totalAmount => _totalAmount.value;
  double get taxAmount => _taxAmount.value;
  double get discountAmount => _discountAmount.value;
  double get finalAmount => _finalAmount.value;

  bool get isLoading => _isLoading.value;
  bool get isProcessingPayment => _isProcessingPayment.value;
  String get selectedPaymentMethod => _selectedPaymentMethod.value;
  double get receivedAmount => _receivedAmount.value;
  double get changeAmount => _changeAmount.value;
  String get referenciaPago => referenciaTexto.value;
  EtapaVenta get etapa => _etapa.value;
  VentaTerminada? get ultimaVenta => _ultimaVenta.value;

  /// Pasa al cobro (escritorio y tableta). Sin productos no hay qué cobrar.
  void irACobrar() {
    if (bloqueaEdicion || _cartItems.isEmpty) return;
    _etapa.value = EtapaVenta.cobro;
  }

  /// Vuelve a los productos para corregir la venta antes de cobrar.
  void regresarALaVenta() {
    if (!bloqueaEdicion) _etapa.value = EtapaVenta.productos;
  }

  /// Después de "¡Listo!": empieza otra venta.
  void nuevaVenta() {
    _ultimaVenta.value = null;
    _etapa.value = EtapaVenta.productos;
  }

  /// Qué falta para poder cobrar, o null si ya se puede.
  String? get faltaParaCobrar {
    if (_cartItems.isEmpty) return 'Agrega productos a la venta';
    if (_selectedPaymentMethod.value != 'efectivo') return null;
    if (_receivedAmount.value <= 0) return 'Escribe con cuánto paga';
    final falta = _finalAmount.value - _receivedAmount.value;
    return falta > 0.004 ? 'Faltan ${dinero(falta)}' : null;
  }

  /// Atajos para el efectivo: el monto exacto y los billetes que le siguen.
  List<double> get montosRapidos {
    final total = _finalAmount.value;
    if (total <= 0) return const [];
    final billetes = [20.0, 50.0, 100.0, 200.0, 500.0, 1000.0]
        .where((b) => b > total)
        .take(3);
    return [total, ...billetes];
  }

  List<Product> get availableProducts => _availableProducts;
  List<Product> get filteredProducts {
    final query = _searchQuery.value.toLowerCase();

    // El código de barras entra para poder teclearlo cuando el escáner no lo
    // lee (envase arrugado, poca luz).
    final matches = _availableProducts.where((product) =>
        query.isEmpty ||
        product.name.toLowerCase().contains(query) ||
        (product.barcode ?? '').toLowerCase().contains(query.trim()));

    // Los fijados primero. Se reparte en dos listas en vez de ordenar porque
    // `List.sort` no es estable y revolvería el orden dentro de cada grupo.
    final pinned = <Product>[];
    final rest = <Product>[];
    for (final product in matches) {
      (isPinned(product.id) ? pinned : rest).add(product);
    }
    return [...pinned, ...rest];
  }

  bool isPinned(String productId) => _pinnedProductIds.contains(productId);

  /// Fija o suelta un producto (pulsación larga sobre su tarjeta).
  Future<void> togglePinned(Product product) async {
    final wasPinned = isPinned(product.id);
    if (wasPinned) {
      _pinnedProductIds.remove(product.id);
    } else {
      _pinnedProductIds.add(product.id);
    }

    SnackbarHelper.info(
      product.name,
      wasPinned ? 'Ya no está fijado arriba' : 'Fijado arriba',
    );
    await _savePinnedProducts();
  }

  static String? _pinnedKey() {
    final gymId = TenantContextService.to.currentGymId;
    return gymId == null ? null : 'pos_pinned_products_$gymId';
  }

  Future<void> _loadPinnedProducts() async {
    final key = _pinnedKey();
    if (key == null) return;
    final prefs = await SharedPreferences.getInstance();
    _pinnedProductIds.addAll(prefs.getStringList(key) ?? const []);
  }

  Future<void> _savePinnedProducts() async {
    final key = _pinnedKey();
    if (key == null) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(key, _pinnedProductIds.toList());
  }

  String get searchQuery => _searchQuery.value;
  double get taxRate => _taxRate.value;

  // Métodos de pago disponibles (los mismos que en Abonar, más mixto).
  final List<String> paymentMethods = [...metodosDePago, 'mixto'];

  /// Si el método de pago seleccionado admite folio / referencia
  bool get usaReferenciaPago =>
      metodosConReferencia.contains(_selectedPaymentMethod.value);

  // ─── Tour de bienvenida ───
  final keyEscanear = GlobalKey();
  final keyBuscar = GlobalKey();
  final keyProductos = GlobalKey();
  final keyCarrito = GlobalKey();

  @override
  String get tourId => AppTours.puntoDeVenta;

  @override
  List<GlobalKey> get tourSteps => [
        if (PlataformaApp.escritorio) ...[
          keyBuscar,
          keyEscanear
        ] else ...[
          keyEscanear,
          keyBuscar
        ],
        keyProductos,
        keyCarrito,
      ];

  @override
  void onInit() {
    super.onInit();
    restaurarCarrito();
    loadProducts();
    _loadPinnedProducts();
    // El stock cambia con las ventas de otro teléfono; un producto nuevo
    // aparece solo.
    recargarAlCambiar(
        {TablaEnVivo.productos}, () => loadProducts(silencioso: true));
  }

  /// Recarga todo lo que se ve en el mostrador.
  ///
  /// Recarga también los fijados: el stock cambia con cada venta, pero un
  /// producto fijado desde otro dispositivo no aparecería nunca.
  Future<void> refrescar() async {
    await Future.wait([
      loadProducts(),
      _loadPinnedProducts(),
    ]);
  }

  /// Cargar productos disponibles
  ///
  /// Se muestran también los agotados y los que están en negativo: sin
  /// existencias se sigue pudiendo cobrar, y el stock queda como faltante.
  /// Filtra por activos porque, al dejar de esconder los de stock 0, un
  /// producto desactivado aparecería en el mostrador.
  ///
  /// [silencioso]: sin spinner ni mensajes de error (recarga automática).
  Future<void> loadProducts({bool silencioso = false}) async {
    try {
      if (!silencioso) _isLoading.value = true;
      final products = await _productRepository.getActiveProducts();
      _availableProducts.assignAll(products);
    } catch (e) {
      AppLogger.error('PointOfSaleController', 'Error al cargar productos', e);
      if (!silencioso) {
        SnackbarHelper.error('Error', 'No se pudieron cargar los productos');
      }
    } finally {
      if (!silencioso) _isLoading.value = false;
    }
  }

  /// Buscar productos
  void searchProducts(String query) {
    _searchQuery.value = query;
  }

  /// Busca un producto por su código de barras, en memoria.
  ///
  /// La lista ya está cargada, así que no hace falta ir a la red: cada lectura
  /// del escáner se resuelve al instante.
  Product? productoPorBarcode(String codigo) {
    final buscado = codigo.trim();
    if (buscado.isEmpty) return null;
    return _availableProducts.firstWhereOrNull((p) => p.barcode == buscado);
  }

  /// Abre el escáner en modo continuo: cada código leído suma una unidad de
  /// su producto al carrito, hasta que se toca "Listo".
  Future<void> escanearAlCarrito() async {
    await restaurarCarrito();
    if (bloqueaEdicion) return;
    await Get.to<void>(
      () => EscanerCodigoView(
        titulo: 'Escanear productos',
        instruccion: 'Escanea cada producto para agregarlo a la venta',
        alLeer: agregarPorCodigo,
      ),
    );
  }

  /// Devuelve el aviso que muestra el escáner tras cada lectura.
  Future<String?> agregarPorCodigo(String codigo) async {
    await restaurarCarrito();
    if (bloqueaEdicion) return null;
    if (isLoading || isProcessingPayment) {
      return 'Espera a que termine la operación';
    }
    final producto = productoPorBarcode(codigo);
    if (producto == null) return 'Código no registrado';

    final antes = _cantidadEnCarrito(producto.id);
    await addProductToCart(producto);

    // `addProductToCart` no avisa si se canceló el aviso de "sin
    // existencias"; se sabe comparando la cantidad.
    final despues = _cantidadEnCarrito(producto.id);
    if (despues == antes) return 'No se agregó ${producto.name}';
    return '+1 ${producto.name} (llevas $despues)';
  }

  int _cantidadEnCarrito(String productId) =>
      _cartItems.firstWhereOrNull((i) => i.productId == productId)?.quantity ??
      0;

  /// Cuánto quedará el stock de un producto si se cobra el carrito tal como
  /// está. Negativo significa faltante: unidades que salen sin existencias.
  int stockProyectado(String productId) {
    final product =
        _availableProducts.firstWhereOrNull((p) => p.id == productId);
    if (product == null) return 0;
    final enCarrito = _cartItems
            .firstWhereOrNull((item) => item.productId == productId)
            ?.quantity ??
        0;
    return product.stock - enCarrito;
  }

  /// Productos del carrito que dejarán el stock en negativo al cobrar.
  List<SaleItem> get itemsSinExistencias =>
      _cartItems.where((item) => stockProyectado(item.productId) < 0).toList();

  /// Agregar producto al carrito
  ///
  /// Nunca bloquea por falta de stock: si no hay existencias la venta se hace
  /// igual y el stock queda negativo (el faltante). Solo pide confirmación la
  /// primera vez que un producto cruza a negativo dentro de esta venta.
  Future<void> addProductToCart(Product product, {int quantity = 1}) async {
    await restaurarCarrito();
    if (bloqueaEdicion) return;
    if (isClosed || quantity <= 0) return;
    // Agregar (o escanear) en "¡Listo!" empieza la venta siguiente.
    if (_etapa.value == EtapaVenta.listo) nuevaVenta();
    final existingIndex =
        _cartItems.indexWhere((item) => item.productId == product.id);
    final cantidadActual =
        existingIndex != -1 ? _cartItems[existingIndex].quantity : 0;
    final nuevaCantidad = cantidadActual + quantity;

    if (!await _confirmarFaltante(product, nuevaCantidad)) return;
    if (isClosed || bloqueaEdicion) return;

    if (existingIndex != -1) {
      _cartItems[existingIndex] =
          _cartItems[existingIndex].copyWith(quantity: nuevaCantidad);
    } else {
      _cartItems.add(SaleItem(
        productId: product.id,
        productName: product.name,
        quantity: quantity,
        unitPrice: product.price,
        total: product.price * quantity,
      ));
    }

    _calculateTotals();
  }

  /// Actualizar cantidad de un item en el carrito
  Future<void> updateCartItemQuantity(String productId, int newQuantity) async {
    await restaurarCarrito();
    if (bloqueaEdicion) return;
    if (isClosed) return;
    if (newQuantity <= 0) {
      removeFromCart(productId);
      return;
    }

    final index = _cartItems.indexWhere((item) => item.productId == productId);
    if (index == -1) return;

    final product =
        _availableProducts.firstWhereOrNull((p) => p.id == productId);
    if (product != null && !await _confirmarFaltante(product, newQuantity)) {
      return;
    }
    if (isClosed || bloqueaEdicion) return;

    _cartItems[index] = _cartItems[index].copyWith(quantity: newQuantity);
    _calculateTotals();
  }

  /// Pide confirmación si [cantidad] deja el stock del producto en negativo y
  /// aún no se aceptó para este producto en esta venta. Devuelve false solo si
  /// el usuario cancela.
  Future<bool> _confirmarFaltante(Product product, int cantidad) async {
    final restante = product.stock - cantidad;
    if (restante >= 0) return true;
    if (_faltantesConfirmados.contains(product.id)) return true;

    final confirmado = await Get.dialog<bool>(
          AlertDialog(
            scrollable: true,
            title: const Text('Sin existencias'),
            content: Text(
              product.stock > 0
                  ? 'Solo quedan ${product.stock} de ${product.name}.\n\nPuedes venderlo igual y quedará en negativo hasta que repongas.'
                  : 'No hay existencias de ${product.name}.\n\nPuedes venderlo igual y quedará en negativo hasta que repongas.',
            ),
            actions: [
              BotonCancelar(onPressed: () => Get.back(result: false)),
              BotonGuardar(
                texto: 'Vender igual',
                compacto: true,
                onPressed: () => Get.back(result: true),
              ),
            ],
          ),
        ) ??
        false;

    if (confirmado) _faltantesConfirmados.add(product.id);
    return confirmado;
  }

  /// Remover producto del carrito
  void removeFromCart(String productId) {
    if (bloqueaEdicion) return;
    _cartItems.removeWhere((item) => item.productId == productId);
    _faltantesConfirmados.remove(productId);
    _calculateTotals();
    if (_cartItems.isEmpty && _etapa.value == EtapaVenta.cobro) {
      _etapa.value = EtapaVenta.productos;
    }
  }

  /// Limpiar carrito
  void clearCart() {
    if (bloqueaEdicion) return;
    _limpiarCarrito();
  }

  void _limpiarCarrito({bool guardar = true}) {
    _cartItems.clear();
    _faltantesConfirmados.clear();
    _discountAmount.value = 0.0;
    _calculateTotals(guardar: guardar);
    _receivedAmount.value = 0.0;
    _changeAmount.value = 0.0;
    // Sin productos no hay cobro abierto.
    if (_etapa.value == EtapaVenta.cobro) _etapa.value = EtapaVenta.productos;
  }

  /// Calcular totales
  void _calculateTotals({bool guardar = true}) {
    final subtotal =
        _cartItems.fold(0, (suma, item) => suma + _centavos(item.total));
    final impuesto = _centavos(subtotal / 100 * taxRate);
    final descuento = _centavos(discountAmount);
    _totalAmount.value = subtotal / 100;
    _taxAmount.value = impuesto / 100;
    _finalAmount.value = (subtotal + impuesto - descuento) / 100;

    // Recalcular cambio si hay monto recibido
    if (_receivedAmount.value > 0) {
      _changeAmount.value =
          (_centavos(receivedAmount) - _centavos(finalAmount)) / 100;
    }
    if (guardar) guardarCarrito();
  }

  static int _centavos(double monto) => (monto * 100).round();

  /// Establecer método de pago
  void setPaymentMethod(String method) {
    if (bloqueaEdicion) return;
    _selectedPaymentMethod.value = method;
    // Reiniciar monto recibido/cambio: son específicos de un intento de pago
    // en efectivo, no deben sobrevivir al cambiar de método.
    _receivedAmount.value = 0.0;
    _changeAmount.value = 0.0;
    // La referencia pertenece a la operación con tarjeta/transferencia
    // concreta, tampoco debe sobrevivir al cambiar de método.
    limpiarReferencia();
  }

  /// Establecer monto recibido
  void setReceivedAmount(double amount) {
    if (bloqueaEdicion || !amount.isFinite || amount < 0) return;
    final recibido = _centavos(amount);
    _receivedAmount.value = recibido / 100;
    _changeAmount.value = (recibido - _centavos(finalAmount)) / 100;
  }

  /// Aplicar descuento
  void applyDiscount(double discount) {
    if (bloqueaEdicion || !discount.isFinite || discount < 0) return;
    _discountAmount.value = _centavos(discount) / 100;
    _calculateTotals();
  }

  /// Configurar tasa de impuesto
  void setTaxRate(double rate) {
    if (bloqueaEdicion || !rate.isFinite || rate < 0) return;
    _taxRate.value = rate;
    _calculateTotals();
  }

  /// Validar si se puede procesar la venta
  bool canProcessSale() {
    if (_cartItems.isEmpty ||
        !_finalAmount.value.isFinite ||
        _finalAmount.value < 0 ||
        !_receivedAmount.value.isFinite) {
      return false;
    }
    if (_selectedPaymentMethod.value == 'efectivo') {
      return _centavos(receivedAmount) >= _centavos(finalAmount);
    }
    return true;
  }

  /// Guarda el intento antes de contactar al servidor. Si se pierde la
  /// respuesta, se vuelve a enviar el mismo folio y los mismos importes.
  Future<bool> processSale() async {
    await restaurarCarrito();
    if (isClosed || isProcessingPayment || errorDeCarrito) return false;
    final anterior = ventaPendiente;
    if (anterior == null && !canProcessSale()) {
      SnackbarHelper.error(
          'Revisa la venta', 'Verifica los productos y el monto recibido.');
      return false;
    }

    _isProcessingPayment.value = true;
    try {
      final almacen = _carritoGuardado;
      if (almacen == null && Get.isRegistered<TenantContextService>()) {
        SnackbarHelper.error(
            'No se pudo abrir la caja', 'Vuelve a iniciar sesión.');
        return false;
      }
      final candidata = anterior ??
          Sale(
            id: const Uuid().v4(),
            clienteNombre: 'Venta Directa',
            concepto: 'producto',
            tipoMembresia: 'ninguna',
            montoBase: totalAmount,
            montoFinal: finalAmount,
            metodoPago: selectedPaymentMethod,
            usuarioStaff: '',
            descuento: _centavos(discountAmount) / 100,
            fecha: DateTime.now(),
            items: List.of(_cartItems),
            impuestos: taxAmount,
            montoRecibido: receivedAmount,
            cambio: changeAmount > 0 ? changeAmount : 0,
            ventaTipo: 'producto',
            subtotal: totalAmount,
            referenciaPago: referenciaParaGuardar,
          );
      final solicitud = await almacen?.reservarVenta(candidata) ?? candidata;
      if (isClosed) return false;
      _ventaPendiente.value = solicitud;

      final respuesta = await EsperaGlobal.to.guardar(
        () => _saleRepository.createSale(solicitud),
        queHace: 'confirmar la venta',
        generico:
            'No se pudo confirmar la venta. Vuelve a consultar el mismo cobro.',
      );
      if (respuesta == null || isClosed) return false;

      final venta = respuesta.venta;
      if (respuesta.estado == 'catalogo_cambio' ||
          respuesta.estado == 'total_no_coincide') {
        await almacen?.resolverVenta(solicitud.id!, cobrada: false);
        if (isClosed) return false;
        _ventaPendiente.value = null;
        SnackbarHelper.error(
          'Venta sin registrar',
          respuesta.estado == 'catalogo_cambio'
              ? 'El catálogo cambió. Actualiza y vuelve a agregar los productos al carrito.'
              : 'El total cambió. Revisa el carrito y el monto recibido antes de volver a cobrar.',
        );
        return false;
      }
      if (respuesta.estado != 'ok' || venta == null) {
        throw StateError('No llegó el recibo de la venta');
      }

      await almacen?.resolverVenta(solicitud.id!, cobrada: true);
      if (isClosed) return false;
      _ultimaVenta.value = VentaTerminada(
        total: venta.montoFinal,
        metodo: venta.metodoPago,
        recibido: venta.montoRecibido,
        cambio: venta.cambio,
        unidades: venta.items.fold(0, (total, item) => total + item.quantity),
      );
      _limpiarCarrito(guardar: false);
      _selectedPaymentMethod.value = 'efectivo';
      limpiarReferencia();
      _etapa.value = EtapaVenta.listo;
      _ventaPendiente.value = null;

      // Los fallos de refresco no cambian el resultado de un cobro confirmado.
      IngresosController.refreshIngresosGlobally();
      loadProducts(silencioso: true);
      return true;
    } catch (e) {
      AppLogger.error(
          'PointOfSaleController', 'Error al confirmar la venta', e);
      if (!isClosed) {
        SnackbarHelper.error(
          'No se pudo confirmar la venta',
          'Vuelve a consultar el cobro antes de empezar otra venta.',
        );
      }
      return false;
    } finally {
      if (!isClosed) _isProcessingPayment.value = false;
    }
  }

  /// Obtener estadísticas rápidas
  Future<Map<String, dynamic>> getQuickStats() async {
    return await _saleRepository.getSalesStats();
  }
}
