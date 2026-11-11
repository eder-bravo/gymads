import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:gymads/app/core/utils/app_logger.dart';
import 'package:gymads/app/core/utils/screen_tour_mixin.dart';
import 'package:gymads/app/core/utils/referencia_de_pago.dart';
import 'package:gymads/app/core/widgets/espera_global.dart';
import 'package:gymads/app/data/models/abono_prices_model.dart';
import 'package:gymads/app/data/models/user_model.dart';
import 'package:gymads/app/data/repositories/abono_prices_repository.dart';
import 'package:gymads/app/data/repositories/codigo_abono_libre_repository.dart';
import 'package:gymads/app/data/services/abono_pendiente.dart';
import 'package:gymads/app/data/services/tenant_context_service.dart';
import 'package:gymads/app/core/permissions/staff_role.dart';
import 'package:gymads/app/data/repositories/user_repository.dart';
import 'package:gymads/app/data/services/ingreso_service.dart';
import 'package:gymads/app/data/services/welcome_tour_service.dart';
import 'package:gymads/app/modules/ingresos/controllers/ingresos_controller.dart';
import 'dart:async';
import 'package:gymads/app/data/services/cambios_en_vivo_service.dart';
import 'package:gymads/app/data/services/captura_de_tarjeta.dart';
import 'package:gymads/app/routes/app_pages.dart';
import 'package:uuid/uuid.dart';

import '../vigencia.dart';

/// Qué ofrece la pantalla de éxito, según desde dónde se llegó a Abonar.
enum AlTerminarAbono {
  /// Desde el módulo Abonar o el aviso de membresía vencida del lector.
  abonarOtro,

  /// Tras registrar un cliente desde el aviso del lector.
  volverAInicio,

  /// Tras registrar un cliente en Clientes, o desde su ficha.
  volverAClientes,
}

/// El periodo con el que abre el cobro: [actual] (Meses) si tiene precio; si
/// no, el primero que lo tenga (Meses, Semanas, Días, Años). Así el precio
/// fijo no abre vacío en un gimnasio que solo cobra, por ejemplo, por día.
String periodoConPrecio(AbonoPricesModel precios, String actual) {
  if (precios.priceFor(actual) != null) return actual;
  for (final periodo in const ['Meses', 'Semanas', 'Días', 'Años']) {
    if (precios.priceFor(periodo) != null) return periodo;
  }
  return actual;
}

/// Lo que indican los argumentos de la ruta (`'alTerminar'`). Sin él,
/// [AlTerminarAbono.abonarOtro].
AlTerminarAbono alTerminarDesde(Object? argumentos) {
  if (argumentos is Map && argumentos['alTerminar'] is AlTerminarAbono) {
    return argumentos['alTerminar'] as AlTerminarAbono;
  }
  return AlTerminarAbono.abonarOtro;
}

