import 'package:dorada_motors/services/admin_local_backup.dart';
import 'package:dorada_motors/services/admin_offline_repository.dart';
import 'package:dorada_motors/services/offline_database.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await OfflineDatabase.limpiarScope(AdminOfflineRepository.scope);
  });
  tearDown(() async {
    await OfflineDatabase.limpiarScope(AdminOfflineRepository.scope);
  });

  test('respaldo prepara productos y ventas sin copiar hashes de cuentas', () async {
    final cliente = await AdminOfflineRepository.registrarComprador(
      nombres:'Prueba',apellidos:'SQLite',correo:'backup@example.test',
      telefono:'999000000',contrasena:'Contrasena_2026');
    final catalogo = await AdminOfflineRepository.consultar('productos');
    final producto = (catalogo['items'] as List).first as Map;
    final venta = await AdminOfflineRepository.operar({
      'accion':'pedido_manual', 'id_usuario':cliente,
      'tipo_entrega':'Recojo en tienda', 'metodo_pago':'Efectivo',
      'items':[{'id_producto':producto['id_producto'], 'cantidad':1}],
    });
    final copia = await AdminLocalBackup.preparar();
    final respaldo = Map<String,dynamic>.from(copia['respaldo'] as Map);
    expect(copia['accion'], 'respaldo_local_guardar');
    expect(copia['dispositivo'], matches(RegExp(r'^[a-f0-9]{40}$')));
    expect((respaldo['pedidos'] as List), isNotEmpty);
    expect((respaldo['pedidos'] as List).last['id_pedido'], venta['id_pedido']);
    expect((respaldo['productos'] as List), isNotEmpty);
    expect(respaldo.containsKey('accesos_clientes'), false);
    expect(respaldo.containsKey('hash'), false);
    expect(respaldo.containsKey('salt'), false);
    expect(AdminLocalBackup.huellaComercial(copia).length,64);

    // La identidad del celular se mantiene incluso al reabrir el formulario.
    final siguiente = await AdminLocalBackup.preparar();
    expect(siguiente['dispositivo'],copia['dispositivo']);
    expect(siguiente['respaldo'],copia['respaldo']);
    // La base SQLite original se conserva; preparar no traslada ni elimina.
    expect((await AdminOfflineRepository.consultar('pedido_detalle',
        id:venta['id_pedido'] as int))['lineas'],isNotEmpty);
  });
}
