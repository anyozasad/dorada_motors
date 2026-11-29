import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../services/api_service.dart';
import '../services/api_server_address.dart';
import '../services/local_store.dart';
import '../theme/app_theme.dart';
import '../widgets/ui_motion.dart';
import 'register_screen.dart';
import 'admin_mobile_screen.dart';
import 'admin_offline_login_screen.dart';
import 'local_customer_screen.dart';

class LoginScreen extends StatefulWidget {
  final VoidCallback onAuthenticated;
  final VoidCallback onGuest;
  final VoidCallback? onAdminAuthenticated;

  const LoginScreen({
    super.key,
    required this.onAuthenticated,
    required this.onGuest,
    this.onAdminAuthenticated,
  });

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _loading = false;
  bool _hidePassword = true;

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  // Si el usuario ya configuró la API, el registro y la autenticación
  // normales utilizan PHP/MySQL. Solo se usa SQLite sin servidor configurado.
  bool get _usaCuentaLocal =>
      !kIsWeb &&
      defaultTargetPlatform == TargetPlatform.android &&
      ApiService.requiereConfigurarServidorEnAndroid;

  Future<void> _login() async {
    if (_usaCuentaLocal) {
      if (_emailController.text.trim().isEmpty || _passwordController.text.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Completa correo y contraseña.')),
        );
        return;
      }
      await _openClienteLocal(
        correoInicial: _emailController.text,
        claveInicial: _passwordController.text,
      );
      return;
    }
    await _loginServidor();
  }

  Future<void> _loginServidor() async {
    if (ApiService.requiereConfigurarServidorEnAndroid) {
      await _configurarServidor();
      if (ApiService.requiereConfigurarServidorEnAndroid) return;
    }
    if (!mounted) return;
    if (_emailController.text.trim().isEmpty || _passwordController.text.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Completa correo y contraseña.')),
      );
      return;
    }

    setState(() => _loading = true);

    try {
      final response = await ApiService.iniciarSesion(
        correo: _emailController.text,
        contrasena: _passwordController.text,
      );

      final datosUsuario = response['usuario'];
      if (response['estado'] != true || datosUsuario is! Map) {
        throw StateError('No se pudo verificar la cuenta en MySQL.');
      }
      final usuario = Map<String, dynamic>.from(datosUsuario);
      final id = int.tryParse(usuario['id_usuario']?.toString() ?? '') ?? 0;
      final token = response['token']?.toString() ?? '';
      if (id <= 0 || token.isEmpty) {
        throw StateError('Inicio de sesión incompleto. '
            'Verifica la conexión con PHP/MySQL.');
      }
      final nombre = [
        usuario['nombres']?.toString() ?? '',
        usuario['apellidos']?.toString() ?? '',
      ].where((e) => e.trim().isNotEmpty).join(' ').trim();

      await LocalStore.saveSession(
        userId: id,
        name: nombre.isEmpty ? 'Usuario' : nombre,
        email: usuario['correo']?.toString() ?? _emailController.text.trim(),
        token: token,
      );

      if (!mounted) return;
      setState(() => _loading = false);
      widget.onAuthenticated();
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      final mensaje = e.toString().replaceFirst('Exception: ', '');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(mensaje)),
      );
    }
  }

  Future<void> _openClienteLocal({
    bool registro = false,
    String? correoInicial,
    String? claveInicial,
  }) async {
    if (!mounted) return;
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => LocalCustomerScreen(
        registrarInicialmente: registro,
        correoInicial: correoInicial,
        claveInicial: claveInicial,
      ),
    ));
    // El comprador pudo configurar MySQL durante la sesión local.
    // Actualizar el destino de los botones al volver al login.
    if (mounted) setState(() {});
  }

  Future<void> _openAdmin() async {
    if (!mounted) return;
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => const AdminOfflineLoginScreen(),
    ));
  }

  Future<void> _openAdminServidor() async {
    if (ApiService.requiereConfigurarServidorEnAndroid) {
      await _configurarServidor();
      if (ApiService.requiereConfigurarServidorEnAndroid || !mounted) return;
    }
    if (!mounted) return;
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => AdminMobileLoginScreen(
        onAuthenticated: () {
          Navigator.of(context).pop();
          widget.onAdminAuthenticated?.call();
        },
      ),
    ));
  }

  Future<void> _openRegister() async {
    if (_usaCuentaLocal) {
      await _openClienteLocal(registro: true);
      return;
    }
    // En un teléfono real no debe registrarse contra 10.0.2.2
    // (dirección exclusiva del emulador Android).
    if (ApiService.requiereConfigurarServidorEnAndroid) {
      await _configurarServidor();
      if (ApiService.requiereConfigurarServidorEnAndroid || !mounted) return;
    }
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => RegisterScreen(
          onRegistered: () {
            Navigator.of(context).pop();
            widget.onAuthenticated();
          },
        ),
      ),
    );
  }

  Future<void> _configurarServidor() async {
    final guardada = await LocalStore.getApiBaseUrl();
    if (!mounted) return;
    final actual = guardada?.trim().isNotEmpty == true
        ? guardada!
        : (ApiService.requiereConfigurarServidorEnAndroid
            ? ''
            : ApiService.baseUrl);
    var direccionIngresada = actual;

    final nueva = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Conectar con Dorada Motors'),
        content: SizedBox(
          width: 440,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
              const Text(
                'Para XAMPP: conecta tu Samsung al mismo Wi-Fi que la PC '
                'y escribe su IP (ej. 192.168.1.10). '
                'Para un servidor público, escribe su URL HTTPS, por ejemplo '
                'https://tu-dominio.com/tec/dorada_api. '
                'Los datos se guardarán en MySQL del servidor elegido.',
              ),
              const SizedBox(height: 14),
              TextFormField(
                initialValue: direccionIngresada,
                onChanged: (valor) => direccionIngresada = valor,
                keyboardType: TextInputType.url,
                decoration: const InputDecoration(
                  labelText: 'Dirección de la API PHP',
                  hintText: 'http://192.168.1.10/dorada_api',
                  prefixIcon: Icon(Icons.dns_outlined),
                ),
              ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, direccionIngresada.trim()),
            child: const Text('Probar conexión'),
          ),
        ],
      ),
    );
    if (!mounted || nueva == null) return;

    late final String normalizada;
    try {
      normalizada = ApiServerAddress.normalizar(nueva);
      if (normalizada.isEmpty) {
        throw const FormatException('Escribe la IP Wi-Fi de tu computadora.');
      }
    } on FormatException catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.message)),
      );
      return;
    }

    final anterior = await LocalStore.getApiBaseUrl();
    ApiService.configurarServidor(normalizada);
    try {
      await ApiService.comprobarConexionBackend();
      await ApiService.obtenerProductos();
      await LocalStore.saveApiBaseUrl(normalizada);
      if (!mounted) return;
      setState(() {});
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text(
          'Servidor conectado. Ahora las cuentas se registran en MySQL.',
        )),
      );
    } catch (e) {
      ApiService.configurarServidor(anterior);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('No conecta con la API: ${e.toString().replaceFirst('Exception: ', '')}')),
      );
    }
  }

  Future<void> _forgotPassword() async {
    var correoIngresado = _emailController.text.trim();
    final formKey = GlobalKey<FormState>();
    final correo = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        icon: const Icon(
          Icons.lock_reset_rounded,
          color: AppColors.goldDark,
          size: 42,
        ),
        title: const Text('Recuperar contraseña'),
        content: Form(
          key: formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Ingresa el correo registrado. El administrador recibirá una solicitud y deberá verificar tu identidad antes de restablecer la contraseña.',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 18),
              TextFormField(
                initialValue: correoIngresado,
                onChanged: (valor) => correoIngresado = valor,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(
                  labelText: 'Correo electrónico',
                  prefixIcon: Icon(Icons.mail_outline),
                ),
                validator: (valor) {
                  final dato = valor?.trim() ?? '';
                  return dato.contains('@') && dato.contains('.')
                      ? null : 'Ingresa un correo válido';
                },
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () {
              if (formKey.currentState?.validate() ?? false) {
                Navigator.pop(dialogContext, correoIngresado.trim());
              }
            },
            child: const Text('Enviar solicitud'),
          ),
        ],
      ),
    );
    if (!mounted || correo == null) return;

    try {
      await ApiService.solicitarRecuperacion(correo);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Solicitud recibida'),
          content: const Text(
            'Si existe una cuenta activa con ese correo, la solicitud quedó registrada para el administrador. El restablecimiento requiere comprobar tu identidad; no se envían contraseñas automáticamente.',
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Entendido'),
            ),
          ],
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: Stack(
        children: [
          const Positioned.fill(child: _PremiumLoginBackground()),
          SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(18, 28, 18, 24),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 470),
                  child: Column(
                    children: [
                      RevealOnMount(child: _brandHeader()),
                      const SizedBox(height: 22),
                      RevealOnMount(
                        delay: const Duration(milliseconds: 90),
                        child: _loginCard(),
                      ),
                      const SizedBox(height: 22),
                      RevealOnMount(
                        delay: const Duration(milliseconds: 180),
                        child: _benefitsPanel(),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _brandHeader() {
    return Column(
      children: [
        TweenAnimationBuilder<double>(
          tween: Tween(begin: .92, end: 1),
          duration: const Duration(milliseconds: 650),
          curve: Curves.easeOutBack,
          builder: (context, value, child) => Transform.scale(
            scale: value,
            child: child,
          ),
          child: Container(
          width: 108,
          height: 108,
          padding: const EdgeInsets.all(5),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(30),
            border: Border.all(color: Colors.white, width: 2),
            boxShadow: [
              BoxShadow(
                color: AppColors.navy.withValues(alpha: .16),
                blurRadius: 28,
                offset: const Offset(0, 13),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(25),
            child: Image.asset(
              'assets/imagenes/logo_adn_imports.png',
              fit: BoxFit.cover,
            ),
          ),
        ),
        ),
        const SizedBox(height: 16),
        RichText(
          textAlign: TextAlign.center,
          text: const TextSpan(
            style: TextStyle(
              fontSize: 30,
              fontWeight: FontWeight.w900,
              letterSpacing: .3,
              color: AppColors.navy,
              height: 1.05,
            ),
            children: [
              TextSpan(text: 'DORADA '),
              TextSpan(
                text: 'MOTORS',
                style: TextStyle(color: AppColors.goldDark),
              ),
            ],
          ),
        ),
        const SizedBox(height: 7),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 24,
              height: 2,
              decoration: BoxDecoration(
                color: AppColors.gold,
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            const SizedBox(width: 8),
            const Flexible(
              child: Text(
                "ADN Import's • Repuestos para moto y motokar",
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: AppColors.muted,
                  fontWeight: FontWeight.w600,
                  fontSize: 13,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Container(
              width: 24,
              height: 2,
              decoration: BoxDecoration(
                color: AppColors.gold,
                borderRadius: BorderRadius.circular(10),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _loginCard() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(22, 28, 22, 22),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(30),
        border: Border.all(color: Colors.white),
        boxShadow: [
          BoxShadow(
            color: AppColors.navy.withValues(alpha: .12),
            blurRadius: 34,
            offset: const Offset(0, 16),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Transform.translate(
              offset: const Offset(0, -49),
              child: Container(
                width: 72,
                height: 72,
                decoration: BoxDecoration(
                  color: Colors.white,
                  shape: BoxShape.circle,
                  border: Border.all(color: AppColors.goldSoft, width: 4),
                  boxShadow: [
                    BoxShadow(
                      color: AppColors.navy.withValues(alpha: .10),
                      blurRadius: 18,
                      offset: const Offset(0, 8),
                    ),
                  ],
                ),
                child: const Icon(
                  Icons.person_outline_rounded,
                  size: 38,
                  color: AppColors.goldDark,
                ),
              ),
            ),
          ),
          Transform.translate(
            offset: const Offset(0, -32),
            child: const Column(
              children: [
                Text(
                  'Bienvenido',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 27,
                    fontWeight: FontWeight.w900,
                    color: AppColors.navy,
                  ),
                ),
                SizedBox(height: 6),
                Text(
                  'Ingresa a tu cuenta para continuar.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: AppColors.muted,
                    fontSize: 14,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
          Transform.translate(
            offset: const Offset(0, -18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: _emailController,
                  keyboardType: TextInputType.emailAddress,
                  textInputAction: TextInputAction.next,
                  autofillHints: const [AutofillHints.email],
                  decoration: _fieldDecoration(
                    label: 'Correo electrónico',
                    icon: Icons.mail_outline_rounded,
                  ),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: _passwordController,
                  obscureText: _hidePassword,
                  autofillHints: const [AutofillHints.password],
                  onSubmitted: (_) => _login(),
                  decoration: _fieldDecoration(
                    label: 'Contraseña',
                    icon: Icons.lock_outline_rounded,
                  ).copyWith(
                    suffixIcon: IconButton(
                      tooltip: _hidePassword ? 'Mostrar contraseña' : 'Ocultar contraseña',
                      onPressed: () => setState(() => _hidePassword = !_hidePassword),
                      icon: Icon(
                        _hidePassword
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined,
                      ),
                    ),
                  ),
                ),
                if (!_usaCuentaLocal)
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton(
                      onPressed: _forgotPassword,
                      child: const Text('¿Olvidaste tu contraseña?'),
                    ),
                  ),
                const SizedBox(height: 4),
                if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Text(
                      _usaCuentaLocal
                          ? 'SIN SERVIDOR: esta cuenta será local (SQLite). '
                              'No se enviará a MySQL.'
                          : 'SERVIDOR CONFIGURADO: la cuenta usará PHP/MySQL.',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.muted,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                SizedBox(
                  height: 57,
                  child: FilledButton(
                    onPressed: _loading ? null : _login,
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.navy,
                      foregroundColor: Colors.white,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(17),
                      ),
                    ),
                    child: _loading
                        ? const SizedBox(
                            width: 22,
                            height: 22,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(Icons.login_rounded, color: AppColors.gold),
                              SizedBox(width: 10),
                              Text(
                                'INICIAR SESIÓN',
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w900,
                                  letterSpacing: .6,
                                ),
                              ),
                            ],
                          ),
                  ),
                ),
                const SizedBox(height: 18),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Flexible(
                      child: Text(
                        '¿No tienes una cuenta?',
                        style: TextStyle(color: AppColors.muted),
                      ),
                    ),
                    const SizedBox(width: 4),
                    TextButton(
                      onPressed: _openRegister,
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 5),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      child: const Text(
                        'Crear cuenta',
                        style: TextStyle(
                          color: AppColors.goldDark,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    const Expanded(child: Divider()),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Text(
                        'O CONTINÚA COMO',
                        style: TextStyle(
                          color: AppColors.muted.withValues(alpha: .85),
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          letterSpacing: .5,
                        ),
                      ),
                    ),
                    const Expanded(child: Divider()),
                  ],
                ),
                const SizedBox(height: 15),
                SizedBox(
                  height: 54,
                  child: OutlinedButton.icon(
                    onPressed: widget.onGuest,
                    style: OutlinedButton.styleFrom(
                      side: const BorderSide(color: AppColors.navy, width: 1.2),
                      foregroundColor: AppColors.navy,
                      backgroundColor: Colors.white,
                    ),
                    icon: const Icon(Icons.groups_2_outlined),
                    label: const Text(
                      'Continuar como invitado',
                      style: TextStyle(fontWeight: FontWeight.w900),
                    ),
                  ),
                ),
                if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) ...[
                  const SizedBox(height: 11),
                  SizedBox(
                    height: 51,
                    child: FilledButton.icon(
                      onPressed: _loading
                          ? null
                          : (_usaCuentaLocal
                              ? _loginServidor
                              : () => _openClienteLocal()),
                      icon: Icon(_usaCuentaLocal
                          ? Icons.cloud_outlined
                          : Icons.offline_bolt_outlined),
                      label: Text(_usaCuentaLocal
                          ? 'Conectar cuenta a MySQL'
                          : 'Entrar sin conexión · SQLite'),
                    ),
                  ),
                ],
                const SizedBox(height: 11),
                SizedBox(
                  height: 51,
                  child: OutlinedButton.icon(
                    onPressed: _loading
                        ? null
                        : (_usaCuentaLocal ? _openAdmin : _openAdminServidor),
                    icon: Icon(_usaCuentaLocal
                        ? Icons.phone_android_rounded
                        : Icons.admin_panel_settings_outlined),
                    label: Text(_usaCuentaLocal
                        ? 'Dashboard local · SQLite'
                        : 'Dashboard conectado · MySQL'),
                  ),
                ),
                if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) ...[
                  const SizedBox(height: 8),
                  TextButton.icon(
                    onPressed: _loading
                        ? null
                        : (_usaCuentaLocal ? _openAdminServidor : _openAdmin),
                    icon: Icon(_usaCuentaLocal
                        ? Icons.cloud_outlined
                        : Icons.phone_android_rounded, size: 17),
                    label: Text(_usaCuentaLocal
                        ? 'Conectar dashboard a MySQL'
                        : 'Dashboard sin conexión · SQLite'),
                  ),
                ],
                const SizedBox(height: 5),
                TextButton.icon(
                  onPressed: _configurarServidor,
                  icon: const Icon(Icons.settings_ethernet_rounded, size: 17),
                  label: const Text('Configurar conexión con PHP'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  InputDecoration _fieldDecoration({
    required String label,
    required IconData icon,
  }) {
    return InputDecoration(
      hintText: label,
      prefixIcon: Icon(icon, color: AppColors.navy),
      filled: true,
      fillColor: const Color(0xFFF7F8FA),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(17),
        borderSide: const BorderSide(color: AppColors.border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(17),
        borderSide: const BorderSide(color: AppColors.border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(17),
        borderSide: const BorderSide(color: AppColors.gold, width: 1.6),
      ),
    );
  }

  Widget _benefitsPanel() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 18),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [AppColors.navy, AppColors.navySoft],
        ),
        borderRadius: BorderRadius.circular(26),
        boxShadow: [
          BoxShadow(
            color: AppColors.navy.withValues(alpha: .18),
            blurRadius: 25,
            offset: const Offset(0, 12),
          ),
        ],
      ),
      child: Column(
        children: [
          const Wrap(
            alignment: WrapAlignment.center,
            spacing: 10,
            runSpacing: 14,
            children: [
              _BenefitItem(
                icon: Icons.verified_user_outlined,
                title: 'CALIDAD',
                subtitle: 'GARANTIZADA',
              ),
              _BenefitItem(
                icon: Icons.workspace_premium_outlined,
                title: 'MARCAS',
                subtitle: 'ORIGINALES',
              ),
              _BenefitItem(
                icon: Icons.local_shipping_outlined,
                title: 'ENVÍOS',
                subtitle: 'RÁPIDOS',
              ),
              _BenefitItem(
                icon: Icons.support_agent_rounded,
                title: 'SOPORTE',
                subtitle: 'CONFIABLE',
              ),
            ],
          ),
          const SizedBox(height: 17),
          Container(height: 1, color: AppColors.gold.withValues(alpha: .55)),
          const SizedBox(height: 15),
          const Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.star_rounded, color: AppColors.gold, size: 18),
              SizedBox(width: 8),
              Flexible(
                child: Text(
                  'Potencia, calidad y confianza en cada repuesto.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Colors.white,
                    fontStyle: FontStyle.italic,
                    fontSize: 12,
                  ),
                ),
              ),
              SizedBox(width: 8),
              Icon(Icons.star_rounded, color: AppColors.gold, size: 18),
            ],
          ),
        ],
      ),
    );
  }
}

class _PremiumLoginBackground extends StatelessWidget {
  const _PremiumLoginBackground();

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        const Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0xFFFDFDFE), Color(0xFFF3F5F8)],
              ),
            ),
          ),
        ),
        Positioned(
          top: -165,
          left: -80,
          right: -80,
          child: Container(
            height: 265,
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.centerLeft,
                end: Alignment.centerRight,
                colors: [AppColors.navy, Color(0xFF06294A)],
              ),
              borderRadius: BorderRadius.only(
                bottomLeft: Radius.elliptical(320, 90),
                bottomRight: Radius.elliptical(320, 90),
              ),
            ),
          ),
        ),
        Positioned(
          top: 82,
          left: -58,
          child: Icon(
            Icons.two_wheeler_rounded,
            size: 170,
            color: AppColors.navy.withValues(alpha: .045),
          ),
        ),
        Positioned(
          top: 125,
          right: -40,
          child: Icon(
            Icons.local_shipping_outlined,
            size: 155,
            color: AppColors.gold.withValues(alpha: .055),
          ),
        ),
        Positioned(
          top: 97,
          left: 0,
          right: 0,
          child: Container(
            height: 3,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  Colors.transparent,
                  AppColors.gold.withValues(alpha: .9),
                  Colors.transparent,
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _BenefitItem extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;

  const _BenefitItem({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 82,
      child: Column(
        children: [
          Container(
            width: 43,
            height: 43,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: .06),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppColors.gold.withValues(alpha: .25)),
            ),
            child: Icon(icon, color: AppColors.gold, size: 24),
          ),
          const SizedBox(height: 7),
          Text(
            title,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 10,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 1),
          Text(
            subtitle,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: Colors.white70,
              fontSize: 8,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}
