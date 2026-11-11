import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:gymads/core/theme/app_colors.dart';

import '../../../core/widgets/centrado_desplazable.dart';
import '../../../routes/app_pages.dart';
import '../controllers/auth_controller.dart';

class LoginView extends GetView<AuthController> {
  const LoginView({super.key});

  @override
  Widget build(BuildContext context) {
    final colores = context.colores;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: Theme.of(context).brightness == Brightness.dark
          ? SystemUiOverlayStyle.light
          : SystemUiOverlayStyle.dark,
      child: Scaffold(
        backgroundColor: colores.tarjetaAcceso,
        body: SafeArea(
          child: LayoutBuilder(
            builder: (context, limites) {
              final ventana = MediaQuery.sizeOf(context);
              final dosColumnas = limites.maxWidth >= 960 ||
                  (limites.maxWidth >= 760 && ventana.width > ventana.height);
              final compacto = dosColumnas && ventana.height < 500;
              final formulario = _FormularioAcceso(
                controller: controller,
                compacto: compacto,
              );
              if (!dosColumnas) {
                return CentradoDesplazable(
                  padding: const EdgeInsets.fromLTRB(24, 32, 24, 32),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 440),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const _MarcaGymOne(),
                        const SizedBox(height: 32),
                        formulario,
                      ],
                    ),
                  ),
                );
              }

              return Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    flex: 9,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: colores.fondoAcceso,
                        border: Border(right: BorderSide(color: colores.borde)),
                      ),
                      child: CentradoDesplazable(
                        padding:
                            EdgeInsets.all(limites.maxWidth >= 1100 ? 56 : 28),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 440),
                          child: _PanelGymOne(detallado: ventana.height >= 650),
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    flex: 11,
                    child: CentradoDesplazable(
                      padding: EdgeInsets.symmetric(
                        horizontal: 32,
                        vertical: compacto ? 16 : 28,
                      ),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 440),
                        child: formulario,
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _MarcaGymOne extends StatelessWidget {
  const _MarcaGymOne();

  @override
  Widget build(BuildContext context) {
    final colores = context.colores;
    final texto = Theme.of(context).textTheme;
    return Wrap(
      spacing: 12,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Image.asset(
          'assets/images/logo_app.png',
          width: 44,
          height: 44,
          excludeFromSemantics: true,
          filterQuality: FilterQuality.medium,
        ),
        Text(
          'GYMONE',
          style: texto.titleLarge?.copyWith(
            color: colores.contraste,
            fontWeight: FontWeight.w800,
            letterSpacing: 1,
          ),
        ),
      ],
    );
  }
}

class _PanelGymOne extends StatelessWidget {
  const _PanelGymOne({required this.detallado});

  final bool detallado;

