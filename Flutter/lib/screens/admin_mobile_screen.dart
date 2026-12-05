// ignore_for_file: prefer_interpolation_to_compose_strings, curly_braces_in_flow_control_structures, use_null_aware_elements
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:crypto/crypto.dart';

import '../services/api_service.dart';
import '../services/admin_offline_repository.dart';
import '../services/admin_local_backup.dart';
import '../services/archivos_comerciales.dart';
import '../widgets/escaner_producto.dart';
import '../widgets/identidad_tienda.dart';
import '../services/api_server_address.dart';
import '../services/local_store.dart';
import '../services/product_image_url.dart';
import '../theme/app_theme.dart';
import '../widgets/ui_motion.dart';
import '../widgets/confirmar_cierre_sesion.dart';
import '../widgets/product_image.dart';
import '../widgets/dashboard_graficas.dart';
import 'admin_mobile_forms.dart';
import 'admin_mobile_purchase_form.dart';
import 'admin_mobile_order_form.dart';

class AdminMobileApi {
  static const keyToken = 'adm_token';
  static const keyUrl = 'adm_url';
  static const keyId = 'adm_id';
  static const keyRole = 'adm_role';
  static const keyName = 'adm_name';

  /// Retener una venta dudosa después de una pérdida de conexión.
  /// Se reintenta con la misma clave de operación: MySQL solo registra
  /// un pedido, un pago y un descuento de stock.
  static Future<String?> _claveVentaPendiente() async {
    final p = await SharedPreferences.getInstance();
    final id = p.getString(keyId) ?? '';
    final url = p.getString(keyUrl) ?? '';
    if (id.isEmpty || url.isEmpty) return null;
    final huella = sha256.convert(utf8.encode(url)).toString().substring(0, 24);
    return 'adm_venta_pendiente_${huella}_$id';
  }

  static Future<Map<String, dynamic>?> ventaPendiente() async {
    final k = await _claveVentaPendiente();
    if (k == null) return null;
    final p = await SharedPreferences.getInstance();
    final texto = p.getString(k);
    if (texto == null) return null;
    try {
      final decoded = jsonDecode(texto);
      return decoded is Map ? Map<String, dynamic>.from(decoded) : null;
    } catch (_) {
      throw StateError('La venta pendiente está dañada. No la repitas '
          'sin revisar primero el historial de pedidos.');
    }
  }

  static Future<void> guardarVentaPendiente(Map<String, dynamic> venta) async {
    final k = await _claveVentaPendiente();
    if (k == null) {
      throw StateError('Inicia sesión con una cuenta administrativa.');
    }
    final p = await SharedPreferences.getInstance();
    if (p.getString(k) != null) {
      throw StateError('Primero debes verificar la venta pendiente.');
    }
    await p.setString(k, jsonEncode(venta));
  }

  static Future<void> limpiarVentaPendiente() async {
    final k = await _claveVentaPendiente();
    if (k != null) {
      final p = await SharedPreferences.getInstance();
      await p.remove(k);
    }
  }

  static Future<Map<String, String>?> sesion() async {
    final p = await SharedPreferences.getInstance();
    if ((p.getString(keyToken) ?? '').isEmpty ||
        p.getString(keyUrl) != ApiService.baseUrl) return null;
    return {
      'id': p.getString(keyId) ?? '',
      'rol': p.getString(keyRole) ?? '',
      'nombre': p.getString(keyName) ?? '',
    };
  }

  static Future<Map<String, dynamic>> consultar(String vista,
      {Map<String, String> parametros = const {}}) =>
      _request('GET', vista, null, false, parametros);

  static Future<Map<String, dynamic>> operar(Map<String, dynamic> data) =>
      _request('POST', '', data, false);

  static Future<Map<String, dynamic>> _request(String method, String view,
      Map<String, dynamic>? data, bool login,
      [Map<String, String> parametros = const {}]) async {
    final p = await SharedPreferences.getInstance();
    final token = login ? '' : p.getString(keyToken) ?? '';
    if (!login && (token.isEmpty ||
        p.getString(keyUrl) != ApiService.baseUrl)) {
      throw const AdminMobileUnauthorized(
        'Vuelve a iniciar sesión como administrador.');
    }
    final uri = Uri.parse(ApiService.baseUrl + '/admin_movil.php')
        .replace(queryParameters: method == 'GET'
            ? {'vista': view, ...parametros} : null);
    final headers = <String, String>{
      'Accept': 'application/json',
      if (method == 'POST') 'Content-Type': 'application/json',
      if (token.isNotEmpty) 'Authorization': 'Bearer ' + token,
    };
    final http.Response response;
    if (method == 'GET') {
      response = await http.get(uri, headers: headers)
          .timeout(const Duration(seconds: 9));
    } else {
      response = await http.post(uri, headers: headers, body: jsonEncode(data))
          .timeout(const Duration(seconds: 12));
    }
    dynamic decoded;
    try {
      decoded = jsonDecode(response.body);
    } catch (_) {
      throw StateError('No se pudo obtener la información. Inténtalo nuevamente.');
    }
    if (decoded is! Map) throw StateError('No se pudo procesar la respuesta del servicio');
    final result = Map<String, dynamic>.from(decoded);
    if (response.statusCode == 401) {
      throw AdminMobileUnauthorized(
          result['mensaje']?.toString() ?? 'Sesión vencida');
    }
    if (response.statusCode < 200 || response.statusCode >= 300 ||
        result['estado'] != true) {
      throw StateError(result['mensaje']?.toString() ??
          'HTTP ' + response.statusCode.toString());
    }
    return result;
  }


  static Future<String> subirFotografia(XFile foto) async {
    final bytes = await foto.readAsBytes();
    if (bytes.isEmpty || bytes.length > 3 * 1024 * 1024) {
      throw StateError('La fotografía debe pesar menos de 3 MB');
    }
    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString(keyToken) ?? '';
    if (token.isEmpty || prefs.getString(keyUrl) != ApiService.baseUrl) {
      throw const AdminMobileUnauthorized('Inicia sesión como administrador');
    }
    final peticion = http.MultipartRequest('POST',
        Uri.parse(ApiService.baseUrl + '/admin_movil.php'));
    peticion.headers['Accept'] = 'application/json';
    peticion.headers['Authorization'] = 'Bearer ' + token;
    peticion.fields['accion'] = 'imagen_producto';
    peticion.files.add(http.MultipartFile.fromBytes('imagen', bytes,
        filename: foto.name));
    final enviada = await peticion.send().timeout(const Duration(seconds: 25));
    final response = await http.Response.fromStream(enviada);
    dynamic decoded;
    try {
      decoded = jsonDecode(response.body);
    } catch (_) {
      throw StateError('No se pudo leer la respuesta de subida');
    }
    if (decoded is! Map) throw StateError('Respuesta de imagen inválida');
    if (response.statusCode == 401) {
      throw const AdminMobileUnauthorized('Vuelve a iniciar sesión');
    }
    if (response.statusCode != 200 || decoded['estado'] != true) {
      throw StateError(decoded['mensaje']?.toString() ??
          'No se pudo subir la fotografía');
    }
    final ruta = decoded['imagen_url']?.toString() ?? '';
    if (!ruta.startsWith('uploads/productos/')) {
      throw StateError('El servidor no guardó la ruta de imagen');
    }
    return ruta;
  }

  static Future<void> ingresar(String email, String pass) async {
    final r = await _request('POST', '', {
      'accion': 'login', 'correo': email.trim().toLowerCase(),
      'contrasena': pass,
    }, true);
    final u = r['usuario'];
    final token = r['token']?.toString() ?? '';
    if (u is! Map || token.length != 64 ||
        !['Administrador', 'Vendedor', 'Almacen']
            .contains(u['rol_sistema']?.toString())) {
      throw StateError('No se pudo verificar el acceso administrativo');
    }
    final p = await SharedPreferences.getInstance();
    await p.setString(keyToken, token);
    await p.setString(keyUrl, ApiService.baseUrl);
    await p.setString(keyId, u['id_usuario'].toString());
    await p.setString(keyRole, u['rol_sistema'].toString());
    await p.setString(keyName,
        (u['nombres'].toString() + ' ' + u['apellidos'].toString()).trim());
    // Nunca dejar la sesión de comprador abierta al cambiar de rol.
    await LocalStore.logout();
    await LocalStore.clearCart();
    await LocalStore.saveFavorites(<int>{});
  }

  static Future<bool?> verificar() async {
    final local = await sesion();
    if (local == null) return false;
    try {
      final r = await consultar('sesion');
      final u = r['usuario'];
      return u is Map &&
          u['id_usuario'].toString() == local['id'] &&
          u['rol_sistema'].toString() == local['rol'];
    } on AdminMobileUnauthorized {
      return false;
    } catch (_) {
      return null;
    }
  }

  static Future<void> salir() async {
    try {
      await operar({'accion': 'logout'});
    } catch (_) {}
    await limpiar();
  }

  static Future<void> limpiar() async {
    final p = await SharedPreferences.getInstance();
    for (final k in [keyToken, keyUrl, keyId, keyRole, keyName]) {
      await p.remove(k);
    }
  }
}

class AdminMobileUnauthorized implements Exception {
  final String mensaje;
  const AdminMobileUnauthorized(this.mensaje);
  @override
  String toString() => mensaje;
}

class AdminMobileDashboardScreen extends StatefulWidget {
  final VoidCallback onLogout;
  final bool modoLocal;
  const AdminMobileDashboardScreen({super.key, required this.onLogout,
      this.modoLocal = false});
  @override
  State<AdminMobileDashboardScreen> createState() =>
      _AdminMobileDashboardScreenState();
}

