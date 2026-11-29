// ignore_for_file: prefer_interpolation_to_compose_strings, prefer_initializing_formals
import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'admin_offline_repository.dart';
import 'api_service.dart';
import 'offline_database.dart';

class LocalCustomerSyncResult {
  final int enviados;
  final int pendientes;
  final List<String> errores;
  const LocalCustomerSyncResult(this.enviados, this.pendientes, this.errores);
}

/// Sincroniza de forma segura los pedidos del comprador local.
/// El servidor confirma y recalcula precio y existencias en una transacción.
/// La clave estable impide registrar el mismo pedido dos veces.
class LocalCustomerSync {
  final http.Client? _client;
  static final Set<String> _ocupados = {};
  LocalCustomerSync({http.Client? client}) : _client = client;

  static int _id(dynamic value) =>
      int.tryParse(value?.toString() ?? '') ?? 0;
  static double _precio(dynamic value) =>
      double.tryParse(value?.toString() ?? '') ?? double.nan;
  static List<Map<String, dynamic>> _lista(dynamic value) =>
      value is List ? value.whereType<Map>()
          .map((x) => Map<String, dynamic>.from(x)).toList() : [];

  static String _scope(int id) =>
      'sync-cliente:$id:' + ApiService.baseUrl;
  static String _tokenKey(int id) =>
      'sync-token-' + sha256.convert(utf8.encode(_scope(id))).toString();

  static Future<Map<String, dynamic>> _confirmados(int id) async {
    final map = await OfflineDatabase.leer(_scope(id), 'confirmados');
    return map is Map ? Map<String, dynamic>.from(map) : {};
  }

  static Future<int> pendientes(int id) async {
    final base = await AdminOfflineRepository.estado();
    final confirmados = await _confirmados(id);
    return _lista(base['pedidos']).where((p) =>
      _id(p['id_usuario']) == id &&
      p['estado_pedido'] != 'Cancelado' &&
      !confirmados.containsKey(_id(p['id_pedido']).toString())).length;
  }

  static String claveOperacion(String instalacion, int usuario, int pedido) {
    final hash = sha256.convert(
        utf8.encode('$instalacion:$usuario:$pedido')).toString();
    return 'local_' + hash.substring(0, 40);
  }

  static Future<String> _instalacion() async {
    final guardada = await OfflineDatabase.leer('sincronizacion-cliente',
        'instalacion');
    if (guardada is String && guardada.length == 40) return guardada;
    final rng = Random.secure();
    final actual = List<int>.generate(20, (_) => rng.nextInt(256))
        .map((x) => x.toRadixString(16).padLeft(2, '0')).join();
    await OfflineDatabase.guardar('sincronizacion-cliente',
        'instalacion', actual);
    return actual;
  }

  Future<({int status, dynamic data})> _fetch(
      http.Client client, String path,
      {Map<String, dynamic>? body, String? token}) async {
    final uri = Uri.parse(ApiService.baseUrl + '/' + path);
    final headers = <String, String>{
      'Accept': 'application/json',
      if (body != null) 'Content-Type': 'application/json',
      if (token != null) 'Authorization': 'Bearer $token',
    };
    final res = (body == null
        ? client.get(uri, headers: headers)
        : client.post(uri, headers: headers, body: jsonEncode(body)))
        .timeout(const Duration(seconds: 12));
    final response = await res;
    try {
      return (status: response.statusCode, data: jsonDecode(response.body));
    } catch (_) {
      throw StateError('PHP no devolvió JSON; revisa tu dirección de API.');
    }
  }

  Future<void> verificarServidor() async {
    final client = _client ?? http.Client();
    try {
      final r = await _fetch(client, 'conexion_estado.php');
      if (r.status != 200 || r.data is! Map ||
          r.data['estado'] != true || r.data['api'] != 'dorada_motors' ||
          _id(r.data['tablas_verificadas']) < 10) {
        throw StateError('La dirección no tiene la API y las tablas '
            'MySQL completas de Dorada Motors.');
      }
    } finally {
      if (_client == null) client.close();
    }
  }

