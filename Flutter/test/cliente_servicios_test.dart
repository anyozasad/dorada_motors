import 'package:dorada_motors/services/admin_offline_repository.dart';
import 'package:dorada_motors/services/offline_database.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Consultas y recuperación se conservan y aíslan por cliente', () async {
    const scope = AdminOfflineRepository.scope;
    await OfflineDatabase.limpiarScope(scope);
    try {
      Future<int> cliente(String correo) => AdminOfflineRepository.registrarComprador(
        nombres:'Cliente',apellidos:'Prueba',correo:correo,telefono:'',contrasena:'Prueba2026!');
      final a = await cliente('a@example.test');
      final b = await cliente('b@example.test');
      await AdminOfflineRepository.operar({'accion':'soporte_crear','id_usuario':a,
        'asunto':'Entrega','mensaje':'Consultar mi pedido'});
      await AdminOfflineRepository.solicitarRecuperacionComprador('a@example.test');
      await AdminOfflineRepository.solicitarRecuperacionComprador('a@example.test');
      final lista=(await AdminOfflineRepository.consultar('soporte'))['items'] as List;
      expect(lista,hasLength(2));
      await AdminOfflineRepository.operar({'accion':'soporte_responder','id_solicitud':lista.first['id_solicitud'],
        'estado_soporte':'Respondido','respuesta_soporte':'Acércate a la tienda con tu identificación'});
      expect((await AdminOfflineRepository.consultar('mis_consultas',id:a))['items'],hasLength(2));
      expect((await AdminOfflineRepository.consultar('mis_consultas',id:b))['items'],isEmpty);
      expect((await AdminOfflineRepository.consultar('mis_avisos',id:a))['items'],hasLength(2));
      expect(await AdminOfflineRepository.autenticarComprador('a@example.test','Prueba2026!'),a);
      final d=await AdminOfflineRepository.operar({'accion':'direccion_guardar','id_usuario':a,'id_direccion':0,
        'departamento':'Ucayali','provincia':'Coronel Portillo','distrito':'Callería','direccion_detalle':'Calle de prueba'});
      await expectLater(AdminOfflineRepository.operar({'accion':'direccion_eliminar','id_usuario':b,
        'id_direccion':d['id_direccion']}),throwsStateError);
      expect((await AdminOfflineRepository.consultar('direcciones',id:a))['items'],hasLength(1));
      expect((await AdminOfflineRepository.consultar('mis_comprobantes',id:b))['items'],isEmpty);
    } finally {
      await OfflineDatabase.limpiarScope(scope);
    }
  });
}