class _AdminMobileDashboardScreenState
    extends State<AdminMobileDashboardScreen> {
  String rol = '';
  String nombre = '';
  String vista = 'resumen';
  String filtroRegistros = '';
  int? clienteDirecciones;
  Map<String, dynamic> datos = {};
  bool cargando = true;
  bool guardando = false;
  bool _cerrandoSesion = false;
  bool respaldando = false;
  String? respaldoEstado;
  String? error;
  int _versionCarga = 0;
  String periodoGraficas = 'semana';
  String filtroStock = 'todos';

  Future<Map<String, dynamic>> consultar(String vista,
      {Map<String, String> parametros = const {}}) async {
    if (widget.modoLocal) {
      return AdminOfflineRepository.consultar(vista,
        id: int.tryParse(parametros['id_usuario'] ??
            parametros['id_pedido'] ?? ''), periodo: parametros['periodo']);
    }
    return AdminMobileApi.consultar(vista, parametros: parametros);
  }

  Future<Map<String, dynamic>> operar(Map<String, dynamic> args) async {
    if (widget.modoLocal) return AdminOfflineRepository.operar(args,actor:'Administrador');
    return AdminMobileApi.operar(args);
  }

  bool permitido(String modulo) {
    if (rol == 'Administrador') return true;
    if (rol == 'Vendedor') {
      return ['resumen', 'clientes', 'pedidos', 'pagos', 'reportes']
          .contains(modulo);
    }
    return ['resumen', 'productos', 'inventario', 'proveedores', 'reportes']
        .contains(modulo);
  }

  List<String> get secciones => [
    'resumen',
    if (permitido('productos')) 'productos',
    if (permitido('pedidos')) 'pedidos',
    if (permitido('pagos')) 'pagos',
    'mas',
  ];

  @override
  void initState() {
    super.initState();
    iniciar();
  }

  Future<void> iniciar() async {
    final s = widget.modoLocal ? <String, String>{
      'rol': 'Administrador', 'nombre': 'Administrador',
    } : await AdminMobileApi.sesion();
    if (!mounted) return;
    setState(() {
      rol = s?['rol'] ?? '';
      nombre = s?['nombre'] ?? 'Administración';
    });
    await cargar();
    if (widget.modoLocal) unawaited(_respaldoSilencioso());
  }

  Future<void> cargar() async {
    if (!mounted) return;
    final version = ++_versionCarga;
    final modulo = vista;
    if (modulo == 'mas') {
      setState(() { cargando = false; error = null; });
      return;
    }
    setState(() { cargando = true; error = null; });
    try {
      final r = await consultar(modulo,
          parametros: modulo == 'direcciones' && clienteDirecciones != null
              ? {'id_usuario': clienteDirecciones.toString()}
              : ['reportes','finanzas'].contains(modulo) ? {'periodo': periodoGraficas} : const {});
      if (modulo == 'resumen' && permitido('reportes')) {
        try {
          r['analitica'] = await consultar('reportes',
              parametros: {'periodo': periodoGraficas});
        } catch (_) {
          r['error_analitica'] = true;
        }
      }
      if (!mounted || version != _versionCarga) return;
      setState(() { datos = r; cargando = false; });
    } catch (e) {
      if (!mounted || version != _versionCarga) return;
      setState(() {
        cargando = false;
        error = e.toString().replaceFirst('Bad state: ', '');
      });
    }
  }

  void navegar(String destino) {
    if (guardando || destino == vista) return;
    setState(() { vista = destino; datos = {}; error = null; filtroRegistros = ''; });
    cargar();
  }

  void abrirDirecciones(Map<String, dynamic> cliente) {
    clienteDirecciones = int.tryParse(cliente['id_usuario'].toString());
    navegar('direcciones');
  }

  Future<void> salir() async {
    if (_cerrandoSesion || guardando || !mounted) return;
    _cerrandoSesion = true;
    try {
      if (!await confirmarCierreSesion(context) || !mounted || guardando) return;
      if (widget.modoLocal) {
        Navigator.of(context).pop();
        return;
      }
      await AdminMobileApi.salir();
      if (mounted) widget.onLogout();
    } finally {
      _cerrandoSesion = false;
    }
  }

  Future<bool> ejecutar(Map<String, dynamic> args) async {
    if (guardando) return false;
    setState(() => guardando = true);
    try {
      final r = await operar(args);
      if (!mounted) return true;
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(r['mensaje']?.toString() ??
              (widget.modoLocal ? 'Cambios guardados correctamente' :
              'Cambios actualizados correctamente'))));
      await cargar();
      if (widget.modoLocal) unawaited(_respaldoSilencioso());
      return true;
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString().replaceFirst('Bad state: ', ''))));
      return false;
    } finally {
      if (mounted) setState(() => guardando = false);
    }
  }

  /// El respaldo MySQL es una COPIA verificada, no la fusión de IDs
  /// de ventas y stock local en el dashboard PHP.
  Future<void> _respaldoSilencioso() async {
    if (!widget.modoLocal || respaldando ||
        ApiService.requiereConfigurarServidorEnAndroid) return;
    final sesion = await AdminMobileApi.sesion();
    if (sesion == null || sesion['rol'] != 'Administrador') return;
    respaldando = true;
    try {
      final envio = await AdminMobileApi.operar(
          await AdminLocalBackup.preparar());
      if (mounted && envio['estado'] == true) {
        setState(() => respaldoEstado = 'Copia de seguridad actualizada');
      }
    } catch (_) {
      if (mounted) setState(() =>
          respaldoEstado = 'Copia pendiente · Datos conservados');
    } finally {
      respaldando = false;
    }
  }

  Future<void> _respaldarEnMysql() async {
    if (!widget.modoLocal || respaldando) return;
    final actual = await LocalStore.getApiBaseUrl();
    final urlController = TextEditingController(
      text: actual ?? (ApiService.requiereConfigurarServidorEnAndroid
          ? '' : ApiService.baseUrl));
    final correoController = TextEditingController();
    final claveController = TextEditingController();
    if (!mounted) {
      urlController.dispose();
      correoController.dispose();
      claveController.dispose();
      return;
    }
    final datosDialogo = await showDialog<Map<String, String>>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Guardar copia de seguridad'),
        content: SingleChildScrollView(child: Column(
          mainAxisSize: MainAxisSize.min, children: [
            const Text('Se guardará una copia de productos, clientes, '
                'ventas e inventario. Los registros de esta cuenta '
                'se conservarán y no se modificarán las ventas '
                'ni el stock de la plataforma central.'),
            const SizedBox(height: 12),
            TextField(controller: urlController,
              keyboardType: TextInputType.url,
              decoration: const InputDecoration(
                labelText: 'Dirección del servicio',
                hintText: 'https://tu-dominio.com/dorada_api',
                border: OutlineInputBorder())),
            const SizedBox(height: 12),
            TextField(controller: correoController,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(
                labelText: 'Correo electrónico',
                border: OutlineInputBorder())),
            const SizedBox(height: 12),
            TextField(controller: claveController, obscureText: true,
              decoration: const InputDecoration(
                labelText: 'Contraseña',
                border: OutlineInputBorder())),
          ],
        )),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancelar')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, {
              'url': urlController.text.trim(),
              'correo': correoController.text.trim(),
              'clave': claveController.text,
            }), child: const Text('Guardar copia')),
        ],
      ),
    );
    urlController.dispose();
    correoController.dispose();
    claveController.dispose();
    if (datosDialogo == null || !mounted) return;
    final anterior = ApiService.baseUrl;
    setState(() => respaldando = true);
    var conectado = false;
    try {
      final normalizada = ApiServerAddress.normalizar(
          datosDialogo['url'] ?? '');
      if (normalizada.isEmpty) {
        throw StateError('Ingresa una dirección de servicio válida.');
      }
      final uri = Uri.parse(normalizada);
      final host = uri.host.toLowerCase();
      final ipLocal = host.startsWith('192.168.') ||
          host.startsWith('10.') ||
          RegExp(r'^172\.(1[6-9]|2[0-9]|3[01])\.').hasMatch(host);
      if (uri.scheme != 'https' && !ipLocal) {
        throw StateError('Usa HTTPS fuera de una red Wi-Fi privada.');
      }
      ApiService.configurarServidor(normalizada);
      await ApiService.comprobarConexionBackend();
      final sesion = await AdminMobileApi.sesion();
      if (sesion == null || sesion['rol'] != 'Administrador' ||
          (datosDialogo['correo']?.trim().isNotEmpty ?? false)) {
        if ((datosDialogo['correo'] ?? '').trim().isEmpty ||
            (datosDialogo['clave'] ?? '').isEmpty) {
          throw StateError('Ingresa tus credenciales de administrador '
              'del servidor.');
        }
        await AdminMobileApi.ingresar(
            datosDialogo['correo']!, datosDialogo['clave']!);
      }
      final respuesta = await AdminMobileApi.operar(
          await AdminLocalBackup.preparar());
      if (respuesta['estado'] != true ||
          (respuesta['checksum']?.toString() ?? '').length != 64) {
        throw StateError('No se pudo confirmar la copia de seguridad.');
      }
      await LocalStore.saveApiBaseUrl(normalizada);
      conectado = true;
      if (mounted) {
        setState(() => respaldoEstado =
            'Copia de seguridad guardada');
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Copia de seguridad guardada. '
              'Puedes revisarla desde Datos del celular en el panel administrativo. '
              'Esta copia no cambia el inventario principal.')));
      }
    } catch (e) {
      if (!conectado) ApiService.configurarServidor(anterior);
      if (mounted) {
        setState(() => respaldoEstado =
            'Copia pendiente · Datos conservados');
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(e.toString().replaceFirst('Bad state: ', ''))));
      }
    } finally {
      if (mounted) setState(() => respaldando = false);
    }
  }

  Future<bool> confirmar(String mensaje) async =>
      await showDialog<bool>(context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Confirmar acción'), content: Text(mensaje),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Volver')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Confirmar')),
          ],
        )) == true;

  Future<void> cambiarEstado(Map<String, dynamic> pedido) async {
    final actual = pedido['estado_pedido']?.toString() ?? '';
    final opciones = switch (actual) {
      'Pendiente' => ['Procesando'],
      'Pagado' => ['Procesando', 'Enviado'],
      'Procesando' => ['Enviado'],
      'Enviado' => ['Completado'],
      _ => <String>[],
    };
    if (opciones.isEmpty) return;
    final nuevo = await showDialog<String>(context: context,
      builder: (ctx) => SimpleDialog(
        title: Text('Pedido #' + pedido['id_pedido'].toString()),
        children: [
          for (final item in opciones)
            SimpleDialogOption(onPressed: () => Navigator.pop(ctx, item),
                child: Text('Cambiar a ' + item)),
        ],
      ));
    if (nuevo != null && mounted) {
      await ejecutar({'accion': 'pedido_estado',
        'id_pedido': pedido['id_pedido'], 'estado_pedido': nuevo});
    }
  }

  Future<void> editarProducto([Map<String, dynamic>? producto]) async {
    try {
      final data = await consultar('catalogos');
      if (!mounted) return;
      final categorias = ((data['categorias'] as List?) ?? const [])
          .whereType<Map>().map((x) => Map<String, dynamic>.from(x)).toList();
      final marcas = ((data['marcas'] as List?) ?? const [])
          .whereType<Map>().map((x) => Map<String, dynamic>.from(x)).toList();
      if (categorias.isEmpty || marcas.isEmpty) {
        throw StateError('Primero registra categorías y marcas');
      }
      final valores = await showDialog<Map<String, dynamic>>(
        context: context,
        builder: (ctx) => _ProductoEditor(producto: producto,
            categorias: categorias, marcas: marcas,
            modoLocal: widget.modoLocal));
      if (valores != null && mounted) {
        await ejecutar({'accion': 'producto_guardar', ...valores});
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString().replaceFirst('Bad state: ', ''))));
    }
  }




  String _claveVentaUnica() {
    final rng = Random.secure();
    final bytes = List<int>.generate(24, (_) => rng.nextInt(256));
    return 'adm_' + base64UrlEncode(bytes).replaceAll('=', '');
  }

  Future<void> _resolverVentaPendiente(
      Map<String, dynamic> pendiente) async {
    if (!mounted) return;
    final accion = await showDialog<String>(
      context: context, builder: (ctx) => AlertDialog(
        title: const Text('Venta pendiente de verificación'),
        content: const Text('Es posible que la venta se haya registrado, '
            'pero no se recibió su confirmación. Reintentar con '
            'el mismo código evita duplicarla. '
            'Comprueba primero el historial de pedidos.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, 'volver'),
              child: const Text('Volver')),
          TextButton(onPressed: () => Navigator.pop(ctx, 'descartar'),
              child: const Text('Descartar con precaución')),
          FilledButton(onPressed: () => Navigator.pop(ctx, 'reintentar'),
              child: const Text('Reintentar misma venta')),
        ],
      ));
    if (accion == 'reintentar') {
      if (await ejecutar(pendiente)) {
        await AdminMobileApi.limpiarVentaPendiente();
      }
    } else if (accion == 'descartar' && mounted) {
      if (await confirmar('Antes de descartar comprueba que no exista esta '
          'venta confirmada. Descartar NO anula un pedido ya registrado. '
          '¿Seguro que deseas liberar el formulario?')) {
        await AdminMobileApi.limpiarVentaPendiente();
      }
    }
  }

  Future<void> registrarVenta({bool directa=false}) async {
    try {
      if (!widget.modoLocal) {
        final pendiente = await AdminMobileApi.ventaPendiente();
        if (pendiente != null) {
          await _resolverVentaPendiente(pendiente);
          return;
        }
      }
      final respuestas = await Future.wait([
        consultar('clientes'),
        consultar('productos'),
      ]);
      if (!mounted) return;
      final clientes = ((respuestas[0]['items'] as List?) ?? const [])
          .whereType<Map>().map((p) => Map<String, dynamic>.from(p))
          .where((p) => p['estado'] == 'Activo').toList();
      final productos = ((respuestas[1]['items'] as List?) ?? const [])
          .whereType<Map>().map((p) => Map<String, dynamic>.from(p))
          .where((p)=>(int.tryParse(p['stock']?.toString()??'')??0)>0).toList();
      if(directa)clientes.insert(0,{'id_usuario':0,'nombres':'Consumidor final','apellidos':''});
      if (clientes.isEmpty || productos.isEmpty) {
        throw StateError('Primero necesitas clientes activos y productos.');
      }
      final formulario = await AdminMobileOrderForm.abrir(context,
        clientes: clientes, productos: productos, directa: directa,
        cargarDirecciones: (id) async {
          if(directa)return <Map<String,dynamic>>[];
          final datos = await consultar('direcciones',
              parametros: {'id_usuario': id});
          return ((datos['items'] as List?) ?? const [])
              .whereType<Map>()
              .map((p) => Map<String, dynamic>.from(p)).toList();
        });
      if (formulario == null || !mounted) return;
      if (!await confirmar(directa
          ? 'Confirma que entregaste los repuestos y recibiste ${monedaComercial(formulario['total_confirmado'])} por ${formulario['metodo_pago']}. Se registrará una venta completada.'
          : widget.modoLocal
          ? 'Se registrará la venta y se actualizará el inventario. ¿Confirmas?'
          : 'Se registrará la venta, el detalle, '
            'el pago pendiente y se descontará el stock. ¿Confirmas?')
          || !mounted) return;
      final venta = <String, dynamic>{
        'accion': 'pedido_manual', ...formulario,
        if(directa)'cobro_confirmado':true,
        if (!widget.modoLocal)
          'clave_operacion': _claveVentaUnica(),
      };
      if (widget.modoLocal) {
        await ejecutar(venta);
      } else {
        await AdminMobileApi.guardarVentaPendiente(venta);
        if (await ejecutar(venta)) {
          await AdminMobileApi.limpiarVentaPendiente();
        }
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString().replaceFirst('Bad state: ', ''))));
    }
  }

  Future<void> verDetallePedido(Map<String, dynamic> pedido) async {
    try {
      final respuesta = await consultar('pedido_detalle',
        parametros: {'id_pedido': pedido['id_pedido'].toString()});
      if (!mounted) return;
      final cabecera = Map<String, dynamic>.from(respuesta['pedido'] as Map);
      final detalles = ((respuesta['lineas'] as List?) ?? const [])
          .whereType<Map>();
      final pagos = ((respuesta['pagos'] as List?) ?? const [])
          .whereType<Map>();
      await showDialog<void>(context: context, builder: (ctx) => AlertDialog(
        title: Text('Pedido #' + pedido['id_pedido'].toString()),
        content: SizedBox(width: 490,
          child: SingleChildScrollView(child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Cliente: ' + cabecera['nombres'].toString() + ' ' +
                  cabecera['apellidos'].toString()),
              Text('Estado: ' + cabecera['estado_pedido'].toString()),
              Text('Entrega: ' + cabecera['tipo_entrega'].toString()),
              const Divider(),
              const Text('Artículos',
                  style: TextStyle(fontWeight: FontWeight.bold)),
              for (final p in detalles) ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(p['nombre_producto'].toString()),
                subtitle: Text('Cantidad: ' + p['cantidad'].toString() +
                  ' · Unitario: S/ ' + p['precio_unitario'].toString()),
                trailing: Text('S/ ' + p['subtotal'].toString()),
              ),
              const Divider(),
              const Text('Pagos',
                  style: TextStyle(fontWeight: FontWeight.bold)),
              for (final p in pagos) ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(p['metodo_pago'].toString()),
                subtitle: Text(p['estado_pago'].toString()),
                trailing: Text('S/ ' + p['monto'].toString()),
              ),
              const Divider(),
              Text('TOTAL S/ ' + cabecera['total'].toString(),
                style: const TextStyle(fontWeight: FontWeight.w900)),
            ],
          ))),
        actions: [FilledButton(onPressed: () => Navigator.pop(ctx),
          child: const Text('Cerrar'))],
      ));
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString().replaceFirst('Bad state: ', ''))));
    }
  }

  Future<void> registrarAbono() async {
    try {
      final datosPedidos = await consultar('pedidos');
      if (!mounted) return;
      final pedidos = ((datosPedidos['items'] as List?) ?? const [])
          .whereType<Map>().where((p) => !['Cancelado','Devuelto'].contains(p['estado_pedido']));
      if (pedidos.isEmpty) throw StateError('No hay pedidos habilitados');
      final form = await AdminMobileForm.open(context,
        title: 'Registrar pago o abono',
        fields: [
          AdminMobileField('id_pedido', 'Pedido', requiredValue: true,
            choices: [for (final p in pedidos)
              DropdownMenuItem(value: p['id_pedido'].toString(),
                child: Text('Pedido #' + p['id_pedido'].toString() +
                  ' · S/ ' + p['total'].toString(),
                    overflow: TextOverflow.ellipsis))]),
          AdminMobileField('monto', 'Monto en soles',
              requiredValue: true, numeric: true),
          AdminMobileField('metodo_pago', 'Método', requiredValue: true,
            choices: const [
              DropdownMenuItem(value: 'Efectivo', child: Text('Efectivo')),
              DropdownMenuItem(value: 'Yape', child: Text('Yape')),
              DropdownMenuItem(value: 'Plin', child: Text('Plin')),
              DropdownMenuItem(value: 'Transferencia',
                child: Text('Transferencia')),
            ]),
          AdminMobileField('estado_pago', 'Estado', requiredValue: true,
            choices: const [
              DropdownMenuItem(value: 'Pendiente', child: Text('Pendiente')),
              DropdownMenuItem(value: 'Pagado', child: Text('Pagado')),
              DropdownMenuItem(value: 'Rechazado', child: Text('Rechazado')),
            ]),
        ]);
      if (form == null || !mounted) return;
      if (!await confirmar('Confirma que verificaste el abono '
          'antes de marcarlo como Pagado. ¿Guardar?') || !mounted) return;
      await ejecutar({'accion': 'pago_manual', ...form});
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString().replaceFirst('Bad state: ', ''))));
    }
  }

  Future<void> cambiarEstadoPago(Map<String, dynamic> pago) async {
    final opciones = ['Pendiente', 'Pagado', 'Rechazado']
        .where((v) => v != pago['estado_pago']).toList();
    final estado = await showDialog<String>(context: context,
      builder: (ctx) => SimpleDialog(
        title: Text('Estado del pago #' + pago['id_pago'].toString()),
        children: [
          for (final op in opciones) SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx, op),
            child: Padding(padding: const EdgeInsets.all(10),
                child: Text(op))),
        ],
      ));
    if (estado == null || !mounted) return;
    if (!await confirmar(estado == 'Pagado'
        ? 'Confirma que recibiste realmente S/ ' +
          pago['monto'].toString() + ' y verificaste el pago.'
        : '¿Cambiar el pago a ' + estado + '?') || !mounted) return;
    await ejecutar({'accion': 'pago_estado', 'id_pago': pago['id_pago'],
       'estado_pago': estado});
  }

  Future<void> guardarCliente([Map<String, dynamic>? cliente]) async {
    final form = await AdminMobileForm.open(context,
      title: cliente == null ? 'Registrar cliente' : 'Editar cliente',
      initial: Map<String, dynamic>.from(cliente ?? {}),
      fields: [
        AdminMobileField('nombres', 'Nombres', requiredValue: true),
        AdminMobileField('apellidos', 'Apellidos'),
        AdminMobileField('correo', 'Correo', requiredValue: true),
        AdminMobileField('telefono', 'Teléfono'),
        AdminMobileField('contrasena', cliente == null
            ? (widget.modoLocal ? 'Contraseña local para la tienda (mínimo 8)'
                : 'Contraseña (mínimo 8)')
            : 'Nueva contraseña (dejar vacío para mantener)',
            requiredValue: cliente == null),
      ]);
    if (form != null && mounted) {
      if (cliente != null && (form['contrasena'] ?? '').toString().isNotEmpty) {
        if (!await confirmar('¿Verificaste la identidad del cliente antes de cambiar su contraseña?') || !mounted) return;
      }
      await ejecutar({'accion': 'cliente_guardar',
        'id_usuario': cliente?['id_usuario'] ?? 0, ...form});
    }
  }

  Future<void> guardarPersonal([Map<String, dynamic>? empleado]) async {
    if (rol != 'Administrador' || widget.modoLocal) return;
    final form = await AdminMobileForm.open(context,
      title: empleado == null ? 'Crear cuenta de personal' : 'Editar empleado',
      initial: {
        ...?empleado,
        if (empleado == null) 'rol_sistema': 'Vendedor',
        if (empleado == null) 'estado': 'Activo',
      },
      fields: [
        AdminMobileField('nombres', 'Nombres', requiredValue: true),
        AdminMobileField('apellidos', 'Apellidos'),
        AdminMobileField('correo', 'Correo', requiredValue: true),
        AdminMobileField('telefono', 'Teléfono'),
        AdminMobileField('rol_sistema', 'Rol',
          requiredValue: true, choices: const [
            DropdownMenuItem(value: 'Administrador', child: Text('Administrador')),
            DropdownMenuItem(value: 'Vendedor', child: Text('Vendedor')),
            DropdownMenuItem(value: 'Almacen', child: Text('Almacén')),
          ]),
        AdminMobileField('estado', 'Estado', requiredValue: true,
          choices: const [
            DropdownMenuItem(value: 'Activo', child: Text('Activo')),
            DropdownMenuItem(value: 'Bloqueado', child: Text('Bloqueado')),
          ]),
        AdminMobileField('contrasena', empleado == null
            ? 'Contraseña (mínimo 8)' : 'Nueva contraseña (opcional)',
            requiredValue: empleado == null),
      ]);
    if (form != null && mounted) {
      if (empleado?['id_usuario'].toString() ==
          (await AdminMobileApi.sesion())?['id'] &&
          (form['rol_sistema'] != 'Administrador' ||
              form['estado'] != 'Activo')) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('No puedes quitarte tu propio acceso')));
        return;
      }
      await ejecutar({'accion': 'personal_guardar',
          'id_usuario': empleado?['id_usuario'] ?? 0, ...form});
    }
  }

  Future<void> guardarDireccion([Map<String, dynamic>? direccion]) async {
    if (clienteDirecciones == null) return;
    final form = await AdminMobileForm.open(context,
      title: direccion == null ? 'Nueva dirección' : 'Editar dirección',
      initial: Map<String, dynamic>.from(direccion ?? {}),
      fields: [
        AdminMobileField('departamento', 'Departamento', requiredValue: true),
        AdminMobileField('provincia', 'Provincia', requiredValue: true),
        AdminMobileField('distrito', 'Distrito', requiredValue: true),
        AdminMobileField('direccion_detalle', 'Dirección completa',
            requiredValue: true),
        AdminMobileField('referencia', 'Referencia'),
      ]);
    if (form != null && mounted) {
      await ejecutar({'accion': 'direccion_guardar',
        'id_usuario': clienteDirecciones,
        'id_direccion': direccion?['id_direccion'] ?? 0, ...form});
    }
  }

  Future<void> eliminarDireccion(Map<String, dynamic> direccion) async {
    if (clienteDirecciones == null) return;
    if (await confirmar('¿Eliminar esta dirección? No se permitirá '
        'si está vinculada con una compra.') && mounted) {
      await ejecutar({'accion': 'direccion_eliminar',
        'id_direccion': direccion['id_direccion'],
        'id_usuario': clienteDirecciones});
    }
  }

  Future<void> guardarCatalogo(String tipo,
      [Map<String, dynamic>? actual]) async {
    final esCategoria = tipo == 'categoria';
    final idCampo = esCategoria ? 'id_categoria' : 'id_marca';
    final nombreCampo = esCategoria ? 'nombre_categoria' : 'nombre_marca';
    final valores = await AdminMobileForm.open(context,
      title: actual == null ? 'Agregar ' + tipo : 'Editar ' + tipo,
      fields: [AdminMobileField('nombre', 'Nombre',
          requiredValue: true)],
      initial: {'nombre': actual?[nombreCampo] ?? ''});
    if (valores != null && mounted) {
      await ejecutar({
        'accion': 'catalogo_guardar', 'tipo': tipo,
        'id': actual?[idCampo] ?? 0, ...valores,
      });
    }
  }

  Future<void> eliminarCatalogo(String tipo,
      Map<String, dynamic> actual) async {
    final idCampo = tipo == 'categoria' ? 'id_categoria' : 'id_marca';
    if (await confirmar('¿Eliminar este registro del catálogo? '
        'No se permitirá si tiene productos.') && mounted) {
      await ejecutar({'accion': 'catalogo_eliminar', 'tipo': tipo,
          'id': actual[idCampo]});
    }
  }

  Future<void> guardarProveedor([Map<String, dynamic>? actual]) async {
    final valores = await AdminMobileForm.open(context,
      title: actual == null ? 'Nuevo proveedor' : 'Editar proveedor',
      initial: Map<String, dynamic>.from(actual ?? {}),
      fields: [
        AdminMobileField('razon_social', 'Razón social', requiredValue: true),
        AdminMobileField('ruc', 'RUC'),
        AdminMobileField('telefono', 'Teléfono'),
        AdminMobileField('correo', 'Correo'),
        AdminMobileField('direccion', 'Dirección'),
        AdminMobileField('estado', 'Estado', choices: const [
          DropdownMenuItem(value: 'Activo', child: Text('Activo')),
          DropdownMenuItem(value: 'Inactivo', child: Text('Inactivo')),
        ]),
      ]);
    if (valores != null && mounted) {
      await ejecutar({'accion': 'proveedor_guardar',
        'id_proveedor': actual?['id_proveedor'] ?? 0, ...valores});
    }
  }

  Future<void> eliminarProveedor(Map<String, dynamic> actual) async {
    if (await confirmar('¿Eliminar proveedor? No se permitirá si '
        'existen compras vinculadas.') && mounted) {
      await ejecutar({'accion': 'proveedor_eliminar',
          'id_proveedor': actual['id_proveedor']});
    }
  }

  Future<void> cambiarEstadoCliente(Map<String, dynamic> actual) async {
    final nuevo = actual['estado'] == 'Activo' ? 'Bloqueado' : 'Activo';
    if (await confirmar('¿Cambiar cliente a ' + nuevo +
        (widget.modoLocal ? '? (Solo afecta este teléfono)' :
          '? Al bloquear se revocarán sus sesiones activas.')) && mounted) {
      await ejecutar({'accion': 'cliente_estado',
        'id_usuario': actual['id_usuario'], 'estado': nuevo});
    }
  }

  Future<void> moverInventario() async {
    try {
      final data = await consultar('productos');
      if (!mounted) return;
      final productos = ((data['items'] as List?) ?? const [])
          .whereType<Map>().toList();
      if (productos.isEmpty) {
        throw StateError('Primero registra productos');
      }
      final form = await AdminMobileForm.open(context,
        title: 'Movimiento de inventario',
        fields: [
          AdminMobileField('id_producto', 'Producto',
            requiredValue: true,
            choices: [
              for (final p in productos)
                DropdownMenuItem<String>(
                  value: p['id_producto'].toString(),
                  child: Text(p['nombre_producto'].toString() +
                      ' (stock ' + p['stock'].toString() + ')',
                      overflow: TextOverflow.ellipsis),
                ),
            ]),
          AdminMobileField('tipo', 'Tipo', requiredValue: true, choices: const [
            DropdownMenuItem(value: 'Entrada', child: Text('Entrada')),
            DropdownMenuItem(value: 'Salida', child: Text('Salida')),
          ]),
          AdminMobileField('cantidad', 'Cantidad',
              requiredValue: true, numeric: true),
          AdminMobileField('motivo', 'Motivo', requiredValue: true),
        ],
      );
      if (form == null || !mounted) return;
      if (!await confirmar(widget.modoLocal
          ? 'Se actualizarán el stock y los movimientos del inventario. ¿Confirmas?'
          : 'Se actualizarán el stock y los movimientos del inventario. ¿Confirmas?') || !mounted) return;
      await ejecutar({'accion': 'inventario_movimiento', ...form});
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString().replaceFirst('Bad state: ', ''))));
    }
  }

  Future<void> guardarEmpresa() async {
    final config = datos['configuracion'] is Map
        ? Map<String, dynamic>.from(datos['configuracion'] as Map)
        : <String, dynamic>{};
    final initial = Map<String, dynamic>.from(config);
    initial['direccion_empresa'] = config['direccion'] ?? '';
    initial['telefono_empresa'] = config['telefono'] ?? '';
    initial['correo_empresa'] = config['correo'] ?? '';
    final form = await AdminMobileForm.open(context,
      title: 'Datos de la empresa',
      initial: initial,
      fields: [
        AdminMobileField('nombre_comercial', 'Nombre comercial',
            requiredValue: true),
        AdminMobileField('razon_social', 'Razón social',
            requiredValue: true),
        AdminMobileField('ruc', 'RUC'),
        AdminMobileField('direccion_empresa', 'Dirección'),
        AdminMobileField('telefono_empresa', 'Teléfono'),
        AdminMobileField('correo_empresa', 'Correo'),
        AdminMobileField('igv', 'IGV (%)', numeric: true, requiredValue: true),
        AdminMobileField('costo_delivery', 'Delivery (S/)',
            numeric: true, requiredValue: true),
        AdminMobileField('numero_yape', 'Número Yape'),
        AdminMobileField('numero_plin', 'Número Plin'),
        AdminMobileField('cuenta_transferencia', 'Cuenta bancaria'),
      ]);
    if (form != null && mounted) {
      await ejecutar({'accion': 'configuracion_guardar', ...form});
    }
  }

  Future<void> responderSoporte(Map<String, dynamic> actual) async {
    final form = await AdminMobileForm.open(context,
      title: 'Responder solicitud #' + actual['id_solicitud'].toString(),
      initial: {
        'estado_soporte': actual['estado'] ?? 'Abierto',
        'respuesta_soporte': actual['respuesta'] ?? '',
      },
      fields: [
        AdminMobileField('estado_soporte', 'Estado',
          requiredValue: true, choices: const [
            DropdownMenuItem(value: 'Abierto', child: Text('Abierto')),
            DropdownMenuItem(value: 'En proceso', child: Text('En proceso')),
            DropdownMenuItem(value: 'Respondido', child: Text('Respondido')),
          ]),
        AdminMobileField('respuesta_soporte', 'Respuesta al cliente',
            requiredValue: true),
      ]);
    if (form != null && mounted) {
      await ejecutar({'accion': 'soporte_responder',
          'id_solicitud': actual['id_solicitud'], ...form});
    }
  }


  Future<void> registrarCompra() async {
    try {
      final respuestas = await Future.wait([
        consultar('proveedores'),
        consultar('productos'),
      ]);
      if (!mounted) return;
      final proveedores = ((respuestas[0]['items'] as List?) ?? const [])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .where((e) => e['estado'] == 'Activo').toList();
      final productos = ((respuestas[1]['items'] as List?) ?? const [])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e)).toList();
      if (proveedores.isEmpty || productos.isEmpty) {
        throw StateError('Necesitas proveedores activos y productos registrados.');
      }
      final form = await AdminMobilePurchaseForm.abrir(context,
        proveedores: proveedores, productos: productos);
      if (form == null || !mounted) return;
      if (!await confirmar('Registrar la compra aumentará el stock de '
          'todos los productos seleccionados. ¿Confirmas?') || !mounted) {
        return;
      }
      await ejecutar({'accion': 'compra_registrar', ...form});
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString().replaceFirst('Bad state: ', ''))));
    }
  }

  Future<void> cambiarCompra(Map<String, dynamic> compra) async {
    final nuevo = compra['estado'] == 'Anulado' ? 'Registrado' : 'Anulado';
    final mensaje = nuevo == 'Anulado'
      ? 'Al anular esta compra se retirará el stock recibido. '
        'Si se vendió ese stock, la operación se rechazará.'
      : 'Al reactivar la compra se añadirá el stock nuevamente.';
    if (!await confirmar(mensaje) || !mounted) return;
    await ejecutar({'accion': 'compra_estado',
      'id_compra': compra['id_compra'], 'estado': nuevo});
  }

  Future<void> emitirComprobante() async {
    try {
      final resp = await consultar('pedidos');
      if (!mounted) return;
      final pedidos = ((resp['items'] as List?) ?? const [])
          .whereType<Map>().where((p) => !['Cancelado','Devuelto'].contains(p['estado_pedido']))
          .toList();
      if (pedidos.isEmpty) {
        throw StateError('No hay pedidos disponibles para emitir comprobantes.');
      }
      final form = await AdminMobileForm.open(context,
        title: 'Emitir comprobante de demostración',
        fields: [
          AdminMobileField('id_pedido', 'Pedido', requiredValue: true,
            choices: [
              for (final p in pedidos) DropdownMenuItem<String>(
                value: p['id_pedido'].toString(),
                child: Text('Pedido #' + p['id_pedido'].toString() +
                    ' · S/ ' + p['total'].toString(),
                    overflow: TextOverflow.ellipsis),
              ),
            ]),
          AdminMobileField('tipo_comprobante', 'Tipo',
            requiredValue: true, choices: const [
              DropdownMenuItem(value: 'Boleta', child: Text('Boleta')),
              DropdownMenuItem(value: 'Factura', child: Text('Factura')),
            ]),
        ]);
      if (form == null || !mounted) return;
      if (!await confirmar('La emisión requiere que el pedido esté '
          'completamente pagado. Es un documento de demostración, '
          'no un comprobante registrado ante SUNAT.') || !mounted) return;
      await ejecutar({'accion': 'comprobante_emitir', ...form});
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString().replaceFirst('Bad state: ', ''))));
    }
  }

  Future<void> verComprobante(Map<String,dynamic> p) async {
    try {
      final respuesta = await consultar('configuracion');
      if (!mounted) return;
      final config = respuesta['configuracion'] is Map
          ? Map<String,dynamic>.from(respuesta['configuracion'] as Map)
          : <String,dynamic>{};
      final total=double.tryParse(p['total']?.toString()??'')??0;
      final tasa=double.tryParse(p['igv_porcentaje']?.toString()??
          config['igv']?.toString()??'18')??18;
      final subtotal=double.tryParse(p['subtotal']?.toString()??'')??
          double.parse((total/(1+tasa/100)).toStringAsFixed(2));
      final impuesto=double.tryParse(p['igv_monto']?.toString()??'')??
          double.parse((total-subtotal).toStringAsFixed(2));
      if (!mounted) return;
      await showDialog<void>(context:context,
        builder:(ctx)=>AlertDialog(
          title:const Text('Comprobante de demostración'),
          content:SingleChildScrollView(child:Column(
            mainAxisSize:MainAxisSize.min,
            crossAxisAlignment:CrossAxisAlignment.stretch,
            children:[
              const Text('SIN VALIDEZ SUNAT',
                textAlign:TextAlign.center,
                style:TextStyle(fontWeight:FontWeight.w900,
                    color:Color(0xFF98462B))),
              const SizedBox(height:12),
              Text(config['nombre_comercial']?.toString()??'Dorada Motors',
                textAlign:TextAlign.center,
                style:const TextStyle(fontSize:20,fontWeight:FontWeight.w800)),
              Text(config['razon_social']?.toString()??'',
                textAlign:TextAlign.center),
              const Divider(),
              Text(p['tipo_comprobante'].toString()+' '+
                  p['numero_comprobante'].toString(),
                style:const TextStyle(fontWeight:FontWeight.bold)),
              Text('Pedido #'+p['id_pedido'].toString()),
              Text('Cliente: '+(p['nombres']??'').toString()+' '+
                  (p['apellidos']??'').toString()),
              Text('Fecha: '+(p['fecha_emision']??'').toString()),
              const Divider(),
              Text('Subtotal: S/ '+subtotal.toStringAsFixed(2)),
              Text('IGV de referencia ('+tasa.toStringAsFixed(0)+'%): S/ '+
                  impuesto.toStringAsFixed(2)),
              const SizedBox(height:5),
              Text('TOTAL: S/ '+total.toStringAsFixed(2),
                style:const TextStyle(fontSize:18,
                    fontWeight:FontWeight.bold)),
              const SizedBox(height:12),
              const Text('Documento académico de prueba, sin emisión '
                  'electrónica registrada en SUNAT.',
                style:TextStyle(fontSize:12)),
            ],
          )),
          actions:[FilledButton(onPressed:()=>Navigator.pop(ctx),
            child:const Text('Cerrar'))],
        ));
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content:Text(error.toString())));
    }
  }

  Future<void> cancelarPedido(Map<String, dynamic> pedido) async {
    if (!await confirmar('Cancelar pedido #' +
      pedido['id_pedido'].toString() +
      ' devolverá el stock. No se permite cancelar si hubo dinero '
      'confirmado o ya fue enviado.') || !mounted) return;
    await ejecutar({'accion': 'pedido_cancelar',
        'id_pedido': pedido['id_pedido']});
  }

  Widget botonAgregar(String texto, VoidCallback alPulsar) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: Align(alignment: Alignment.centerLeft,
      child: FilledButton.icon(
        onPressed: guardando ? null : alPulsar,
        icon: const Icon(Icons.add),
        label: Text(texto),
      ),
    ),
  );

  String titulo(String v) => switch (v) {
    'resumen' => 'Dashboard', 'productos' => 'Productos',
    'pedidos' => 'Pedidos', 'pagos' => 'Pagos',
    'inventario' => 'Inventario', 'clientes' => 'Clientes',
    'proveedores' => 'Proveedores', 'reportes' => 'Reportes',
    'categorias' => 'Categorías', 'marcas' => 'Marcas',
    'compras' => 'Compras', 'comprobantes' => 'Comprobantes',
    'soporte' => 'Soporte', 'configuracion' => 'Configuración',
    'personal' => 'Personal', 'direcciones' => 'Direcciones',
    'auditoria' => 'Historial de actividades',
    'caja' => 'Caja', 'finanzas' => 'Finanzas', 'devoluciones' => 'Devoluciones',
    'garantias' => 'Garantías', 'clientes_frecuentes' => 'Clientes frecuentes',
    _ => 'Más módulos',
  };

  @override
  Widget build(BuildContext context) {
    final menu = secciones;
    final seleccion = menu.contains(vista) ? vista : 'mas';
    return ProtegerSalidaSesion(
      onSalir: salir,
      child: Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: Text(titulo(vista)),
        actions: [
          if (widget.modoLocal && !ApiService.requiereConfigurarServidorEnAndroid)
            IconButton(
              tooltip: respaldoEstado ?? 'Guardar copia de seguridad',
              onPressed: respaldando ? null : _respaldarEnMysql,
              icon: const Icon(Icons.cloud_upload_outlined)),
          IconButton(tooltip: 'Actualizar', onPressed: cargando ? null : cargar,
              icon: const Icon(Icons.refresh)),
          IconButton(tooltip: 'Cerrar sesión', onPressed: salir,
              icon: const Icon(Icons.logout)),
        ]),
      body: Column(children: [
        if (guardando) const LinearProgressIndicator(minHeight: 2),
        if (vista != 'resumen') Align(alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: guardando ? null : () =>
                navegar(secciones.contains(vista) ? 'resumen' : 'mas'),
            icon: const Icon(Icons.arrow_back),
            label: Text(secciones.contains(vista)
                ? 'Volver al inicio' : 'Volver a opciones'))),
        Expanded(child: cargando ? const Center(
          child: CircularProgressIndicator()) : error != null
          ? Center(child: SingleChildScrollView(
              padding: const EdgeInsets.all(25),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                const Icon(Icons.cloud_off, size: 50, color: AppColors.muted),
                const SizedBox(height: 12),
                Text(widget.modoLocal
                  ? 'No se pudieron cargar los datos'
                  : 'No se pudieron cargar los datos',
                  style: const TextStyle(fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                Text(error!, textAlign: TextAlign.center),
                const SizedBox(height: 8),
                if (!widget.modoLocal) Text(ApiService.baseUrl,
                    textAlign: TextAlign.center),
                const SizedBox(height: 12),
                if (!widget.modoLocal) const Text(
                    'Comprueba que el servicio de la empresa esté disponible '
                    'y que el celular tenga acceso a su dirección. '
                    'También puedes gestionar los datos guardados en este dispositivo.',
                    textAlign: TextAlign.center),
                const SizedBox(height: 15),
                FilledButton(onPressed: cargar,
                    child: const Text('Reintentar')),
                TextButton(onPressed: salir,
                    child: const Text('Cerrar sesión')),
              ]),
            )) : RevealOnMount(
              key: ValueKey(vista),
              duration: Duration(milliseconds:
                MediaQuery.of(context).disableAnimations ? 0 : 320),
              beginOffset: const Offset(0, .02),
              child: RefreshIndicator(onRefresh: cargar,
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: EdgeInsets.fromLTRB(14, 8, 14, vista == 'productos' ? 100 : 36),
                  children: [
                    if (datos['items'] is List && vista != 'resumen' && vista != 'mas')
                      Padding(padding: const EdgeInsets.only(bottom: 16), child: TextFormField(
                        initialValue: filtroRegistros,
                        decoration: InputDecoration(hintText: 'Buscar en '+titulo(vista).toLowerCase(), prefixIcon: const Icon(Icons.search_rounded)),

                        onChanged: (v) => setState(() => filtroRegistros = v),
                      )),
                    if (filtroRegistros.trim().isNotEmpty && items.isEmpty && datos['items'] is List)
                      const Padding(padding: EdgeInsets.symmetric(vertical: 12), child: Text('No se encontraron coincidencias. Prueba otra búsqueda.', style: TextStyle(color: AppColors.muted))),
                    ...contenido(),
                  ],
                )))),
      ]),
      floatingActionButton: vista == 'productos' &&
              error == null && !cargando
          ? FloatingActionButton.extended(
              onPressed: guardando ? null : () => editarProducto(),
              icon: const Icon(Icons.add), label: const Text('Nuevo producto'))
          : null,
      bottomNavigationBar: NavigationBar(
        selectedIndex: menu.indexOf(seleccion),
        onDestinationSelected: guardando ? null : (i) => navegar(menu[i]),
        destinations: [
          const NavigationDestination(icon: Icon(Icons.dashboard_outlined),
              selectedIcon: Icon(Icons.dashboard_rounded), label: 'Inicio'),
          if (permitido('productos')) const NavigationDestination(
              icon: Icon(Icons.inventory_2_outlined), label: 'Productos'),
          if (permitido('pedidos')) const NavigationDestination(
              icon: Icon(Icons.receipt_long_outlined), label: 'Pedidos'),
          if (permitido('pagos')) const NavigationDestination(
              icon: Icon(Icons.payments_outlined), label: 'Pagos'),
          const NavigationDestination(icon: Icon(Icons.apps_outlined),
              label: 'Gestión'),
        ]),
      ),
    );
  }

  List<Map<String, dynamic>> get items =>
      ((datos['items'] as List?) ?? const []).whereType<Map>()
          .map((x) => Map<String, dynamic>.from(x))
          .where((x) => x.values.any((v) => v.toString().toLowerCase().contains(filtroRegistros.trim().toLowerCase())) || filtroRegistros.trim().isEmpty)
          .toList();

  Widget encabezado(String heading, String detalle) => Padding(
    padding: const EdgeInsets.only(bottom: 13),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Container(width: 4, height: 24, decoration: BoxDecoration(color: AppColors.gold, borderRadius: BorderRadius.circular(4))),
        const SizedBox(width: 10),
        Expanded(child: Text(heading, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900))),
      ]),
      const SizedBox(height: 4),
      Text(detalle, style: const TextStyle(color: AppColors.muted)),
    ]));

  Widget estadoOperaciones(Map<String,dynamic> resumen) {
    final totalPedidos = int.tryParse(resumen['pedidos']?.toString() ?? '') ?? 0;
    final pendientes = int.tryParse(resumen['pendientes']?.toString() ?? '') ?? 0;
    final totalProductos = int.tryParse(resumen['productos']?.toString() ?? '') ?? 0;
    final stockBajo = int.tryParse(resumen['stock_bajo']?.toString() ?? '') ?? 0;
    Widget indicador(String titulo, int valor, int total, Color color, IconData icono) {
      final proporcion = total > 0 ? (valor / total).clamp(0.0, 1.0).toDouble() : 0.0;
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(icono, size: 19, color: color),
          const SizedBox(width: 8),
          Expanded(child: Text(titulo, style: const TextStyle(fontWeight: FontWeight.w800))),
          Text('$valor / $total', style: const TextStyle(fontWeight: FontWeight.w900)),
        ]),
        const SizedBox(height: 10),
        ClipRRect(borderRadius: BorderRadius.circular(8), child: TweenAnimationBuilder<double>(
          tween: Tween<double>(begin: 0, end: proporcion),
          duration: Duration(milliseconds: MediaQuery.of(context).disableAnimations ? 0 : 550),
          builder: (context, v, child) => LinearProgressIndicator(value: v, minHeight: 10, backgroundColor: AppColors.background, color: color),
        )),
        const SizedBox(height: 6),
        Text(total > 0 ? '${(proporcion * 100).toStringAsFixed(0)}% del total' : 'Sin registros', style: const TextStyle(fontSize: 12, color: AppColors.muted)),
      ]);
    }
    return Card(child: Padding(padding: const EdgeInsets.all(20), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Text('Estado de las operaciones', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w900)),
      const SizedBox(height: 5),
      const Text('Indicadores de atención e inventario', style: TextStyle(color: AppColors.muted, fontSize: 13)),
      const SizedBox(height: 20),
      indicador('Pedidos pendientes', pendientes, totalPedidos, AppColors.goldDark, Icons.pending_actions_rounded),
      const Divider(height: 30),
      indicador('Productos con stock bajo', stockBajo, totalProductos, AppColors.danger, Icons.inventory_2_outlined),
      const SizedBox(height: 6),
    ])));
  }

  String monedaComercial(Object? v)=>'S/ ${(double.tryParse(v?.toString()??'')??0).toStringAsFixed(2)}';

  Future<void> formularioCaja(String accion,[Map<String,dynamic>? caja]) async {
    if(guardando)return;
    final form=await AdminMobileForm.open(context,
      title:switch(accion){'caja_abrir'=>'Abrir caja','caja_cerrar'=>'Cerrar caja',_=>'Movimiento de caja'},
      fields:switch(accion){
        'caja_abrir'=>const [AdminMobileField('fondo','Efectivo inicial (S/)',requiredValue:true,numeric:true)],
        'caja_cerrar'=>const [AdminMobileField('contado','Efectivo contado (S/)',requiredValue:true,numeric:true)],
        _=>const [
          AdminMobileField('tipo','Tipo',requiredValue:true,choices:[
            DropdownMenuItem(value:'Ingreso',child:Text('Ingreso de efectivo')),
            DropdownMenuItem(value:'Gasto',child:Text('Gasto / salida de efectivo')),
          ]),
          AdminMobileField('monto','Monto (S/)',requiredValue:true,numeric:true),
          AdminMobileField('motivo','Concepto',requiredValue:true),
        ],
      },
    );
    if(!mounted||form==null)return;
    if(accion=='caja_cerrar'&&(!await confirmar('El cierre conservará el monto contado y la diferencia. ¿Cerrar esta caja?')||!mounted))return;
    await ejecutar({'accion':accion,...form,if(caja!=null)'id_caja':caja['id_caja']});
  }

  Future<void> pagarProveedor(Map<String,dynamic> compra) async {
    if(compra['saldo']==null){
      if(!await confirmar('Esta compra fue registrada antes del control de pagos. ¿Has verificado que no tuvo abonos anteriores?')||!mounted)return;
      await ejecutar({'accion':'proveedor_pago_habilitar','id_compra':compra['id_compra'],'sin_abonos_confirmado':true});
      return;
    }
    final saldo=double.tryParse(compra['saldo'].toString())??0;
    if(saldo<=0){mensajeArchivo('La compra no tiene saldo pendiente');return;}
    final form=await AdminMobileForm.open(context,title:'Registrar abono a proveedor',fields:const [
      AdminMobileField('monto','Monto (S/)',requiredValue:true,numeric:true),
      AdminMobileField('metodo_pago','Método',requiredValue:true,choices:[
        DropdownMenuItem(value:'Efectivo',child:Text('Efectivo')),
        DropdownMenuItem(value:'Yape',child:Text('Yape')),
        DropdownMenuItem(value:'Plin',child:Text('Plin')),
        DropdownMenuItem(value:'Transferencia',child:Text('Transferencia')),
      ]),
    ]);
    if(form==null||!mounted)return;
    if(!await confirmar('Confirma que el pago de ${monedaComercial(form['monto'])} al proveedor ya se realizó. No se enviará dinero desde la aplicación.')||!mounted)return;
    await ejecutar({'accion':'proveedor_pago','id_compra':compra['id_compra'],...form,'pago_confirmado':true});
  }

  Future<void> cambiarLogoTienda() async {
    try{
      final foto=await ImagePicker().pickImage(source:ImageSource.gallery,maxWidth:400,maxHeight:400,imageQuality:75);
      if(foto==null||!mounted)return;
      final bytes=await foto.readAsBytes();
      if(!mounted)return;
      if(bytes.length>300000){mensajeArchivo('Selecciona una imagen PNG o JPEG de hasta 300 KB.');return;}
      await ejecutar({'accion':'identidad_guardar','logo_base64':base64Encode(bytes)});
    }catch(e){mensajeArchivo(e.toString().replaceFirst('Bad state: ',''));}
  }

  Future<void> registrarGarantia() async {
    final lista=((datos['elegibles'] as List?)??const []).whereType<Map>().toList();
    if(lista.isEmpty){mensajeArchivo('No hay pedidos completados.');return;}
    final elegido=await AdminMobileForm.open(context,title:'Seleccionar pedido',fields:[
      AdminMobileField('id_pedido','Pedido',requiredValue:true,choices:[
        for(final p in lista) DropdownMenuItem(value:p['id_pedido'].toString(),child:Text('Pedido #${p['id_pedido']} · ${p['nombres']}',overflow:TextOverflow.ellipsis)),
      ]),
    ]);
    if(!mounted||elegido==null)return;
    try{
      final detalle=await consultar('pedido_detalle',parametros:{'id_pedido':elegido['id_pedido'].toString()});
      if(!mounted)return;
      final lineas=((detalle['lineas'] as List?)??const []).whereType<Map>().toList();
      if(lineas.isEmpty){mensajeArchivo('Pedido sin productos.');return;}
      final form=await AdminMobileForm.open(context,title:'Registrar garantía',fields:[
        AdminMobileField('id_producto','Repuesto',requiredValue:true,choices:[
          for(final p in lineas) DropdownMenuItem(value:p['id_producto'].toString(),child:Text(p['nombre_producto'].toString(),overflow:TextOverflow.ellipsis)),
        ]),
        const AdminMobileField('motivo','Motivo de solicitud',requiredValue:true),
      ]);
      if(!mounted||form==null)return;
      await ejecutar({'accion':'garantia_registrar',...elegido,...form});
    }catch(e){mensajeArchivo(e.toString().replaceFirst('Bad state: ',''));}
  }

  Future<void> resolverGarantia(Map<String,dynamic> p) async {
    final form=await AdminMobileForm.open(context,title:'Resolver garantía',fields:const [
      AdminMobileField('estado','Resultado',requiredValue:true,choices:[
        DropdownMenuItem(value:'Atendida',child:Text('Atendida')),
        DropdownMenuItem(value:'Rechazada',child:Text('Rechazada')),
      ]),
      AdminMobileField('motivo','Detalle de resolución',requiredValue:true),
    ]);
    if(!mounted||form==null)return;
    await ejecutar({'accion':'garantia_resolver','id_garantia':p['id_garantia'],...form});
  }

  Future<void> registrarDevolucion() async {
    final lista=((datos['elegibles'] as List?)??const []).whereType<Map>().toList();
    if(lista.isEmpty){mensajeArchivo('No hay pedidos completados disponibles.');return;}
    final form=await AdminMobileForm.open(context,title:'Registrar devolución completa',fields:[
      AdminMobileField('id_pedido','Pedido completado',requiredValue:true,choices:[
        for(final p in lista) DropdownMenuItem(value:p['id_pedido'].toString(),child:Text('Pedido #${p['id_pedido']} · ${monedaComercial(p['total'])}',overflow:TextOverflow.ellipsis)),
      ]),
      const AdminMobileField('motivo','Motivo de devolución',requiredValue:true),
    ]);
    if(!mounted||form==null)return;
    final pedido=lista.firstWhere((p)=>p['id_pedido'].toString()==form['id_pedido'].toString());
    final efectivo=double.tryParse(pedido['efectivo']?.toString()??'')??0;
    final caja=datos['caja'];
    if(efectivo>0&&(caja is! Map||(double.tryParse(caja['esperado']?.toString()??'')??0)<efectivo)){
      mensajeArchivo('Abre una caja con saldo suficiente antes de efectuar el reembolso.');return;
    }
    if(!await confirmar('Confirma que recibiste todos los repuestos en buen estado y ya devolviste ${monedaComercial(pedido['total'])} al cliente por los medios originales. Esta operación repone el stock y registra el reembolso.')||!mounted)return;
    await ejecutar({'accion':'devolucion_total',...form,'reembolso_confirmado':true});
  }

  int nivelStock(Map<String,dynamic> p) {
    final stock = int.tryParse(p['stock'].toString()) ?? 0;
    final minimo = int.tryParse(p['stock_minimo'].toString()) ?? 0;
    return stock <= 0 ? 0 : stock <= minimo ? 1 : 2;
  }
  List<Map<String,dynamic>> get productosFiltrados => items.where((p)=>
      filtroStock=='todos' || (filtroStock=='agotado' ? nivelStock(p)==0 : nivelStock(p)<=1)).toList();

  void mensajeArchivo(String mensaje) {
    if(mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(mensaje)));
  }

  Future<List<String>?> pedirClaves(String titulo,List<String> etiquetas) async {
    final valores=List<String>.filled(etiquetas.length,'');
    final form=GlobalKey<FormState>();
    return showDialog<List<String>>(context:context,builder:(ctx)=>AlertDialog(
      title:Text(titulo),
      content:Form(key:form,child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
        for(var i=0;i<etiquetas.length;i++) Padding(padding:const EdgeInsets.only(bottom:12),
          child:TextFormField(obscureText:true,autocorrect:false,enableSuggestions:false,
            decoration:InputDecoration(labelText:etiquetas[i]),
            onChanged:(v)=>valores[i]=v,
            validator:(v)=>(v??'').isEmpty?'Ingresa la contraseña':null)),
      ]))),
      actions:[
        TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Cancelar')),
        FilledButton(onPressed:(){if(form.currentState!.validate())Navigator.pop(ctx,valores);},child:const Text('Continuar')),
      ],
    ));
  }

  Future<void> cambiarClaveAdmin() async {
    final claves=await pedirClaves('Cambiar contraseña',['Contraseña actual','Nueva contraseña (12 caracteres)','Repetir nueva contraseña']);
    if(!mounted || claves==null || guardando) return;
    if(claves[1]!=claves[2]) {mensajeArchivo('Las contraseñas no coinciden');return;}
    setState(()=>guardando=true);
    try {
      await AdminOfflineRepository.cambiarClaveAdministrador(claves[0],claves[1]);
      mensajeArchivo('Contraseña actualizada correctamente');
    } catch(e) {mensajeArchivo(e.toString().replaceFirst('Bad state: ',''));}
    finally {if(mounted)setState(()=>guardando=false);}
  }

  Future<void> gestionarCopia(bool restaurar) async {
    if (!ArchivosComerciales.disponible) {mensajeArchivo('Esta función está disponible en Android.');return;}
    if (restaurar && (!await confirmar('La recuperación solo funciona en una instalación nueva. No se sobrescribirá una tienda con datos existentes.') || !mounted)) return;
    final claves=await pedirClaves(restaurar?'Recuperar copia':'Proteger copia de seguridad',
      ['Contraseña administrativa','Contraseña de la copia (mínimo 12 caracteres)',if(!restaurar)'Repetir contraseña de la copia']);
    if(!mounted || claves==null || guardando) return;
    if(claves[1].length<12 || claves[1].length>128 || (!restaurar && claves[1]!=claves[2])){
      mensajeArchivo('Comprueba la contraseña de la copia (12 a 128 caracteres).');return;
    }
    setState(()=>guardando=true);
    try {
      if(restaurar){
        if(!await AdminOfflineRepository.comprobarAcceso(claves[0]))throw StateError('Contraseña administrativa incorrecta');
        final texto=await ArchivosComerciales.abrirCopia(claves[1]);
        if(texto==null)return;
        await AdminOfflineRepository.restaurarCopia(texto,claves[0]);
        mensajeArchivo('Copia recuperada correctamente');
        await cargar();
      }else{
        final texto=await AdminOfflineRepository.prepararCopia(claves[0]);
        final ok=await ArchivosComerciales.guardarCopia(texto,claves[1]);
        if(ok)mensajeArchivo('Copia cifrada guardada. Conserva el archivo y su contraseña fuera del celular.');
      }
    }catch(e){mensajeArchivo(e.toString().replaceFirst('Bad state: ',''));}
    finally{if(mounted)setState(()=>guardando=false);}
  }

  Future<void> exportarCsv(String tipo, {String formato='csv'}) async {
    if(guardando)return;
    setState(()=>guardando=true);
    try {
      final filas = tipo=='auditoria' ? items : ((datos[tipo=='ventas'?'diario':'top'] as List?)??const []).whereType<Map>().toList();
      final columnas = switch(tipo){
        'ventas'=>['fecha','ventas','cobros','pedidos'],
        'productos'=>['nombre_producto','cantidad','importe'],
        _=>['fecha','actor','accion','referencias'],
      };
      final nombre='dorada_${tipo}_${DateTime.now().toIso8601String().substring(0,10)}.$formato';
      final titulo=tipo=='auditoria'?'Historial de actividades':tipo=='ventas'?'Ventas y cobros · $periodoGraficas':'Productos más vendidos · $periodoGraficas';
      final ok=formato=='csv'
        ?await ArchivosComerciales.guardarCsv(nombre,ArchivosComerciales.csv(columnas,filas))
        :await ArchivosComerciales.guardarReporte(nombre,formato,titulo,columnas,filas);
      if(ok)mensajeArchivo('Reporte ${formato.toUpperCase()} guardado correctamente');
    }catch(e){mensajeArchivo(e.toString().replaceFirst('Bad state: ',''));}
    finally{if(mounted)setState(()=>guardando=false);}
  }

  Widget menuExportar(String tipo,String texto)=>PopupMenuButton<String>(
    tooltip:'Exportar $texto',onSelected:(formato)=>exportarCsv(tipo,formato:formato),
    itemBuilder:(_)=>const [
      PopupMenuItem(value:'pdf',child:Text('Documento PDF')),
      PopupMenuItem(value:'xlsx',child:Text('Libro Excel (.xlsx)')),
      PopupMenuItem(value:'csv',child:Text('Archivo CSV')),
    ],
    enabled:!guardando,child:Padding(padding:const EdgeInsets.all(12),child:Row(
      mainAxisSize:MainAxisSize.min,children:[const Icon(Icons.download_outlined),const SizedBox(width:6),Text(texto)])),
  );

  Widget analisis(Map<String,dynamic> datosReporte, {bool error = false}) {
    return DashboardGraficas(
      datos: datosReporte,
      periodo: periodoGraficas,
      error: error,
      onPeriodo: (v) {
        if (v == periodoGraficas || guardando) return;
        setState(() => periodoGraficas = v);
        cargar();
      },
      onActualizar: cargar,
    );
  }

  Widget registro(String heading, String detalle, IconData icon,
      {String? cifra, Widget? accion}) => Card(
    child: Padding(padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(width: 44, height: 44,
            decoration: BoxDecoration(color: AppColors.goldSoft, borderRadius: BorderRadius.circular(14)),
            child: Icon(icon, color: AppColors.goldDark, size: 23)),
          const SizedBox(width: 12),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(heading, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900)),
            const SizedBox(height: 5),
            Text(detalle, style: const TextStyle(fontSize: 13, color: AppColors.muted, height: 1.45)),
          ])),
        ]),
        if (cifra != null || accion != null) ...[
          const Divider(height: 22),
          if (cifra != null) Text(cifra, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w900)),
          if (accion != null) Align(alignment: Alignment.centerRight, child: accion),
        ],
      ])));

  Widget metrica(String heading, Object? valor, IconData icon,
      double ancho) {
    final destacado = heading == 'Ventas S/' || heading == 'Cobrado S/';
    final alerta = heading == 'Stock bajo' || heading == 'Pendientes';
    final acento = alerta ? AppColors.danger : AppColors.goldDark;
    return SizedBox(width: ancho, child: MetalSurface(
      dark: destacado,
      padding: const EdgeInsets.all(16),
      radius: 22,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Container(width: 42, height: 42, decoration: BoxDecoration(color: destacado ? Colors.white12 : acento.withValues(alpha: .10), borderRadius: BorderRadius.circular(13)),
            child: Icon(icon, color: destacado ? AppColors.gold : acento, size: 22)),
          const Spacer(),
        ]),
        const SizedBox(height: 16),
        AnimatedSwitcher(duration: Duration(milliseconds: MediaQuery.of(context).disableAnimations ? 0 : 260), child: Align(key: ValueKey(valor?.toString()), alignment: Alignment.centerLeft, child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text((valor ?? '—').toString(),
          style: TextStyle(fontSize: 29, letterSpacing: -.8, fontWeight: FontWeight.w900, color: destacado ? Colors.white : AppColors.ink))))),
        const SizedBox(height: 5),
        Text(heading, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: destacado ? Colors.white70 : AppColors.muted)),
      ]),
    ));
  }

  Widget modulo(String nombre, String detalle, IconData icon,
      String destino) => Card(
        elevation: 0,
        margin: const EdgeInsets.only(bottom: 10),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(17),
          side: const BorderSide(color: AppColors.border)),
        child: ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          leading: Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(color: AppColors.goldSoft,
                borderRadius: BorderRadius.circular(12)),
            child: Icon(icon, color: AppColors.goldDark)),
          title: Text(nombre, style: const TextStyle(fontWeight: FontWeight.w800)),
          subtitle: Text(detalle),
          trailing: const Icon(Icons.chevron_right_rounded, color: AppColors.muted),
          onTap: () => navegar(destino)));

  List<Widget> contenido() {
    if (vista == 'mas') return [
      encabezado('Menú de gestión', 'Elige qué deseas administrar.'),
      if (permitido('productos') || permitido('inventario') || permitido('proveedores')) ...[
        encabezado('Catálogo e inventario', 'Organiza los repuestos y las existencias.'),
        if (permitido('productos')) modulo('Categorías', 'Crear o editar tipos de repuestos', Icons.category_outlined, 'categorias'),
        if (permitido('productos')) modulo('Marcas', 'Administrar marcas de productos', Icons.sell_outlined, 'marcas'),
        if (permitido('inventario')) modulo('Movimientos de stock', 'Consultar entradas y salidas (kardex)', Icons.warehouse_outlined, 'inventario'),
        if (permitido('inventario')) modulo('Compras a proveedores', 'Registrar y consultar compras', Icons.shopping_cart_outlined, 'compras'),
        if (permitido('proveedores')) modulo('Proveedores', 'Administrar datos de proveedores', Icons.local_shipping_outlined, 'proveedores'),
        const SizedBox(height: 12),
      ],
      if (permitido('clientes') || permitido('pagos') || permitido('reportes')) ...[
        encabezado('Ventas y clientes', 'Consulta y gestiona la actividad comercial.'),
        if (permitido('clientes')) modulo('Clientes', 'Editar datos, cuentas y direcciones', Icons.people_outline, 'clientes'),
        if (permitido('clientes')) modulo('Soporte', 'Responder consultas de clientes', Icons.support_agent_outlined, 'soporte'),
        if (permitido('pagos')) modulo('Comprobantes', 'Consultar boletas y facturas', Icons.description_outlined, 'comprobantes'),
        if (permitido('reportes')) modulo('Reportes', 'Consultar ventas y productos más vendidos', Icons.bar_chart, 'reportes'),
        if(widget.modoLocal && rol=='Administrador') ...[
          modulo('Caja','Apertura, movimientos y cierre de efectivo',Icons.point_of_sale_rounded,'caja'),
          modulo('Finanzas','Cobros, gastos, reembolsos y cuentas pendientes',Icons.account_balance_wallet_outlined,'finanzas'),
          modulo('Devoluciones','Registrar devoluciones completas y recuperar stock',Icons.assignment_return_outlined,'devoluciones'),
          modulo('Garantías','Registrar y resolver solicitudes de garantía',Icons.verified_outlined,'garantias'),
          modulo('Clientes frecuentes','Consulta compras completadas y clientes recurrentes',Icons.workspace_premium_outlined,'clientes_frecuentes'),
        ],
        const SizedBox(height: 12),
      ],
      if (rol == 'Administrador') ...[
        encabezado('Administración', 'Datos y ajustes de la empresa.'),
        if (!widget.modoLocal) modulo('Personal', 'Administrar cuentas, roles y permisos', Icons.manage_accounts_outlined, 'personal'),
        modulo('Configuración', 'Datos de empresa y delivery', Icons.settings_outlined, 'configuracion'),
        modulo('Historial de actividades', 'Registro de acciones administrativas', Icons.history_rounded, 'auditoria'),
        if(widget.modoLocal) ...[
          Card(child:ListTile(leading:const Icon(Icons.lock_outline),title:const Text('Cambiar contraseña administrativa'),
            subtitle:const Text('Protege el acceso del propietario'),onTap:guardando?null:cambiarClaveAdmin)),
          Card(child:ListTile(leading:const Icon(Icons.backup_outlined),title:const Text('Guardar copia cifrada'),
            subtitle:const Text('Exporta tus datos a un archivo protegido'),onTap:guardando?null:()=>gestionarCopia(false))),
          Card(child:ListTile(leading:const Icon(Icons.restore_rounded),title:const Text('Recuperar copia de seguridad'),
            subtitle:const Text('Solo para una instalación nueva'),onTap:guardando?null:()=>gestionarCopia(true))),
        ],
      ],
    ];
    if (vista == 'resumen') {
      final r = datos['resumen'] is Map
        ? Map<String, dynamic>.from(datos['resumen'] as Map)
        : <String, dynamic>{};
      final identidad=datos['identidad'] is Map?Map<String,dynamic>.from(datos['identidad'] as Map):<String,dynamic>{};
      final ultimos = ((datos['ultimos_pedidos'] as List?) ?? const [])
          .whereType<Map>();
      return [
        MetalSurface(
          margin: const EdgeInsets.only(bottom: 20),
          padding: const EdgeInsets.all(22),
          radius: 26,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${(identidad['nombre_comercial']??'Dorada Motors').toString().toUpperCase()}  /  GESTIÓN', style: const TextStyle(color: AppColors.gold, fontSize: 11, letterSpacing: 1.5, fontWeight: FontWeight.w900)),
            const SizedBox(height: 14),
            Text('Bienvenido, ' + nombre, style: const TextStyle(color: Colors.white, fontSize: 25, fontWeight: FontWeight.w900)),
            const SizedBox(height: 8),
            const Text('Control de operaciones comerciales', style: TextStyle(color: Colors.white70)),
            const SizedBox(height: 18),
            Wrap(spacing: 8, runSpacing: 8, children: [
              if (permitido('productos')) FilledButton.icon(onPressed: () => navegar('productos'), style: FilledButton.styleFrom(backgroundColor: AppColors.gold, foregroundColor: AppColors.navy), icon: const Icon(Icons.inventory_2_outlined), label: const Text('Inventario')),
              if (permitido('pedidos')) FilledButton.icon(onPressed: () => navegar('pedidos'), style: FilledButton.styleFrom(backgroundColor: const Color(0xFF414650), foregroundColor: Colors.white), icon: const Icon(Icons.receipt_long_outlined), label: const Text('Pedidos')),
            ]),
          ]),
        ),
        encabezado('Indicadores clave', 'Resumen de tus operaciones.'),
        LayoutBuilder(builder: (context, constraints) {
          final columnas = constraints.maxWidth >= 720 ? 4
              : constraints.maxWidth >= 480 ? 3 : 2;
          const espacio = 10.0;
          final ancho = (constraints.maxWidth -
              espacio * (columnas - 1)) / columnas;
          return Wrap(spacing: espacio, runSpacing: espacio, children: [
            metrica('Ventas S/', r['ventas'], Icons.trending_up, ancho),
            metrica('Cobrado S/', r['cobrado'], Icons.payments_outlined, ancho),
            metrica('Productos', r['productos'], Icons.inventory_2_outlined, ancho),
            metrica('Clientes', r['clientes'], Icons.people_outline, ancho),
            metrica('Pedidos', r['pedidos'], Icons.receipt_long_outlined, ancho),
            metrica('Pendientes', r['pendientes'], Icons.pending_outlined, ancho),
            metrica('Stock bajo', r['stock_bajo'], Icons.warning_amber, ancho),
          ]);
        }),
        const SizedBox(height: 20),
        if (permitido('reportes')) analisis(
          datos['analitica'] is Map ? Map<String,dynamic>.from(datos['analitica'] as Map) : {},
          error: datos['error_analitica'] == true,
        ),
        const SizedBox(height: 12),
        estadoOperaciones(r),
        const SizedBox(height: 12),
        encabezado('Accesos de trabajo', 'Gestiona las operaciones de la tienda.'),
        if (permitido('clientes')) modulo('Clientes', 'Administrar cuentas y datos', Icons.people_outline, 'clientes'),
        if (permitido('inventario')) modulo('Movimientos de stock', 'Consultar el kardex', Icons.warehouse_outlined, 'inventario'),
        if (permitido('reportes')) modulo('Reportes de ventas', 'Consultar estadísticas reales', Icons.bar_chart_rounded, 'reportes'),
        if(widget.modoLocal && rol=='Administrador') modulo('Caja','Controlar el efectivo de la tienda',Icons.point_of_sale_rounded,'caja'),
        const SizedBox(height: 12),
        encabezado('Últimos pedidos',
          'Consulta los movimientos más recientes.'),
        for (final p in ultimos) registro('Pedido #' +
            p['id_pedido'].toString(), p['nombres'].toString() + ' ' +
            p['apellidos'].toString() + ' · ' +
            p['estado_pedido'].toString(), Icons.receipt_long_outlined,
            cifra: 'S/ ' + p['total'].toString()),
        if (ultimos.isEmpty) const Text('Sin pedidos.'),
      ];
    }
    if (vista == 'productos') return [
      encabezado('Catálogo de productos',
          'Agrega artículos o edita precios, fotos y stock.'),
      Wrap(spacing:8,runSpacing:4,children:[
        for(final op in const {'todos':'Todos','bajo':'Stock bajo','agotado':'Agotados'}.entries)
          ChoiceChip(label:Text(op.value),selected:filtroStock==op.key,
            onSelected:(_)=>setState(()=>filtroStock=op.key)),
      ]),
      for (final p in productosFiltrados) Card(child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(children: [
          Container(width: 86, height: 96, padding: const EdgeInsets.all(8), decoration: BoxDecoration(color: AppColors.background, borderRadius: BorderRadius.circular(16)), child:
            widget.modoLocal && !kIsWeb &&
              (p['imagen_url']?.toString() ?? '').startsWith('/')
            ? Image.file(File(p['imagen_url'].toString()),
                fit: BoxFit.contain,
                errorBuilder: (_, _, _) => const Icon(Icons.image_not_supported))
            : ProductImage(
                source: ProductImageUrl.resolver(
                  p['imagen_url']?.toString(), ApiService.baseUrl))),
          const SizedBox(width: 10),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(p['nombre_producto']?.toString() ?? '',
                  style: const TextStyle(fontWeight: FontWeight.bold)),
              Text(p['nombre_marca'].toString() + ' · ' +
                  p['nombre_categoria'].toString(),
                  style: const TextStyle(fontSize: 12)),
              if((p['codigo_barras']??'').toString().isNotEmpty) Text('Código: ${p['codigo_barras']}'),
              Text('S/ ' + p['precio'].toString(), style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w900)),
              Text('Stock: ' + p['stock'].toString() + (nivelStock(p)==0?' · Agotado':nivelStock(p)==1?' · Bajo':' · Disponible'),
                style: TextStyle(color: nivelStock(p)==2 ? AppColors.success : nivelStock(p)==0 ? AppColors.danger : AppColors.goldDark, fontWeight: FontWeight.w700)),
              Align(alignment: Alignment.centerRight,
                child: Wrap(spacing: 4, children: [
                  TextButton.icon(
                    onPressed: guardando ? null : () => editarProducto(p),
                    icon: const Icon(Icons.edit, size: 17),
                    label: const Text('Editar')),
                  if (widget.modoLocal) TextButton.icon(
                    onPressed: guardando ? null : () async {
                      if (await confirmar('¿Archivar este producto local? '
                          'Conservará su historial de movimientos.') && mounted) {
                        await ejecutar({'accion': 'producto_archivar',
                            'id_producto': p['id_producto']});
                      }
                    },
                    icon: const Icon(Icons.archive_outlined, size: 17),
                    label: const Text('Archivar')),
                ])),
            ])),
        ]),
      )),
      if (productosFiltrados.isEmpty) const Text('No hay productos con este filtro.'),
    ];
    if (vista == 'pedidos') return [
      encabezado('Pedidos', 'Registra ventas, revisa detalles y estados.'),
      if(widget.modoLocal)botonAgregar('Venta rápida en mostrador',()=>registrarVenta(directa:true)),
      botonAgregar('Registrar pedido', ()=>registrarVenta()),
      for (final p in items) registro(
        'Pedido #' + p['id_pedido'].toString(),
        p['nombres'].toString() + ' ' + p['apellidos'].toString() +
        '\n' + p['estado_pedido'].toString() + ' · ' +
        p['fecha_pedido'].toString(),
        Icons.receipt_long_outlined,
        cifra: 'S/ ' + p['total'].toString(),
        accion: Wrap(spacing: 4, children: [
          TextButton(onPressed: guardando ? null : () => verDetallePedido(p),
            child: const Text('Detalle')),
          if (['Pendiente', 'Pagado', 'Procesando'].contains(
              p['estado_pedido']?.toString()))
            TextButton(
              onPressed: guardando ? null : () => cancelarPedido(p),
              child: const Text('Cancelar')),
          if (['Pendiente', 'Pagado', 'Procesando', 'Enviado']
              .contains(p['estado_pedido']?.toString()))
            TextButton(
              onPressed: guardando ? null : () => cambiarEstado(p),
              child: const Text('Estado')),
        ])),
      if (items.isEmpty) const Text('No hay pedidos.'),
    ];
    if (vista == 'pagos') return [
      encabezado('Pagos', 'Registrar abonos y verificar los estados de cobro.'),
      botonAgregar('Registrar pago o abono', registrarAbono),
      for (final p in items) registro(
        'Pago #' + p['id_pago'].toString() +
        ' · Pedido #' + p['id_pedido'].toString(),
        p['metodo_pago'].toString() + ' · ' + p['estado_pago'].toString() +
        '\n' + p['nombres'].toString() + ' ' + p['apellidos'].toString(),
        Icons.payments_outlined, cifra: 'S/ ' + p['monto'].toString(),
        accion: TextButton(
          onPressed: guardando ? null : () => cambiarEstadoPago(p),
          child: const Text('Cambiar estado'))),
      if (items.isEmpty) const Text('No hay pagos.'),
    ];
    if (vista == 'categorias' || vista == 'marcas') {
      final tipo = vista == 'categorias' ? 'categoria' : 'marca';
      final nombreCampo = tipo == 'categoria'
          ? 'nombre_categoria' : 'nombre_marca';
      final idCampo = tipo == 'categoria' ? 'id_categoria' : 'id_marca';
      return [
        encabezado(titulo(vista), 'Registros disponibles para los productos.'),
        botonAgregar('Agregar ' + tipo,
            () => guardarCatalogo(tipo)),
        for (final item in items) Card(child: ListTile(
          title: Text(item[nombreCampo]?.toString() ?? ''),
          subtitle: Text('Código ' + item[idCampo].toString()),
          trailing: Wrap(spacing: 4, children: [
            IconButton(
              icon: const Icon(Icons.edit_outlined),
              tooltip: 'Editar',
              onPressed: guardando ? null : () => guardarCatalogo(tipo, item)),
            IconButton(
              icon: const Icon(Icons.delete_outline),
              tooltip: 'Eliminar',
              onPressed: guardando ? null : () => eliminarCatalogo(tipo, item)),
          ]),
        )),
        if (items.isEmpty) const Text('No hay registros.'),
      ];
    }
    if (vista == 'clientes') return [
      encabezado('Clientes', widget.modoLocal
          ? 'Consulta y administra los datos de tus clientes.'
          : 'Registra, edita, bloquea y revisa direcciones.'),
      botonAgregar('Registrar cliente', () => guardarCliente()),
      for (final p in items) registro(
        p['nombres'].toString() + ' ' + p['apellidos'].toString(),
        p['correo'].toString() + '\n' +
        (p['telefono']?.toString() ?? '') + ' · ' + p['estado'].toString(),
        Icons.person_outline, cifra: 'ID ' + p['id_usuario'].toString(),
        accion: PopupMenuButton<String>(
          tooltip: 'Acciones del cliente',
          onSelected: (opcion) {
            if (opcion == 'editar') {
              guardarCliente(p);
            } else if (opcion == 'direcciones') {
              abrirDirecciones(p);
            } else if (opcion == 'estado') {
              cambiarEstadoCliente(p);
            }
          },
          itemBuilder: (ctx) => [
            const PopupMenuItem(value: 'editar', child: Text('Editar datos')),
            const PopupMenuItem(value: 'direcciones', child: Text('Direcciones')),
            PopupMenuItem(value: 'estado',
                child: Text(p['estado'] == 'Activo' ? 'Bloquear' : 'Activar')),
          ],
          icon: const Icon(Icons.more_vert),
        )),
      if (items.isEmpty) const Text('No hay clientes.'),
    ];
    if (vista == 'direcciones') return [
      encabezado('Direcciones del cliente',
          'Registra y actualiza direcciones de entrega.'),
      botonAgregar('Nueva dirección', () => guardarDireccion()),
      for (final p in items) Card(child: ListTile(
        leading: const Icon(Icons.location_on_outlined),
        title: Text(p['direccion_detalle']?.toString() ?? ''),
        subtitle: Text(
          p['distrito'].toString() + ', ' +
          p['provincia'].toString() + ', ' +
          p['departamento'].toString() +
          '\n' + (p['referencia']?.toString() ?? '')),
        trailing: PopupMenuButton<String>(
          onSelected: (opcion) {
            if (opcion == 'editar') guardarDireccion(p);
            if (opcion == 'eliminar') eliminarDireccion(p);
          },
          itemBuilder: (ctx) => const [
            PopupMenuItem(value: 'editar', child: Text('Editar')),
            PopupMenuItem(value: 'eliminar', child: Text('Eliminar')),
          ],
        ),
      )),
      if (items.isEmpty) const Text('El cliente no tiene direcciones.'),
    ];
    if (vista == 'personal') return [
      encabezado('Personal administrativo',
          'Gestiona roles y accesos de empleados desde el celular.'),
      botonAgregar('Crear empleado', () => guardarPersonal()),
      for (final p in items) registro(
        p['nombres'].toString() + ' ' + p['apellidos'].toString(),
        p['correo'].toString() + '\n' +
        p['rol_sistema'].toString() + ' · ' + p['estado'].toString(),
        Icons.manage_accounts_outlined,
        accion: TextButton.icon(
          onPressed: guardando ? null : () => guardarPersonal(p),
          icon: const Icon(Icons.edit_outlined),
          label: const Text('Editar')),
      ),
      if (items.isEmpty) const Text('No hay personal administrativo.'),
    ];
    if (vista == 'inventario') return [
      encabezado('Kardex', 'Stock anterior, stock nuevo y motivo del cambio.'),
      botonAgregar('Registrar entrada o salida', moverInventario),
      for (final p in items) registro(
        p['nombre_producto'].toString(),
        p['tipo_movimiento'].toString() + ' · ' +
        (p['motivo']?.toString() ?? '') + '\n' +
        p['fecha_movimiento'].toString(),
        Icons.compare_arrows,
        cifra: p['stock_anterior'].toString() + ' → ' +
            p['stock_nuevo'].toString()),
      if (items.isEmpty) const Text('Sin movimientos.'),
    ];
    if (vista == 'proveedores') return [
      encabezado('Proveedores', widget.modoLocal
          ? 'Registra y actualiza los datos de proveedores.'
          : 'Registra y actualiza los datos de proveedores.'),
      botonAgregar('Nuevo proveedor', () => guardarProveedor()),
      for (final p in items) Card(child: Column(children: [
        ListTile(
          title: Text(p['razon_social']?.toString() ?? ''),
          subtitle: Text((p['ruc']?.toString() ?? '') + ' · ' +
            (p['telefono']?.toString() ?? '') + '\n' +
            (p['correo']?.toString() ?? '') + ' · ' +
            p['estado'].toString()),
        ),
        Row(mainAxisAlignment: MainAxisAlignment.end, children: [
          TextButton.icon(
            icon: const Icon(Icons.edit_outlined),
            onPressed: guardando ? null : () => guardarProveedor(p),
            label: const Text('Editar')),
          TextButton.icon(
            icon: const Icon(Icons.delete_outline),
            onPressed: guardando ? null : () => eliminarProveedor(p),
            label: const Text('Eliminar')),
        ]),
      ])),
      if (items.isEmpty) const Text('No hay proveedores.'),
    ];
    if (vista == 'compras') return [
      encabezado('Compras a proveedores', widget.modoLocal
          ? 'Registra compras y administra las existencias.'
          : 'Registra compras y administra las existencias.'),
      botonAgregar('Registrar compra', registrarCompra),
      for (final p in items) registro(
        'Compra #' + p['id_compra'].toString() +
        ' · ' + p['razon_social'].toString(),
        p['estado'].toString() + ' · ' + p['fecha_compra'].toString() +
          (widget.modoLocal?'\nPagado: ${monedaComercial(p['pagado'])} · Saldo: ${p['saldo']==null?'Por verificar':monedaComercial(p['saldo'])}':''),
        Icons.shopping_cart_outlined, cifra: 'S/ ' + p['total'].toString(),
        accion: Wrap(spacing:4,children:[
          if(widget.modoLocal&&p['estado']!='Anulado'&&(p['saldo']==null||(double.tryParse(p['saldo'].toString())??0)>0))
            TextButton(onPressed:guardando?null:()=>pagarProveedor(p),child:Text(p['saldo']==null?'Verificar saldo':'Registrar abono')),
          TextButton(onPressed:guardando?null:()=>cambiarCompra(p),child:Text(p['estado']=='Anulado'?'Reactivar':'Anular')),
        ])),
      if (items.isEmpty) const Text('Aún no hay compras.'),
    ];
    if (vista == 'comprobantes') return [
      encabezado('Comprobantes',
          'Comprobantes internos. No reemplazan los documentos de SUNAT.'),
      botonAgregar('Emitir comprobante', emitirComprobante),
      for (final p in items) registro(
        p['tipo_comprobante'].toString() +
        ' ' + p['numero_comprobante'].toString(),
        'Pedido #' + p['id_pedido'].toString() + ' · ' +
        p['nombres'].toString() + ' ' + p['apellidos'].toString() +
        '\n' + p['fecha_emision'].toString(),
        Icons.description_outlined, cifra: 'S/ ' + p['total'].toString(),
        accion:TextButton.icon(
          onPressed:guardando?null:()=>verComprobante(p),
          icon:const Icon(Icons.visibility_outlined,size:17),
          label:const Text('Ver'))),
      if (items.isEmpty) const Text('No hay comprobantes.'),
    ];
    if (vista == 'soporte') return [
      encabezado('Atención al cliente',
          'Responde las consultas recibidas desde la aplicación móvil.'),
      for (final p in items) registro(
        'Solicitud #' + p['id_solicitud'].toString() +
        ' · ' + p['asunto'].toString(),
        p['nombres'].toString() + ' ' + p['apellidos'].toString() +
        '\n' + p['mensaje'].toString() +
        '\nEstado: ' + p['estado'].toString() +
        '\nRespuesta: ' + (p['respuesta']?.toString() ?? 'Pendiente'),
        Icons.support_agent_outlined,
        accion: TextButton(
          onPressed: guardando ? null : () => responderSoporte(p),
          child: const Text('Responder'))),
      if (items.isEmpty) const Text('No hay consultas.'),
    ];
    if (vista == 'configuracion') {
      final d = datos['configuracion'] is Map
        ? Map<String, dynamic>.from(datos['configuracion'] as Map)
        : <String, dynamic>{};
      return [
        encabezado('Configuración de la empresa',
            widget.modoLocal
              ? 'Estos valores afectan únicamente las ventas locales.'
              : 'Los valores se usan también en el checkout del cliente.'),
        registro(d['nombre_comercial']?.toString() ?? 'Dorada Motors',
            'Razón social: ' + (d['razon_social']?.toString() ?? '') +
            '\nIGV: ' + (d['igv']?.toString() ?? '-') + '%' +
            ' · Delivery: S/ ' + (d['costo_delivery']?.toString() ?? '-'),
            Icons.store_outlined),
        if(widget.modoLocal) Card(child:ListTile(leading:IdentidadTienda(config:d,size:48),title:const Text('Logotipo comercial'),trailing:IconButton(tooltip:'Cambiar logotipo',onPressed:guardando?null:cambiarLogoTienda,icon:const Icon(Icons.image_outlined)))),
        if(widget.modoLocal&&(d['logo_base64']??'').toString().isNotEmpty) TextButton(onPressed:guardando?null:()=>ejecutar({'accion':'identidad_guardar','logo_base64':''}),child:const Text('Restaurar logotipo original')),
        const SizedBox(height: 12),
        FilledButton.icon(
          onPressed: guardando ? null : guardarEmpresa,
          icon: const Icon(Icons.edit_outlined),
          label: const Text('Editar datos de la empresa')),
      ];
    }
    if(vista=='caja') {
      final caja=datos['caja'] is Map?Map<String,dynamic>.from(datos['caja'] as Map):null;
      final movs=((datos['movimientos'] as List?)??const []).whereType<Map>();
      return [
        encabezado('Control de caja','Solo efectivo confirmado. Los pagos digitales no aumentan el dinero físico.'),
        if(caja==null) ...[
          registro('Caja cerrada','Abre una nueva caja con el efectivo inicial.',Icons.point_of_sale_rounded),
          botonAgregar('Abrir caja',()=>formularioCaja('caja_abrir')),
        ]else ...[
          registro('Efectivo esperado','Fondo: ${monedaComercial(caja['fondo'])}\nCobros: ${monedaComercial(caja['cobros_efectivo'])}\nOtros ingresos: ${monedaComercial(caja['ingresos'])}\nGastos: ${monedaComercial(caja['gastos'])}\nReembolsos: ${monedaComercial(caja['reembolsos'])}',
              Icons.account_balance_wallet_outlined,cifra:monedaComercial(caja['esperado'])),
          Wrap(spacing:8,runSpacing:8,children:[
            FilledButton.icon(onPressed:guardando?null:()=>registrarVenta(directa:true),icon:const Icon(Icons.shopping_cart_checkout),label:const Text('Venta rápida')),
            FilledButton.icon(onPressed:guardando?null:()=>formularioCaja('caja_movimiento',caja),icon:const Icon(Icons.swap_vert),label:const Text('Registrar movimiento')),
            OutlinedButton.icon(onPressed:guardando?null:()=>formularioCaja('caja_cerrar',caja),icon:const Icon(Icons.lock_outline),label:const Text('Cerrar caja')),
          ]),
          encabezado('Movimientos de caja','Ingresos, gastos y reembolsos registrados.'),
          for(final m in movs) registro('${m['tipo']} · ${m['motivo']}',m['fecha'].toString(),Icons.receipt_outlined,cifra:monedaComercial(m['monto'])),
          if(movs.isEmpty) const Text('Sin movimientos manuales.'),
        ],
        const SizedBox(height:12),
        encabezado('Cierres anteriores','Cada cierre conserva el importe esperado y el contado.'),
        for(final c in items.where((p)=>p['estado']=='Cerrada')) registro('Caja #${c['id_caja']}','${c['fecha_apertura']} — ${c['fecha_cierre']}\nEsperado: ${monedaComercial(c['esperado'])}\nContado: ${monedaComercial(c['contado'])}',Icons.history,cifra:'Diferencia: ${monedaComercial(c['diferencia'])}'),
      ];
    }
    if(vista=='finanzas') return [
      encabezado('Finanzas','Resumen de operaciones comerciales registradas; no representa utilidad contable.'),
      Wrap(spacing:6,children:[
        for(final op in const {'hoy':'Hoy','semana':'7 días','mes':'Mes','anio':'Año'}.entries)
          ChoiceChip(label:Text(op.value),selected:periodoGraficas==op.key,onSelected:(_){
            if(guardando)return;
            setState(()=>periodoGraficas=op.key);cargar();
          }),
      ]),
      for(final m in const {'ventas':'Ventas brutas','cobros':'Cobros confirmados','reembolsos':'Reembolsos registrados','gastos':'Gastos de caja','otros_ingresos':'Otros ingresos de caja','compras':'Compras registradas (no necesariamente pagadas)','flujo':'Flujo registrado (sin pagos de compras no registrados)'}.entries)
        registro(m.value,'Periodo seleccionado',Icons.account_balance_wallet_outlined,cifra:monedaComercial(datos[m.key])),
      registro('Margen bruto de repuestos con costo registrado','No incluye impuestos, gastos ni delivery. ${datos['lineas_sin_costo']??0} líneas sin costo histórico; el margen puede ser parcial.',Icons.trending_up,cifra:monedaComercial(datos['margen_conocido'])),
      registro('Pagos a proveedores','Abonos confirmados en el periodo (efectivo incluido en gastos de caja).',Icons.local_shipping_outlined,cifra:monedaComercial(datos['pagos_proveedor'])),
      registro('Cuentas por pagar','Saldo actual de compras con control de pagos habilitado.',Icons.receipt_long_outlined,cifra:monedaComercial(datos['por_pagar'])),
      encabezado('Cuentas por cobrar','Saldos actuales de todos los pedidos activos.'),
      registro('Saldo pendiente total','Sin pedidos cancelados o devueltos.',Icons.payments_outlined,cifra:monedaComercial(datos['por_cobrar'])),
      for(final p in items) registro(p['nombre'].toString(),'${p['pedidos']} pedido(s) con saldo',Icons.person_outline,cifra:monedaComercial(p['saldo'])),
      if(items.isEmpty) const Text('No hay cuentas por cobrar.'),
    ];
    if(vista=='clientes_frecuentes') return [
      encabezado('Clientes frecuentes','Historial de compras completadas. Excluye ventas devueltas y consumidor final.'),
      for(final p in items) registro(p['nombre'].toString(),'${p['compras']} compras completadas',Icons.workspace_premium_outlined,cifra:monedaComercial(p['total'])),
      if(items.isEmpty) const Text('Todavía no hay clientes con compras completadas.'),
    ];
    if(vista=='garantias') return [
      encabezado('Garantías','Solicitudes asociadas a un repuesto vendido. La resolución es administrativa; no modifica automáticamente stock ni pagos.'),
      botonAgregar('Registrar solicitud',registrarGarantia),
      for(final p in items) registro('Garantía #${p['id_garantia']} · ${p['producto']}',
        'Pedido #${p['id_pedido']} · ${p['estado']}\n${p['motivo']}\n${p['resolucion']??''}',Icons.verified_outlined,
        accion:p['estado']=='En revisión'?TextButton(onPressed:guardando?null:()=>resolverGarantia(p),child:const Text('Resolver')):null),
      if(items.isEmpty) const Text('No hay solicitudes de garantía.'),
    ];
    if(vista=='devoluciones') return [
      encabezado('Devoluciones','Devolución completa de pedidos pagados y entregados. Solo repuestos que puedan volver a venderse.'),
      botonAgregar('Registrar devolución completa',registrarDevolucion),
      for(final p in items) registro('Devolución #${p['id_devolucion']} · Pedido #${p['id_pedido']}','${p['fecha']}\n${p['motivo']}',Icons.assignment_return_outlined,cifra:monedaComercial(p['total'])),
      if(items.isEmpty) const Text('No hay devoluciones registradas.'),
    ];
    if (vista == 'auditoria') return [
      encabezado('Historial de actividades','Últimas acciones registradas. No incluye contraseñas ni tokens.'),
      if(ArchivosComerciales.disponible) menuExportar('auditoria','Exportar historial'),
      for(final p in items) registro((p['accion']??'Acción').toString().replaceAll('_',' '),
        '${p['fecha']} · ${p['actor'] ?? p['usuario'] ?? 'Personal'}\n${p['referencias'] ?? p['detalle'] ?? ''}',Icons.history_rounded),
      if(items.isEmpty) const Text('Todavía no hay acciones registradas.'),
    ];
    if (vista == 'reportes') {
      return [
        encabezado('Reportes y análisis', 'Consulta ventas, cobros y productos del periodo seleccionado.'),
        if(ArchivosComerciales.disponible) Wrap(spacing:8,runSpacing:4,children:[
          menuExportar('ventas','Exportar ventas'),
          menuExportar('productos','Exportar productos'),
        ]),
        analisis(datos),
      ];
    }
    return [const Text('Sección no disponible')];
  }
}