class AbonarController extends GetxController
    with ScreenTourMixin, RecargaEnVivoMixin, ReferenciaDePago {
  final UserRepository userRepository;
  final IngresoService ingresoService;
  final AbonoPricesRepository pricesRepository;

  AbonarController({
    required this.userRepository,
    required this.ingresoService,
    required this.pricesRepository,
    CodigoAbonoLibreRepository? codigoRepository,
    bool Function()? sinCodigoParaLibre,
  })  : codigoRepository = codigoRepository ?? CodigoAbonoLibreRepository(),
        _sinCodigoParaLibre = sinCodigoParaLibre ?? _rolSinCodigo;

  // ─── Código del encargado para el abono libre ───
  // Con costos fijos, el mostrador y el staff general necesitan que el
  // encargado escriba su código para cobrar un abono libre; el dueño y el
  // encargado no. Autoriza un solo cobro. Sin costos fijos no se pide.

  final CodigoAbonoLibreRepository codigoRepository;
  final bool Function() _sinCodigoParaLibre;

  /// Dueño y encargado no lo necesitan. Sin sesión (solo en pruebas), no se
  /// pide.
  static bool _rolSinCodigo() =>
      !Get.isRegistered<TenantContextService>() ||
      TenantContextService.to.rol.rango >= StaffRole.encargado.rango;

  /// Si quien cobra necesita el código para pasar a abono libre.
  bool get necesitaCodigoParaLibre => hayCostosFijos && !_sinCodigoParaLibre();

  /// Ya escribió el código para este cobro.
  final libreAutorizado = false.obs;
  String? _pin;

  /// Comprueba el código del encargado y, si es correcto, pasa a abono
  /// libre para este cobro.
  Future<ResultadoAutorizacion> autorizarConCodigo(String pin) async {
    final clienteId = selectedClient.value?.id;
    final codigo = pin.trim();
    final resultado = await codigoRepository.autorizar(codigo);
    if (resultado == ResultadoAutorizacion.ok &&
        !isClosed &&
        selectedClient.value?.id == clienteId) {
      _pin = codigo;
      codigoPendiente.value = false;
      libreAutorizado.value = true;
      setPrecioFijo(false);
    }
    return resultado;
  }

  void _limpiarAutorizacion() {
    _pin = null;
    libreAutorizado.value = false;
  }

  // Buscador
  final searchController = TextEditingController();
  final isLoadingClients = false.obs;

  /// Lo que se ve en la lista: todos los clientes, o los que casan con lo
  /// escrito en el buscador.
  final searchResults = <UserModel>[].obs;

  /// Catálogo completo, ya ordenado alfabéticamente. Se carga una vez al
  /// entrar y el buscador filtra sobre él, sin volver a la red en cada tecla.
  final _allClients = <UserModel>[];

  // Cliente seleccionado
  final Rx<UserModel?> selectedClient = Rx<UserModel?>(null);
  final _pendiente = Rxn<Map<String, dynamic>>();
  final codigoPendiente = false.obs;
  Worker? _alSeleccionar;

  double? get montoPendiente {
    final solicitud = _pendiente.value;
    if (solicitud == null ||
        solicitud['p_cliente'] != selectedClient.value?.id) {
      return null;
    }
    return (solicitud['p_precio'] as num).toDouble() *
            (solicitud['p_cantidad'] as int) +
        (solicitud['p_inscripcion'] as num).toDouble();
  }

  Future<void> _leerPendiente(UserModel? cliente) async {
    final id = cliente?.id;
    if (id == _pendiente.value?['p_cliente']) return;
    _pendiente.value = null;
    codigoPendiente.value = false;
    if (id == null) return;
    try {
      final pendiente = await AbonoPendiente.deSesionActual(id)?.leer();
      if (!isClosed && !isLoading.value && selectedClient.value?.id == id) {
        _pendiente.value = pendiente;
      }
    } catch (e) {
      AppLogger.error(
          'AbonarController', 'No se pudo leer el abono pendiente', e);
    }
  }

  // Cobro: cuánto tiempo (cantidad × periodo), cuánto y cómo paga.
  final durationType = 'Meses'.obs; // Meses, Semanas, Días o Años
  final durationValue = 1.obs;

  /// Como se guarda en `metodo_pago` (efectivo, tarjeta_debito…).
  final paymentMethod = 'efectivo'.obs;

  /// Abono libre: cantidad editable y precio por cada periodo.
  final cantidadLibreController = TextEditingController(text: '1');
  final montoLibreController = TextEditingController();
  final montoLibre = 0.0.obs;

  /// Lo que se cobra en total: el abono y, si va, la inscripción.
  double get totalAmount => totalDelCobro(
        costoFijo: isPrecioFijo.value,
        precioPorPeriodo: configuredPrice,
        cantidad: durationValue.value,
        montoLibre: montoLibre.value,
        inscripcion: inscripcionACobrar,
      );

  /// Solo el abono (los periodos), sin la inscripción.
  double get montoAbono => totalAmount - inscripcionACobrar;

  // ─── Inscripción ───
  // Se cobra una vez, a los clientes nuevos (que nunca han pagado), junto con
  // su primer abono; en costo fijo y en abono libre. El monto es el del
  // gimnasio y no se cambia aquí: solo se puede quitar con la casilla.

  /// La inscripción del gimnasio, o 0 si no cobra.
  double get precioInscripcion => prices.value?.priceInscripcion ?? 0;

  /// Nunca ha pagado: no tiene fecha de vencimiento.
  bool get esClienteNuevo =>
      selectedClient.value != null &&
      selectedClient.value!.expirationDate == null;

  /// Si a este cliente le toca inscripción (se ve la casilla).
  bool get aplicaInscripcion => esClienteNuevo && precioInscripcion > 0;

  /// La casilla "Cobrar inscripción": marcada por defecto.
  final cobrarInscripcion = true.obs;

  /// Lo que se cobra de inscripción en este cobro.
  double get inscripcionACobrar =>
      aplicaInscripcion && cobrarInscripcion.value ? precioInscripcion : 0;

  /// Qué falta para poder cobrar, o null si ya se puede.
  String? get faltaParaCobrar => faltaParaCobrarDe(
        costoFijo: isPrecioFijo.value,
        precioPorPeriodo: configuredPrice,
        cantidad: durationValue.value,
        montoLibre: montoLibre.value,
      );

  /// "2 meses", "1 semana".
  String get periodoElegido =>
      periodoEnPalabras(durationValue.value, durationType.value);

  /// Los mismos que en Vender: débito y crédito por separado.
  final paymentMethods = metodosDePago;

  /// Si el método elegido lleva folio o referencia.
  bool get usaReferenciaPago =>
      metodosConReferencia.contains(paymentMethod.value);

  void setPaymentMethod(String metodo) {
    paymentMethod.value = metodo;
    // La referencia es de una operación concreta: no sobrevive al cambio.
    limpiarReferencia();
  }

  final durationTypes = ['Meses', 'Semanas', 'Días', 'Años'];

  // Precios fijos configurados por el gimnasio (por día, semana, mes y año)
  final Rx<AbonoPricesModel?> prices = Rx<AbonoPricesModel?>(null);

  /// Costo fijo (el precio configurado del periodo) o abono libre (se
  /// escribe lo que paga).
  final isPrecioFijo = true.obs;

  /// Si el gimnasio configuró al menos un precio: sin ninguno, solo hay
  /// abono libre.
  bool get hayCostosFijos => prices.value?.hasAnyPrice ?? false;

  /// Los periodos que se ofrecen con costo fijo: los que tienen precio, en
  /// el orden en que se suelen cobrar.
  List<String> get periodosConPrecio => [
        for (final p in const ['Meses', 'Semanas', 'Días', 'Años'])
          if ((prices.value?.priceFor(p) ?? 0) > 0) p,
      ];

  /// Precio configurado para el periodo seleccionado, si existe.
  double? get configuredPrice => prices.value?.priceFor(durationType.value);

  final isLoading = false.obs;
  final isSuccess = false.obs;

  /// El paso del cobro que está abierto: 1 cuánto tiempo, 2 cómo paga,
  /// 3 resumen. Los anteriores se ven cerrados, con lo que se eligió.
  final pasoActual = 1.obs;

  /// Cierra el paso abierto y abre el siguiente.
  void continuar() {
    if (pasoActual.value == 1 && faltaParaCobrar != null) return;
    FocusManager.instance.primaryFocus?.unfocus();
    if (pasoActual.value < 3) pasoActual.value++;
  }

  /// Vuelve a abrir un paso ya hecho para cambiarlo. Los de después se
  /// vuelven a confirmar con "Continuar".
  void irAPaso(int paso) {
    if (paso < pasoActual.value) pasoActual.value = paso;
  }

  // ─── Tour de bienvenida ───
  // Solo cubre la pantalla de búsqueda: el formulario de cobro no existe
  // todavía cuando arranca el tour, porque aparece al elegir un cliente.
  final keyVisita = GlobalKey();
  final keyBuscar = GlobalKey();
  final keyResultados = GlobalKey();

  @override
  String get tourId => AppTours.abonar;

  @override
  List<GlobalKey> get tourSteps => [keyVisita, keyBuscar, keyResultados];

  @override
  void onInit() {
    super.onInit();

    // Si venimos con un cliente preseleccionado
    if (Get.arguments != null && Get.arguments['cliente'] != null) {
      selectedClient.value = Get.arguments['cliente'];
    }
    _alSeleccionar = ever(selectedClient, _leerPendiente);
    unawaited(_leerPendiente(selectedClient.value));
    alTerminar = alTerminarDesde(Get.arguments);

    // Pasar la tarjeta de un cliente abre su cobro.
    _soltarTarjeta = CapturaDeTarjeta.tomar(_alPasarTarjeta);

    // Escuchar cambios en el buscador
    searchController.addListener(_applyFilter);

    loadClients();
    // Los días restantes cambian con un abono hecho en otro teléfono.
    recargarAlCambiar(
        {TablaEnVivo.clientes}, () => loadClients(silencioso: true));

    montoLibreController.addListener(() {
      montoLibre.value = double.tryParse(montoLibreController.text) ?? 0.0;
    });
    cantidadLibreController.addListener(() {
      durationValue.value = int.tryParse(cantidadLibreController.text) ?? 0;
    });

    // Con los últimos precios conocidos desde el primer cuadro; la consulta
    // de abajo solo los actualiza si cambiaron.
    final conocidos = AbonoPricesRepository.enCache;
    if (conocidos != null) {
      prices.value = conocidos;
      _modoInicial();
    }
    _loadPrices();
  }

  /// Recarga la lista de clientes y los precios de abono.
  ///
  /// Los precios entran aquí a propósito: si el dueño los cambia mientras
  /// alguien tiene la pantalla abierta, seguir cobrando con los viejos es un
  /// error de dinero, no de pantalla.
  Future<void> refrescar() async {
    await Future.wait([
      loadClients(),
      _loadPrices(),
    ]);
  }

  Future<void> _loadPrices() async {
    final result = await pricesRepository.getPrices();
    final anterior = prices.value;
    prices.value = result;
    // Si eran los mismos que ya se mostraban, no se toca el modo: quien ya
    // empezó a cobrar no ve cambiar la pantalla.
    if (anterior == null || !_mismos(anterior, result)) _modoInicial();
  }

  static bool _mismos(AbonoPricesModel a, AbonoPricesModel b) =>
      a.priceDay == b.priceDay &&
      a.priceWeek == b.priceWeek &&
      a.priceMonth == b.priceMonth &&
      a.priceYear == b.priceYear;

  /// Cómo abre el cobro: con costo fijo si hay al menos un precio
  /// configurado, y en un periodo que lo tenga. Se puede pasar a abono libre
  /// en cada cobro.
  ///
  /// No se sigue `payment_mode`: un gimnasio que eligió "libre" en el
  /// asistente inicial y después configuró sus precios abría siempre en
  /// libre, teniendo precios que ofrecer.
  void _modoInicial() {
    final precios = prices.value;
    isPrecioFijo.value = hayCostosFijos;
    if (precios != null) {
      durationType.value = periodoConPrecio(precios, durationType.value);
    }
  }

  /// Cambia entre costo fijo y abono libre.
  void setPrecioFijo(bool fijo) {
    if (fijo == isPrecioFijo.value) return;
    if (fijo && !hayCostosFijos) return;
    // Sin el código del encargado no se pasa a libre (la vista lo pide).
    if (!fijo && necesitaCodigoParaLibre && !libreAutorizado.value) return;
    // De vuelta a costo fijo: el próximo abono libre lo vuelve a pedir.
    if (fijo) _limpiarAutorizacion();
    isPrecioFijo.value = fijo;
    if (fijo && durationValue.value <= 0) durationValue.value = 1;
    if (!fijo) cantidadLibreController.text = '${durationValue.value}';
    if (fijo && configuredPrice == null) {
      durationType.value = periodosConPrecio.first;
    }
  }

  void setDurationType(String type) => durationType.value = type;

  void incrementDuration() => durationValue.value++;

  void decrementDuration() {
    if (durationValue.value > 1) durationValue.value--;
  }

  @override
  void onClose() {
    _alSeleccionar?.dispose();
    _pin = null;
    _soltarTarjeta?.call();
    searchController.dispose();
    cantidadLibreController.dispose();
    montoLibreController.dispose();
    super.onClose();
  }

  /// Trae la lista de clientes y la deja ordenada por nombre.
  ///
  /// Se llama al entrar y al volver del formulario de cobro, para que los días
  /// restantes que se ven en la lista sean los de después del abono.
  /// [silencioso]: sin spinner ni mensajes de error (recarga automática).
  Future<void> loadClients({bool silencioso = false}) async {
    if (!silencioso) isLoadingClients.value = true;
    try {
      final all = await userRepository.getAllUsers();
      all.sort((a, b) => _sortKey(a.name).compareTo(_sortKey(b.name)));
      _allClients
        ..clear()
        ..addAll(all);
      _applyFilter();
    } catch (e) {
      AppLogger.error('AbonarController', 'Error cargando clientes', e);
      if (!silencioso) {
        _showSnackbar('Error', 'No se pudo cargar la lista de clientes',
            isError: true);
      }
    } finally {
      if (!silencioso) isLoadingClients.value = false;
    }
  }

  /// Con el buscador vacío se ven todos los clientes; ese es el estado normal
  /// de la pantalla, no un caso especial.
  void _applyFilter() {
    final query = _sortKey(searchController.text.trim());
    if (query.isEmpty) {
      searchResults.assignAll(_allClients);
      return;
    }
    searchResults.assignAll(
      _allClients.where((user) =>
          _sortKey(user.name).contains(query) || user.phone.contains(query)),
    );
  }

  /// Minúsculas y sin acentos, para que "angel" encuentre a "Ángel" y para que
  /// al ordenar no se vaya al final de la lista.
  static String _sortKey(String value) {
    const accents = 'áàäâãéèëêíìïîóòöôõúùüûñç';
    const plain = 'aaaaaeeeeiiiiooooouuuunc';
    final buffer = StringBuffer();
    for (final char in value.toLowerCase().split('')) {
      final index = accents.indexOf(char);
      buffer.write(index == -1 ? char : plain[index]);
    }
    return buffer.toString();
  }

  VoidCallback? _soltarTarjeta;

  /// Con Abonar a la vista, la tarjeta de un cliente abre su cobro. Nunca se
  /// queda con el pase: el lector sigue como siempre (registra la entrada si
  /// está vigente, avisa si está vencida o si la tarjeta no es de nadie).
  bool _alPasarTarjeta(String uid, UserModel? dueno) {
    if (dueno != null && _abonarALaVista && !isLoading.value) {
      abrirCobroDe(dueno);
    }
    return false;
  }

  /// Sin otra pantalla, diálogo u hoja encima, y con la app abierta.
  bool get _abonarALaVista =>
      Get.currentRoute == Routes.ABONAR &&
      Get.isDialogOpen != true &&
      Get.isBottomSheetOpen != true &&
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;

  /// Abre el cobro de [client], aunque se estuviera cobrando a otro o ya
  /// saliera el éxito del anterior. Si ya era él, sigue donde iba.
  @visibleForTesting
  void abrirCobroDe(UserModel client) {
    final actual = selectedClient.value;
    if (!isSuccess.value && actual != null && actual.id == client.id) return;
    if (actual != null || isSuccess.value) clearSelection();
    selectClient(client);
  }

  void selectClient(UserModel client) {
    pasoActual.value = 1;
    cobrarInscripcion.value = true;
    _volverAFijoSinAutorizacion();
    selectedClient.value = client;
    // Limpiar el buscador ya repuebla la lista con todos los clientes, así que
    // al volver aquí sigue estando lista.
    searchController.clear();
    FocusManager.instance.primaryFocus?.unfocus();
  }

  /// Qué pasa después del abono. Con [AlTerminarAbono.abonarOtro] se muestra
  /// la pantalla de éxito con "Abonar a otro cliente"; con los otros dos se
  /// regresa solo ([procesarAbono]). Para regresar basta con atrás: quien
  /// abrió Abonar ya dejó debajo la pantalla a la que hay que volver (Inicio
  /// o Clientes).
  AlTerminarAbono alTerminar = AlTerminarAbono.abonarOtro;

  /// Otro cliente: la autorización del abono libre era para el anterior.
  void _volverAFijoSinAutorizacion() {
    if (!libreAutorizado.value) return;
    _limpiarAutorizacion();
    if (hayCostosFijos) setPrecioFijo(true);
  }

  void clearSelection() {
    selectedClient.value = null;
    cobrarInscripcion.value = true;
    _limpiarAutorizacion();
    paymentMethod.value = 'efectivo';
    limpiarReferencia();
    montoLibreController.clear();
    cantidadLibreController.text = '1';
    durationValue.value = 1;
    durationType.value = 'Meses';
    // El siguiente cliente vuelve a empezar con precio fijo, aunque al
    // anterior se le haya cobrado libre.
    _modoInicial();
    isSuccess.value = false;
    pasoActual.value = 1;
    loadClients();
  }

  /// Fecha desde la que se cuenta el nuevo periodo: la expiración vigente si
  /// aún no ha pasado, o hoy si la membresía ya venció.
  DateTime calculatePeriodStartDate() {
    final client = selectedClient.value;
    final now = DateTime.now();
    if (client?.expirationDate != null &&
        client!.expirationDate!.isAfter(now)) {
      return client.expirationDate!;
    }
    return now;
  }

  /// Hasta cuándo queda pagado: desde [calculatePeriodStartDate], los meses
  /// y años por calendario (el mismo día del mes siguiente; ver
  /// [sumarPeriodo]) y las semanas y días sumando días.
  DateTime calculateNewExpirationDate() {
    if (selectedClient.value == null) return DateTime.now();
    return sumarPeriodo(
        calculatePeriodStartDate(), durationType.value, durationValue.value);
  }

  Future<void> procesarAbono() async {
    if (isLoading.value || isSuccess.value) return;
    final client = selectedClient.value;
    final clienteId = client?.id;
    if (client == null || clienteId == null) {
      _showSnackbar('Error', 'Debes seleccionar un cliente primero',
          isError: true);
      return;
    }

    final (candidata, error) = _prepararAbono(clienteId);
    final pin = _pin;
    isLoading.value = true;
    final almacen = AbonoPendiente.deSesionActual(clienteId);
    try {
      final anterior = await almacen?.leer() ??
          (_pendiente.value?['p_cliente'] == clienteId
              ? _pendiente.value
              : null);
      if (isClosed || selectedClient.value?.id != clienteId) return;
      final nueva = anterior ?? candidata;
      if (nueva == null) {
        _showSnackbar('Revisa el cobro', error!, isError: true);
        return;
      }
      final solicitud = await almacen?.reservar(nueva) ?? nueva;
      if (isClosed || selectedClient.value?.id != clienteId) return;
      _pendiente.value = solicitud;
      final guardado = await EsperaGlobal.to.guardar(
        () => ingresoService.registrarAbono(solicitud, pin: pin),
        queHace: 'registrar el abono',
        generico:
            'No se pudo confirmar el abono. Puedes reintentar el mismo cobro.',
      );
      if (guardado == null) return;

      final estado = guardado.estado;
      final pideCodigo = const {
        'pin_requerido',
        'pin_incorrecto',
        'demasiados_intentos',
        'sin_codigo',
      }.contains(estado);
      if (!pideCodigo) {
        try {
          await almacen?.quitar(solicitud['p_operacion']);
        } catch (e) {
          AppLogger.error(
              'AbonarController', 'No se pudo quitar el abono pendiente', e);
        }
      }
      if (isClosed || selectedClient.value?.id != clienteId) return;
      _limpiarAutorizacion();
      codigoPendiente.value = pideCodigo;
      if (pideCodigo) {
        final aviso = switch (estado) {
          'demasiados_intentos' => 'Demasiados intentos. Espera unos minutos.',
          'sin_codigo' => 'Pide al encargado que configure su código.',
          _ => 'Pide al encargado su código para confirmar el abono pendiente.',
        };
        _showSnackbar('Falta autorización', aviso, isError: true);
        return;
      }

      _pendiente.value = null;
      if (estado == 'cliente_no_disponible') {
        clearSelection();
        _showSnackbar('Cliente no disponible', 'Vuelve a buscar al cliente.',
            isError: true);
        return;
      }
      if (estado == 'precios_cambiaron') {
        await refrescar();
        if (isClosed || selectedClient.value?.id != clienteId) return;
        selectedClient.value =
            _allClients.firstWhereOrNull((c) => c.id == clienteId) ?? client;
        _modoInicial();
        _showSnackbar('Revisa el cobro',
            'El precio o la inscripción cambió. Confirma el monto actualizado.',
            isError: true);
        return;
      }

      if (Get.isRegistered<IngresosController>()) {
        IngresosController.refreshIngresosGlobally();
      }
      selectedClient.value = client.copyWith(
        expirationDate: guardado.vence,
        lastPaymentDate: guardado.pagado,
        isActive: true,
      );
      if (alTerminar != AlTerminarAbono.abonarOtro) {
        Get.back();
        _showSnackbar('Listo', 'Abono registrado para ${client.name}');
        return;
      }
      isSuccess.value = true;
      _showSnackbar('Éxito', 'Abono registrado correctamente');
    } catch (e) {
      AppLogger.error('AbonarController', 'No se pudo registrar el abono', e);
      _showSnackbar('Error', 'No se pudo confirmar el abono. Intenta de nuevo.',
          isError: true);
    } finally {
      isLoading.value = false;
    }
  }

  (Map<String, dynamic>?, String?) _prepararAbono(String clienteId) {
    final falta = faltaParaCobrar;
    if (falta != null ||
        !totalAmount.isFinite ||
        durationValue.value > 100000) {
      return (null, falta ?? 'El monto o el periodo no es válido.');
    }
    if (!isPrecioFijo.value && necesitaCodigoParaLibre && _pin == null) {
      return (null, 'Para un abono libre, pide al encargado su código.');
    }
    return (
      {
        'p_operacion': const Uuid().v4(),
        'p_cliente': clienteId,
        'p_periodo': durationType.value,
        'p_cantidad': durationValue.value,
        'p_fijo': isPrecioFijo.value,
        'p_precio': isPrecioFijo.value ? configuredPrice : montoLibre.value,
        'p_cobrar_inscripcion': cobrarInscripcion.value,
        'p_inscripcion': inscripcionACobrar,
        'p_metodo': paymentMethod.value,
        'p_referencia': usaReferenciaPago ? referenciaParaGuardar : null,
      },
      null
    );
  }

  void _showSnackbar(String title, String message, {bool isError = false}) {
    if (Get.context != null) {
      ScaffoldMessenger.of(Get.context!).showSnackBar(
        SnackBar(
          content: Text('$title: $message'),
          backgroundColor: isError ? Colors.red : Colors.green,
          duration: const Duration(seconds: 3),
        ),
      );
    }
  }
}
