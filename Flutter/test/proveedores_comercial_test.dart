import 'package:flutter_test/flutter_test.dart';
import 'package:dorada_motors/services/admin_offline_repository.dart';
import 'package:dorada_motors/services/offline_database.dart';
void main(){
  test('Pago proveedor registra saldo real, evita exceso y conserva stock',()async{
    const scope=AdminOfflineRepository.scope;
    await OfflineDatabase.limpiarScope(scope);
    Future<Map<String,dynamic>> op(Map<String,dynamic> d)=>AdminOfflineRepository.operar(d,actor:'Administrador');
    try{
      await op({'accion':'proveedor_guardar','id_proveedor':0,'razon_social':'Proveedor de prueba','estado':'Activo'});
      final p=((await AdminOfflineRepository.consultar('proveedores'))['items'] as List).single;
      final prod=((await AdminOfflineRepository.consultar('productos'))['items'] as List).first;
      final compra=await op({'accion':'compra_registrar','id_proveedor':p['id_proveedor'],'items':[{'id_producto':prod['id_producto'],'cantidad':2,'precio_compra':'25'}]});
      final args={'accion':'proveedor_pago','id_compra':compra['id_compra'],'monto':'20','metodo_pago':'Transferencia','pago_confirmado':true};
      await op(args);
      final registros=(await AdminOfflineRepository.consultar('compras'))['items'] as List;
      expect(registros.single['saldo'],30);
      await expectLater(op({...args,'monto':'31'}),throwsStateError);
      await expectLater(op({'accion':'compra_estado','id_compra':compra['id_compra'],'estado':'Anulado'}),throwsStateError);
      final f=await AdminOfflineRepository.consultar('finanzas',periodo:'hoy');
      expect(f['por_pagar'],30);
      expect(f['pagos_proveedor'],20);
      expect(f['flujo'],-20);
    }finally{await OfflineDatabase.limpiarScope(scope);}
  });
}