class _ProductoEditor extends StatefulWidget {
  final Map<String, dynamic>? producto;
  final List<Map<String, dynamic>> categorias, marcas;
  final bool modoLocal;
  const _ProductoEditor({required this.producto,
      required this.categorias, required this.marcas,
      this.modoLocal = false});
  @override
  State<_ProductoEditor> createState() => _ProductoEditorState();
}

class _ProductoEditorState extends State<_ProductoEditor> {
  final form = GlobalKey<FormState>();
  late final Map<String, dynamic> valores;
  XFile? fotoNueva;
  Uint8List? imagenPrevia;
  bool subiendo = false;
  int revisionCodigo=0;

  Future<void> elegirFoto() async {
    try {
      final archivo = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 1400,
        imageQuality: 83,
      );
      if (archivo == null) return;
      final bytes = await archivo.readAsBytes();
      if (bytes.length > 3 * 1024 * 1024) {
        throw StateError('La foto debe ser menor de 3 MB');
      }
      if (!mounted) return;
      setState(() { fotoNueva = archivo; imagenPrevia = bytes; });
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error.toString().replaceFirst('Bad state: ', ''))));
    }
  }

  Future<void> guardarProducto() async {
    if (subiendo || !(form.currentState?.validate() ?? false)) return;
    setState(() => subiendo = true);
    try {
      if (fotoNueva != null) {
        valores['imagen_url'] = widget.modoLocal
            ? await AdminOfflineRepository.guardarFoto(fotoNueva!)
            : await AdminMobileApi.subirFotografia(fotoNueva!);
      }
      if (!mounted) return;
      Navigator.of(context).pop(valores);
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error.toString().replaceFirst('Bad state: ', ''))));
    } finally {
      if (mounted) setState(() => subiendo = false);
    }
  }

  @override
  void initState() {
    super.initState();
    final p = widget.producto ?? {};
    valores = {
      'id_producto': p['id_producto'] ?? 0,
      'nombre_producto': p['nombre_producto'] ?? '',
      if(widget.modoLocal)'codigo_barras':p['codigo_barras']??'',
      if(widget.modoLocal)'costo_unitario':p['costo_unitario']?.toString()??'',
      'descripcion': p['descripcion'] ?? '',
      'precio': p['precio']?.toString() ?? '',
      'precio_oferta': p['precio_oferta']?.toString() ?? '',
      'stock': p['stock']?.toString() ?? '0',
      'stock_minimo': p['stock_minimo']?.toString() ?? '5',
      'id_categoria': p['id_categoria']?.toString() ??
          widget.categorias.first['id_categoria'].toString(),
      'id_marca': p['id_marca']?.toString() ??
          widget.marcas.first['id_marca'].toString(),
      'tipo_vehiculo': p['tipo_vehiculo'] ?? 'Motocicleta / Motokar',
      'compatibilidad': p['compatibilidad'] ?? '',
      'imagen_url': p['imagen_url'] ?? '',
    };
  }

  Widget campo(String label, String key, {bool numero = false,
      bool requerido = false}) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: TextFormField(
      key:key=='codigo_barras'?ValueKey('codigo-$revisionCodigo'):null,
      initialValue: valores[key]?.toString() ?? '',
      decoration: InputDecoration(labelText: label),
      keyboardType: numero ? const TextInputType.numberWithOptions(
          decimal: true) : TextInputType.text,
      onChanged: (valor) => valores[key] = valor,
      validator: (v) {
        final str = (v ?? '').trim();
        if (requerido && str.isEmpty) return 'Obligatorio';
        if (numero && str.isNotEmpty &&
            (double.tryParse(str) == null || double.parse(str) < 0)) {
          return 'Ingrese un número válido';
        }
        if ((key == 'stock' || key == 'stock_minimo') &&
            int.tryParse(str) == null) {
          return 'Ingrese unidades enteras';
        }
        if (key == 'precio' && (double.tryParse(str) ?? 0) <= 0) {
          return 'Precio debe ser mayor a cero';
        }
        return null;
      },
    ));

  @override
  Widget build(BuildContext context) => Dialog(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxHeight: 690, maxWidth: 500),
      child: Padding(padding: const EdgeInsets.all(16),
        child: Form(key: form, child: Column(children: [
          Row(children: [
            Expanded(child: Text(widget.producto == null ?
                'Agregar producto' : 'Editar producto',
                style: const TextStyle(fontSize: 20,
                    fontWeight: FontWeight.bold))),
            IconButton(onPressed: () => Navigator.pop(context),
                icon: const Icon(Icons.close)),
          ]),
          Expanded(child: SingleChildScrollView(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                campo('Nombre', 'nombre_producto', requerido: true),
                if(widget.modoLocal) campo('Código de producto / barras (opcional)','codigo_barras'),
                if(widget.modoLocal&&EscanerProducto.disponible) OutlinedButton.icon(
                  onPressed:subiendo?null:()async{
                    final codigo=await EscanerProducto.abrir(context);
                    if(!mounted||codigo==null)return;
                    setState(()=>{valores['codigo_barras']=codigo,revisionCodigo++});
                  },icon:const Icon(Icons.qr_code_scanner),label:const Text('Escanear código')),
                if(widget.modoLocal) campo('Costo unitario referencial (S/, opcional)','costo_unitario',numero:true),
                DropdownButtonFormField<String>(
                  initialValue: valores['id_categoria'].toString(),
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Categoría'),
                  items: [
                    for (final c in widget.categorias)
                      DropdownMenuItem(
                        value: c['id_categoria'].toString(),
                        child: Text(c['nombre_categoria'].toString())),
                  ],
                  onChanged: (v) => valores['id_categoria'] = v),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: valores['id_marca'].toString(),
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Marca'),
                  items: [
                    for (final m in widget.marcas)
                      DropdownMenuItem(
                        value: m['id_marca'].toString(),
                        child: Text(m['nombre_marca'].toString())),
                  ],
                  onChanged: (v) => valores['id_marca'] = v),
                const SizedBox(height: 12),
                campo('Precio S/', 'precio', numero: true, requerido: true),
                campo('Precio oferta (opcional)', 'precio_oferta',
                    numero: true),
                campo('Stock', 'stock', numero: true),
                campo('Stock mínimo', 'stock_minimo', numero: true),
                campo('Descripción', 'descripcion'),
                campo('Tipo de vehículo', 'tipo_vehiculo'),
                campo('Compatibilidad', 'compatibilidad'),
                const SizedBox(height: 8),
                if (imagenPrevia != null) ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Image.memory(imagenPrevia!,
                    height: 148, fit: BoxFit.contain),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: subiendo ? null : elegirFoto,
                  icon: const Icon(Icons.photo_library_outlined),
                  label: Text(fotoNueva == null
                    ? 'Elegir fotografía de la galería'
                    : 'Cambiar fotografía seleccionada'),
                ),
                const SizedBox(height: 10),
                campo('Ruta de imagen existente (opcional)', 'imagen_url'),
              ]))),
          const SizedBox(height: 8),
          SizedBox(width: double.infinity,
              child: FilledButton.icon(
                onPressed: subiendo ? null : guardarProducto,
                icon: const Icon(Icons.save_outlined),
                label: Text(subiendo ? 'Guardando foto...'
                  : (widget.modoLocal ? 'Guardar en el celular'
                  : 'Guardar cambios')))),
        ])),
      ),
    ));
}
