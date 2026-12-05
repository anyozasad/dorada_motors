import 'package:dorada_motors/services/admin_offline_repository.dart';
import 'package:dorada_motors/services/offline_database.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Delivery respeta el total confirmado y conserva stock si cambia',
      () async {
    const scope = AdminOfflineRepository.scope;
    await OfflineDatabase.limpiarScope(scope);
    try {
      final id = await AdminOfflineRepository.registrarComprador(
        nombres: 'Cliente', apellidos: 'Prueba',
        correo: 'delivery@example.test', telefono: '',
        contrasena: 'Prueba2026!',
      );
      final direccion = await AdminOfflineRepository.operar({
        'accion': 'direccion_guardar', 'id_usuario': id,
        'id_direccion': 0, 'departamento': 'Ucayali',
        'provincia': 'Coronel Portillo', 'distrito': 'Callería',
        'direccion_detalle': 'Calle de prueba', 'referencia': '',
      });
      await AdminOfflineRepository.operar({
        'accion': 'configuracion_guardar', 'costo_delivery': 7.5,
      });
      final lista = (await AdminOfflineRepository.consultar('productos'))['items'] as List;
      final p = Map<String, dynamic>.from(lista.first as Map);
      final base = double.parse(p['precio'].toString());
      final oferta = double.tryParse(p['precio_oferta']?.toString() ?? '') ?? 0;
      final precio = oferta > 0 && oferta < base ? oferta : base;
      final stock = p['stock'];
      final pedido = <String, dynamic>{
        'accion': 'pedido_manual', 'id_usuario': id,
        'id_direccion': direccion['id_direccion'], 'tipo_entrega': 'Delivery',
        'metodo_pago': 'Efectivo',
        'items': [{'id_producto': p['id_producto'], 'cantidad': 1}],
      };
      await expectLater(AdminOfflineRepository.operar({
        ...pedido, 'total_confirmado': precio.toStringAsFixed(2),
      }), throwsStateError);
      final sinCambios = (await AdminOfflineRepository.consultar('productos'))['items'] as List;
      expect((sinCambios.first as Map)['stock'], stock);
      expect((await AdminOfflineRepository.consultar('mis_pedidos', id: id))['items'], isEmpty);
      final resultado = await AdminOfflineRepository.operar({
        ...pedido, 'total_confirmado': (precio + 7.5).toStringAsFixed(2),
      });
      expect(resultado['total'], closeTo(precio + 7.5, .005));
    } finally {
      await OfflineDatabase.limpiarScope(scope);
    }
  });
}
