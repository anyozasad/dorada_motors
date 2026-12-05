import 'package:flutter_test/flutter_test.dart';
import 'package:dorada_motors/services/caja_comercial.dart';
void main(){
  test('Margen utiliza costo histórico y resta devolución sin inventar costos',(){
    final fecha=DateTime.now().toIso8601String();
    final base=<String,dynamic>{
      'pedidos':[
        {'id_pedido':1,'estado_pedido':'Devuelto','fecha_pedido':fecha,'fecha_completado':fecha,'total':100},
        {'id_pedido':2,'estado_pedido':'Completado','fecha_pedido':fecha,'total':80},
        {'id_pedido':3,'estado_pedido':'Completado','fecha_pedido':fecha,'total':70},
      ],
      'detalle_pedido':[
        {'id_pedido':1,'cantidad':2,'subtotal':100,'costo_historico':30},
        {'id_pedido':2,'cantidad':1,'subtotal':80,'costo_historico':45},
        {'id_pedido':3,'cantidad':1,'subtotal':70},
      ],
      'devoluciones':[{'fecha':fecha,'total':100,'lineas':[{'cantidad':2,'subtotal':100,'costo_historico':30}]}],
    };
    final f=CajaComercial.finanzas(base,'hoy');
    expect(f['margen_conocido'],35);
    expect(f['lineas_sin_costo'],1);
  });
}