  @override
  Widget build(BuildContext context) {
    final colores = context.colores;
    final texto = Theme.of(context).textTheme;
    final contenido = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _MarcaGymOne(),
        SizedBox(height: detallado ? 48 : 24),
        Text(
          'Gestión de gimnasios',
          style: (detallado ? texto.displayMedium : texto.headlineMedium)
              ?.copyWith(
            color: colores.contraste,
            fontWeight: FontWeight.w800,
            letterSpacing: detallado ? -2 : -0.8,
            height: 1.08,
          ),
        ),
        const SizedBox(height: 12),
        Text(
          'Para recepción y administración.',
          style: texto.bodyLarge?.copyWith(
            color: colores.textSecondary,
            height: 1.5,
          ),
        ),
        if (detallado) ...[
          const SizedBox(height: 36),
          for (final (icono, etiqueta) in const [
            (Icons.people_alt_outlined, 'Clientes y membresías'),
            (Icons.receipt_long_outlined, 'Cobros y ventas'),
            (Icons.badge_outlined, 'Registro de accesos'),
          ]) ...[
            Divider(height: 1, color: colores.borde),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: Row(
                children: [
                  Icon(icono, size: 21, color: colores.titleColor),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Text(
                      etiqueta,
                      style: texto.titleSmall?.copyWith(
                        color: colores.textPrimary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          Divider(height: 1, color: colores.borde),
        ],
      ],
    );

    if (MediaQuery.disableAnimationsOf(context)) return contenido;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
      child: contenido,
      builder: (context, avance, child) => Opacity(
        opacity: avance,
        child: Transform.translate(
          offset: Offset(0, (1 - avance) * 8),
          child: child,
        ),
      ),
    );
  }
}

class _FormularioAcceso extends StatelessWidget {
  const _FormularioAcceso({required this.controller, required this.compacto});

  final AuthController controller;
  final bool compacto;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final colores = context.colores;
    final oscuro = tema.brightness == Brightness.dark;
    final bordeControl = colores.textSecondary.withValues(
      alpha: oscuro ? 0.58 : 0.78,
    );
    const radio = BorderRadius.all(Radius.circular(12));
    const forma = RoundedRectangleBorder(borderRadius: radio);
    final bordeCampo = OutlineInputBorder(
      borderRadius: radio,
      borderSide: BorderSide(color: bordeControl),
    );
    final accionPrincipal = FilledButton.styleFrom(
      minimumSize: const Size(0, 48),
      visualDensity: VisualDensity.standard,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      shape: forma,
    );
    final accionSecundaria = OutlinedButton.styleFrom(
      minimumSize: const Size(0, 48),
      visualDensity: VisualDensity.standard,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      foregroundColor: colores.contraste,
      shape: forma,
    ).copyWith(
      side: WidgetStateProperty.resolveWith(
        (estados) => estados.contains(WidgetState.focused)
            ? BorderSide(color: colores.titleColor, width: 2)
            : BorderSide(color: bordeControl),
      ),
    );
    return AutofillGroup(
      onDisposeAction: AutofillContextAction.cancel,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(
              'Iniciar sesión',
              style: (compacto
                      ? tema.textTheme.headlineSmall
                      : tema.textTheme.headlineLarge)
                  ?.copyWith(
                color: colores.contraste,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.8,
                height: 1.12,
              ),
            ),
          ),
          if (!compacto) ...[
            const SizedBox(height: 8),
            Text(
              'Usa la cuenta de tu gimnasio.',
              style: tema.textTheme.bodyLarge?.copyWith(
                color: colores.textSecondary,
                height: 1.4,
              ),
            ),
          ],
          SizedBox(height: compacto ? 12 : 24),
          TextField(
            controller: controller.emailController,
            keyboardType: TextInputType.emailAddress,
            textInputAction: TextInputAction.next,
            autocorrect: false,
            autofillHints: const [AutofillHints.username],
            decoration: InputDecoration(
              labelText: 'Correo electrónico',
              enabledBorder: bordeCampo,
            ),
            onChanged: (_) => controller.clearError(),
          ),
          SizedBox(height: compacto ? 8 : 14),
          Obx(() {
            final oculta = controller.obscurePassword.value;
            return TextField(
              controller: controller.passwordController,
              obscureText: oculta,
              textInputAction: TextInputAction.done,
              autocorrect: false,
              enableSuggestions: false,
              autofillHints: const [AutofillHints.password],
              decoration: InputDecoration(
                labelText: 'Contraseña',
                enabledBorder: bordeCampo,
                suffixIcon: IconButton(
                  tooltip: oculta ? 'Mostrar contraseña' : 'Ocultar contraseña',
                  icon: Icon(
                    oculta
                        ? Icons.visibility_off_outlined
                        : Icons.visibility_outlined,
                  ),
                  onPressed: controller.togglePasswordVisibility,
                ),
              ),
              onChanged: (_) => controller.clearError(),
              onSubmitted: (_) => controller.login(),
            );
          }),
          Obx(() {
            final error = controller.errorMessage.value;
            return error == null
                ? const SizedBox.shrink()
                : Padding(
                    padding: const EdgeInsets.only(top: 14),
                    child: _ErrorAcceso(mensaje: error),
                  );
          }),
          SizedBox(height: compacto ? 10 : 18),
          Obx(() {
            final cargando = controller.isLoading.value &&
                !controller.waitingForGoogle.value;
            return FilledButton(
              style: accionPrincipal,
              onPressed: cargando ? null : controller.login,
              child: cargando
                  ? Semantics(
                      liveRegion: true,
                      label: 'Iniciando sesión',
                      child: const SizedBox.square(
                        dimension: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    )
                  : const Text('Entrar con correo'),
            );
          }),
          Padding(
            padding: EdgeInsets.symmetric(vertical: compacto ? 4 : 14),
            child: Row(
              children: [
                const Expanded(child: Divider()),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child:
                      Text('o', style: TextStyle(color: colores.textSecondary)),
                ),
                const Expanded(child: Divider()),
              ],
            ),
          ),
          Obx(() {
            final esperando = controller.waitingForGoogle.value;
            return OutlinedButton.icon(
              style: accionSecundaria,
              onPressed: esperando
                  ? controller.cancelGoogleSignIn
                  : controller.isLoading.value
                      ? null
                      : controller.loginWithGoogle,
              icon: ClipRRect(
                borderRadius: BorderRadius.circular(3),
                child: Image.asset(
                  'assets/images/google_logo.png',
                  width: 18,
                  height: 18,
                  excludeFromSemantics: true,
                ),
              ),
              label: Text(
                esperando
                    ? 'Cancelar inicio con Google'
                    : 'Continuar con Google',
                textAlign: TextAlign.center,
              ),
            );
          }),
          SizedBox(height: compacto ? 8 : 10),
          OutlinedButton.icon(
            style: accionSecundaria,
            onPressed: () => Get.toNamed(Routes.STAFF_CODE),
            icon: const Icon(Icons.badge_outlined, size: 18),
            label: const Text('Entrar como staff', textAlign: TextAlign.center),
          ),
          SizedBox(height: compacto ? 4 : 14),
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                '¿No tienes cuenta?',
                style: tema.textTheme.bodyMedium?.copyWith(
                  color: colores.textSecondary,
                ),
              ),
              TextButton(
                style: TextButton.styleFrom(
                  minimumSize: const Size(0, 48),
                  foregroundColor: colores.titleColor,
                ),
                onPressed: () => Get.toNamed(Routes.REGISTER),
                child: const Text('Crear cuenta'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ErrorAcceso extends StatelessWidget {
  const _ErrorAcceso({required this.mensaje});

  final String mensaje;

  @override
  Widget build(BuildContext context) {
    final oscuro = Theme.of(context).brightness == Brightness.dark;
    final color = oscuro ? const Color(0xFFFFB4AC) : const Color(0xFF9C241D);
    return Semantics(
      liveRegion: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: color.withValues(alpha: oscuro ? 0.10 : 0.06),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Icon(Icons.error_outline, color: color, size: 20),
              const SizedBox(width: 10),
              Expanded(child: Text(mensaje, style: TextStyle(color: color))),
            ],
          ),
        ),
      ),
    );
  }
}