  Future<({int id, String token})> _loginORegistro(
      http.Client client, Map<String, dynamic> local, String clave) async {
    final correo = local['correo'].toString().trim().toLowerCase();
    final r = await _fetch(client, 'login.php',
        body: {'correo': correo, 'contrasena': clave});
    if (r.status == 200 && r.data is Map && r.data['estado'] == true) {
      final id = _id((r.data['usuario'] as Map?)?['id_usuario']);
      final token = r.data['token']?.toString() ?? '';
      if (id > 0 && token.length == 64) return (id: id, token: token);
    }
    final mensaje = r.data is Map ? r.data['mensaje']?.toString() ?? '' : '';
    if (mensaje != 'Correo o contraseña incorrectos') {
      throw StateError(mensaje.isEmpty ? 'No se pudo iniciar sesión en MySQL.'
          : mensaje);
    }
    final registro = await _fetch(client, 'usuarios.php', body: {
      'nombres': local['nombres'] ?? '',
      'apellidos': local['apellidos'] ?? '',
      'correo': correo,
      'telefono': local['telefono'] ?? '',
      'contrasena': clave,
    });
    if (registro.status >= 200 && registro.status < 300 &&
        registro.data is Map && registro.data['estado'] == true) {
      final id = _id(registro.data['id_usuario']);
      final token = registro.data['token']?.toString() ?? '';
      if (id > 0 && token.length == 64) return (id: id, token: token);
    }
    throw StateError(registro.status == 409
        ? 'Este correo ya existe en MySQL con otra clave. '
          'Recupera tu acceso al servidor; tus datos locales siguen guardados.'
        : (registro.data is Map
            ? registro.data['mensaje']?.toString() ??
                'MySQL no confirmó la cuenta.'
            : 'MySQL no confirmó la cuenta.'));
  }

