import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:gymads/app/core/utils/app_logger.dart';

import 'permisos_escritorio.dart';

/// Qué pasó con una tarjeta en el lector.
enum ResultadoPase {
  entrada,
  salida,
  vencida,
  inactiva,
  noRegistrada,
  registroSinConfirmar,
}

const tituloRegistroSinConfirmar = 'Acceso sin confirmar';
const mensajeRegistroSinConfirmar =
    'No se pudo confirmar el registro. Espera unos segundos y vuelve a pasar la tarjeta.';

/// Título y texto de la notificación de un pase.
///
/// Sin el número de la tarjeta ni el del cliente: la notificación puede verse
/// en la pantalla bloqueada.
({String titulo, String cuerpo}) avisoDePase(
  ResultadoPase resultado, {
  String? nombre,
  int? diasRestantes,
}) {
  final quien = (nombre ?? '').trim().isEmpty ? 'Cliente' : nombre!.trim();
  switch (resultado) {
    case ResultadoPase.entrada:
      return (titulo: '$quien entró', cuerpo: _textoDias(diasRestantes));
    case ResultadoPase.salida:
      return (titulo: '$quien salió', cuerpo: _textoDias(diasRestantes));
    case ResultadoPase.vencida:
      return (titulo: 'Acceso denegado: $quien', cuerpo: 'Membresía vencida');
    case ResultadoPase.inactiva:
      return (titulo: 'Acceso denegado: $quien', cuerpo: 'Membresía inactiva');
    case ResultadoPase.noRegistrada:
      return (
        titulo: 'Tarjeta no registrada',
        cuerpo: 'Regístrala en Clientes para darle acceso',
      );
    case ResultadoPase.registroSinConfirmar:
      return (
        titulo: tituloRegistroSinConfirmar,
        cuerpo: mensajeRegistroSinConfirmar,
      );
  }
}

String _textoDias(int? dias) {
  if (dias == null) return 'Acceso registrado';
  if (dias == 1) return 'Le queda 1 día';
  return 'Le quedan $dias días';
}

/// Notificaciones del sistema (como las de un mensaje) para los pases del
/// lector cuando la app está en segundo plano. En primer plano se usan los
/// avisos de la propia app.
class AvisosSistema {
  AvisosSistema._();

  static final _plugin = FlutterLocalNotificationsPlugin();
  static bool _listo = false;
  static int _siguienteId = 1;

  static const _canal = AndroidNotificationChannel(
    'pases_lector',
    'Pases del lector',
    description: 'Quién entra, sale o es rechazado en el lector mientras '
        'usas otra app.',
    importance: Importance.high,
  );

  static bool get _soportado =>
      !kIsWeb &&
      (Platform.isAndroid ||
          Platform.isIOS ||
          Platform.isMacOS ||
          Platform.isWindows ||
          Platform.isLinux);

  /// Prepara las notificaciones. No pide permiso: eso se hace solo en el
  /// teléfono que atiende el lector ([pedirPermiso]).
  static Future<void> init() async {
    if (!_soportado || _listo) return;
    try {
      await _plugin.initialize(
        settings: InitializationSettings(
          android: const AndroidInitializationSettings('ic_notificacion'),
          iOS: const DarwinInitializationSettings(
            requestAlertPermission: false,
            requestSoundPermission: false,
            requestBadgePermission: false,
          ),
          macOS: const DarwinInitializationSettings(
              requestAlertPermission: false,
              requestSoundPermission: false,
              requestBadgePermission: false),
          windows: const WindowsInitializationSettings(
              appName: 'GymOne',
              appUserModelId: 'GymOne.Desktop',
              guid: 'c4528774-85b5-4dd4-9c45-47b9d4a7e292'),
          // Linux no pide permiso: se muestran por el servicio del escritorio.
          linux: LinuxInitializationSettings(
              defaultActionName: 'Abrir GymOne',
              defaultIcon: AssetsLinuxIcon('assets/images/logo_app.png')),
        ),
      );
      await _plugin
          .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>()
          ?.createNotificationChannel(_canal);
      _listo = true;
    } catch (e) {
      AppLogger.error('AvisosSistema', 'No se pudieron preparar', e);
    }
  }

  /// Pide permiso para mostrar notificaciones (Android 13+ e iOS). Si la
  /// persona ya contestó, el sistema no vuelve a preguntar.
  static Future<void> pedirPermiso() async {
    if (!_soportado) return;
    await init();
    try {
      if (Platform.isAndroid) {
        await _plugin
            .resolvePlatformSpecificImplementation<
                AndroidFlutterLocalNotificationsPlugin>()
            ?.requestNotificationsPermission();
      } else if (Platform.isMacOS) {
        // El aviso de macOS puede quedar pendiente fuera de la app. El canal
        // nativo solicita y consulta sin esperar a que se conteste ese aviso.
        await PermisosEscritorio.consultar('notificaciones',
            pedir: true, tiempoLimite: const Duration(seconds: 8));
      } else if (Platform.isIOS) {
        await _plugin
            .resolvePlatformSpecificImplementation<
                IOSFlutterLocalNotificationsPlugin>()
            ?.requestPermissions(alert: true, sound: true);
      }
    } catch (e) {
      AppLogger.error('AvisosSistema', 'No se pudo pedir el permiso', e);
    }
  }

  /// Avisa de un pase con una notificación del sistema.
  static Future<void> mostrarPase(
    ResultadoPase resultado, {
    String? nombre,
    int? diasRestantes,
  }) async {
    if (!_listo) return;
    final aviso =
        avisoDePase(resultado, nombre: nombre, diasRestantes: diasRestantes);
    try {
      await _plugin.show(
        id: _siguienteId++,
        title: aviso.titulo,
        body: aviso.cuerpo,
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
            _canal.id,
            _canal.name,
            channelDescription: _canal.description,
            importance: Importance.high,
            priority: Priority.high,
            icon: 'ic_notificacion',
          ),
          iOS: const DarwinNotificationDetails(
            presentAlert: true,
            presentBanner: true,
            presentList: true,
            presentSound: true,
          ),
          macOS: const DarwinNotificationDetails(
              presentAlert: true, presentSound: true),
          windows: const WindowsNotificationDetails(),
          linux: const LinuxNotificationDetails(
              urgency: LinuxNotificationUrgency.normal),
        ),
      );
    } catch (e) {
      AppLogger.error('AvisosSistema', 'No se pudo mostrar la notificación', e);
    }
  }
}
