import 'package:dorada_motors/screens/admin_mobile_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({
      AdminMobileApi.keyId: '47',
      AdminMobileApi.keyUrl: 'https://demo.example/dorada_api',
    });
  });

  test('venta sin respuesta conserva la misma clave y datos al reintentar',
      () async {
    final venta = <String, dynamic>{
      'accion': 'pedido_manual',
      'id_usuario': '28',
      'clave_operacion': 'adm_12345678901234567890123456789012',
      'items': <Map<String, dynamic>>[
        {'id_producto': '10', 'cantidad': '2'},
      ],
    };
    expect(await AdminMobileApi.ventaPendiente(), isNull);
    await AdminMobileApi.guardarVentaPendiente(venta);
    final pendiente = await AdminMobileApi.ventaPendiente();
    expect(pendiente?['clave_operacion'], venta['clave_operacion']);
    expect((pendiente?['items'] as List).single['cantidad'], '2');
    await expectLater(
        AdminMobileApi.guardarVentaPendiente(venta),
        throwsA(isA<StateError>()));
    await AdminMobileApi.limpiarVentaPendiente();
    expect(await AdminMobileApi.ventaPendiente(), isNull);
  });

  test('no mezcla ventas pendientes de administradores distintos', () async {
    await AdminMobileApi.guardarVentaPendiente({
      'accion': 'pedido_manual',
      'clave_operacion': 'adm_12345678901234567890123456789012',
    });
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(AdminMobileApi.keyId, '99');
    expect(await AdminMobileApi.ventaPendiente(), isNull);
    await prefs.setString(AdminMobileApi.keyId, '47');
    expect((await AdminMobileApi.ventaPendiente())?['accion'], 'pedido_manual');
  });
}