  Future<LocalCustomerSyncResult> conClave(int localId, String clave) async {
    final estado = await AdminOfflineRepository.estado();
    final clientes = _lista(estado['clientes'])
        .where((x) => _id(x['id_usuario']) == localId);
    if (clientes.isEmpty ||
        await AdminOfflineRepository.autenticarComprador(
            clientes.first['correo'].toString(), clave) != localId) {
      throw StateError('La contraseña local no es correcta.');
    }
    final client = _client ?? http.Client();
    try {
      await verificarServidorConCliente(client);
      final usuario = await _loginORegistro(client, clientes.first, clave);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_tokenKey(localId),
          jsonEncode({'id': usuario.id, 'token': usuario.token}));
      return await _enviar(client, localId, usuario.id, usuario.token);
    } finally {
      if (_client == null) client.close();
    }
  }

  Future<void> verificarServidorConCliente(http.Client client) async {
    final r = await _fetch(client, 'conexion_estado.php');
    if (r.status != 200 || r.data is! Map ||
        r.data['estado'] != true || r.data['api'] != 'dorada_motors' ||
        _id(r.data['tablas_verificadas']) < 10) {
      throw StateError('PHP/MySQL no está disponible o está incompleto.');
    }
  }

  Future<LocalCustomerSyncResult?> reintentar(int localId) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_tokenKey(localId));
    if (raw == null) return null;
    final Map<String, dynamic> sesion;
    try {
      sesion = Map<String, dynamic>.from(jsonDecode(raw) as Map);
    } catch (_) {
      await prefs.remove(_tokenKey(localId));
      return null;
    }
    final id = _id(sesion['id']);
    final token = sesion['token']?.toString() ?? '';
    if (id <= 0 || token.length != 64) return null;
    final client = _client ?? http.Client();
    try {
      return await _enviar(client, localId, id, token);
    } finally {
      if (_client == null) client.close();
    }
  }

  Future<LocalCustomerSyncResult> _enviar(
      http.Client client, int localId, int mysqlId, String token) async {
    final scope = _scope(localId);
    if (!_ocupados.add(scope)) {
      throw StateError('Ya se está sincronizando esta cuenta.');
    }
    try {
      final base = await AdminOfflineRepository.estado();
      final enviados = await _confirmados(localId);
      final pendientes = _lista(base['pedidos']).where((p) =>
          _id(p['id_usuario']) == localId &&
          p['estado_pedido'] != 'Cancelado' &&
          !enviados.containsKey(_id(p['id_pedido']).toString())).toList();
      if (pendientes.isEmpty) {
        return const LocalCustomerSyncResult(0, 0, []);
      }
      final catalogo = await _fetch(client, 'productos.php');
      if (catalogo.status != 200 || catalogo.data is! List) {
        throw StateError('No se pudo consultar el catálogo de MySQL.');
      }
      final remoto = _lista(catalogo.data);
      final detalles = _lista(base['detalle_pedido']);
      final pagos = _lista(base['pagos']);
      final direcciones = _lista(base['direcciones']);
      final instalacion = await _instalacion();
      final errores = <String>[];
      var total = 0;

      for (final pedido in pendientes) {
        final localPedidoId = _id(pedido['id_pedido']);
        final clave = claveOperacion(instalacion, localId, localPedidoId);
        try {
          final lineas = detalles.where((d) =>
              _id(d['id_pedido']) == localPedidoId).toList();
          if (lineas.isEmpty) throw StateError('Pedido sin repuestos.');
          final items = <Map<String, dynamic>>[];
          for (final d in lineas) {
            final nombre = d['nombre_producto']?.toString().trim() ?? '';
            final productos = remoto.where((p) =>
                p['nombre_producto']?.toString().trim().toLowerCase() ==
                nombre.toLowerCase()).toList();
            if (productos.length != 1) {
              throw StateError('No hay correspondencia única en MySQL '
                  'para el repuesto "$nombre".');
            }
            final p = productos.single;
            final precio = _precio(p['precio']);
            final oferta = _precio(p['precio_oferta']);
            final vigente = oferta > 0 && oferta < precio ? oferta : precio;
            final localPrecio = _precio(d['precio_unitario']);
            if (!vigente.isFinite || !localPrecio.isFinite ||
                (vigente - localPrecio).abs() > 0.009) {
              throw StateError('Precio modificado: "$nombre". '
                  'Revisa antes de confirmar la compra en MySQL.');
            }
            if (_id(d['cantidad']) <= 0 || _id(p['id_producto']) <= 0) {
              throw StateError('Cantidad o repuesto inválido.');
            }
            items.add({'id_producto': _id(p['id_producto']),
              'cantidad': _id(d['cantidad'])});
          }
          final entrega = pedido['tipo_entrega']?.toString() ??
              'Recojo en tienda';
          int? mysqlDireccion;
          if (entrega == 'Delivery') {
            final filtro = direcciones.where((d) =>
                _id(d['id_direccion']) == _id(pedido['id_direccion']) &&
                _id(d['id_usuario']) == localId);
            if (filtro.isEmpty) {
              throw StateError('La dirección local no está disponible.');
            }
            final d = filtro.first;
            final r = await _fetch(client, 'direcciones.php',
                token: token, body: {
                  'id_usuario': mysqlId, 'departamento': d['departamento'],
                  'provincia': d['provincia'], 'distrito': d['distrito'],
                  'direccion_detalle': d['direccion_detalle'],
                  'referencia': d['referencia'] ?? '',
                  'clave_operacion': clave + 'D',
                });
            if (r.status < 200 || r.status >= 300 ||
                r.data is! Map || r.data['estado'] != true ||
                _id(r.data['id_direccion']) <= 0) {
              throw StateError(r.data is Map
                  ? r.data['mensaje']?.toString() ?? 'MySQL rechazó la dirección.'
                  : 'MySQL rechazó la dirección.');
            }
            mysqlDireccion = _id(r.data['id_direccion']);
          }
          final pagosPedido = pagos.where((x) =>
              _id(x['id_pedido']) == localPedidoId);
          final metodo = pagosPedido.isEmpty ? 'Efectivo'
              : pagosPedido.first['metodo_pago']?.toString() ?? 'Efectivo';
          final r = await _fetch(client, 'pedidos.php', token: token, body: {
            'id_usuario': mysqlId,
            'id_direccion': mysqlDireccion,
            'tipo_entrega': entrega,
            'metodo_pago': metodo,
            'items': items,
            'total_esperado': _precio(pedido['total']),
            'clave_operacion': clave,
          });
          if (r.status < 200 || r.status >= 300 ||
              r.data is! Map || r.data['estado'] != true ||
              _id(r.data['id_pedido']) <= 0) {
            throw StateError(r.data is Map
                ? r.data['mensaje']?.toString() ??
                    'MySQL no confirmó el pedido.'
                : 'MySQL no confirmó el pedido.');
          }
          enviados[localPedidoId.toString()] = {
            'mysql_id': _id(r.data['id_pedido']),
            'fecha': DateTime.now().toUtc().toIso8601String(),
          };
          await OfflineDatabase.guardar(scope, 'confirmados', enviados);
          total++;
        } catch (e) {
          errores.add('Pedido #' + localPedidoId.toString() + ': ' +
              e.toString().replaceFirst('Bad state: ', ''));
        }
      }
      return LocalCustomerSyncResult(
          total, pendientes.length - total, errores);
    } finally {
      _ocupados.remove(scope);
    }
  }
}
