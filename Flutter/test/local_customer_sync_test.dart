// ignore_for_file: prefer_interpolation_to_compose_strings
import 'dart:convert';

import 'package:dorada_motors/services/admin_offline_repository.dart';
import 'package:dorada_motors/services/api_service.dart';
import 'package:dorada_motors/services/local_customer_sync.dart';
import 'package:dorada_motors/services/offline_database.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<({int usuario, int pedido, Map<String, dynamic> producto})> preparar(
      String url) async {
    ApiService.configurarServidor(url);
    SharedPreferences.setMockInitialValues({});
    await OfflineDatabase.limpiarScope(AdminOfflineRepository.scope);
    final usuario = await AdminOfflineRepository.registrarComprador(
      nombres: 'Comprador', apellidos: 'Local',
      correo: 'cliente-sync@example.test', telefono: '987654321',
      contrasena: 'ClaveLocal2026!',
    );
    final catalogo = await AdminOfflineRepository.consultar('productos');
    final producto = Map<String, dynamic>.from(
        (catalogo['items'] as List).first as Map);
    final venta = await AdminOfflineRepository.operar({
      'accion': 'pedido_manual',
      'id_usuario': usuario,
      'tipo_entrega': 'Recojo en tienda',
      'metodo_pago': 'Efectivo',
      'items': [
        {'id_producto': producto['id_producto'], 'cantidad': 1},
      ],
    });
    return (
      usuario: usuario,
      pedido: venta['id_pedido'] as int,
      producto: producto,
    );
  }

  tearDown(() async {
    ApiService.configurarServidor(null);
    await OfflineDatabase.limpiarScope(AdminOfflineRepository.scope);
  });

  test('Pedido SQLite se registra en MySQL una sola vez y conserva '
      'identificadores distintos', () async {
    const url = 'https://mysql-uno.example/dorada_api';
    final datos = await preparar(url);
    var registros = 0;
    String? claveOperacion;

    final client = MockClient((request) async {
      final path = request.url.pathSegments.last;
      if (path == 'conexion_estado.php') {
        return http.Response(jsonEncode({
          'estado': true, 'api': 'dorada_motors', 'tablas_verificadas': 16,
        }), 200);
      }
      if (path == 'login.php') {
        return http.Response(jsonEncode({
          'estado': false, 'mensaje': 'Correo o contraseña incorrectos',
        }), 200);
      }
      if (path == 'usuarios.php') {
        return http.Response(jsonEncode({
          'estado': true, 'id_usuario': 507,
          'token': List<String>.filled(64, 'a').join(),
        }), 200);
      }
      if (path == 'productos.php') {
        return http.Response(jsonEncode([{
          'id_producto': 509,
          'nombre_producto': datos.producto['nombre_producto'],
          'precio': datos.producto['precio'],
          'precio_oferta': datos.producto['precio_oferta'],
        }]), 200);
      }
      if (path == 'pedidos.php') {
        registros++;
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(body['id_usuario'], 507);
        expect((body['items'] as List).first['id_producto'], 509);
        expect(request.headers['Authorization'],
            'Bearer ' + List<String>.filled(64, 'a').join());
        claveOperacion = body['clave_operacion'] as String;
        expect(claveOperacion, matches(RegExp(r'^[A-Za-z0-9_-]{16,64}$')));
        return http.Response(jsonEncode({
          'estado': true, 'id_pedido': 700, 'total': body['total_esperado'],
        }), 201);
      }
      return http.Response('{}', 404);
    });

    final sync = LocalCustomerSync(client: client);
    expect(await LocalCustomerSync.pendientes(datos.usuario), 1);
    final primero = await sync.conClave(datos.usuario, 'ClaveLocal2026!');
    expect(primero.enviados, 1);
    expect(primero.pendientes, 0);
    expect(primero.errores, isEmpty);
    expect(await LocalCustomerSync.pendientes(datos.usuario), 0);
    final segundo = await sync.reintentar(datos.usuario);
    expect(segundo?.enviados, 0);
    expect(registros, 1);
    expect(claveOperacion, isNotEmpty);
    final local = await AdminOfflineRepository.consultar(
        'pedido_detalle', id: datos.pedido);
    expect((local['lineas'] as List), isNotEmpty);

    await OfflineDatabase.limpiarScope(
        'sync-cliente:' + datos.usuario.toString() + ':' + url);
  });

  test('Stock rechazado por MySQL mantiene pedido pendiente y luego '
      'permite reintentar', () async {
    const url = 'https://mysql-dos.example/dorada_api';
    final datos = await preparar(url);
    var sinStock = true;
    var enviados = 0;

    final client = MockClient((request) async {
      final path = request.url.pathSegments.last;
      if (path == 'conexion_estado.php') {
        return http.Response(jsonEncode({
          'estado': true, 'api': 'dorada_motors', 'tablas_verificadas': 16,
        }), 200);
      }
      if (path == 'login.php') {
        return http.Response(jsonEncode({
          'estado': true, 'usuario': {'id_usuario': 515},
          'token': List<String>.filled(64, 'b').join(),
        }), 200);
      }
      if (path == 'productos.php') {
        return http.Response(jsonEncode([{
          'id_producto': 516,
          'nombre_producto': datos.producto['nombre_producto'],
          'precio': datos.producto['precio'],
          'precio_oferta': datos.producto['precio_oferta'],
        }]), 200);
      }
      if (path == 'pedidos.php') {
        enviados++;
        return sinStock
            ? http.Response(jsonEncode({
                'estado': false, 'mensaje': 'Stock insuficiente',
              }), 409)
            : http.Response(jsonEncode({
                'estado': true, 'id_pedido': 720,
              }), 201);
      }
      return http.Response('{}', 404);
    });

    final sync = LocalCustomerSync(client: client);
    final primero = await sync.conClave(datos.usuario, 'ClaveLocal2026!');
    expect(primero.enviados, 0);
    expect(primero.pendientes, 1);
    expect(primero.errores.single, contains('Stock insuficiente'));
    expect(await LocalCustomerSync.pendientes(datos.usuario), 1);
    final local = await AdminOfflineRepository.consultar(
        'pedido_detalle', id: datos.pedido);
    expect((local['lineas'] as List), hasLength(1));

    sinStock = false;
    final segundo = await sync.reintentar(datos.usuario);
    expect(segundo?.enviados, 1);
    expect(segundo?.pendientes, 0);
    expect(await LocalCustomerSync.pendientes(datos.usuario), 0);
    expect(enviados, 2);
    await OfflineDatabase.limpiarScope(
        'sync-cliente:' + datos.usuario.toString() + ':' + url);
  });
}
