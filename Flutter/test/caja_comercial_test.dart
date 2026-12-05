import 'package:flutter_test/flutter_test.dart';
import 'package:dorada_motors/services/admin_offline_repository.dart';
import 'package:dorada_motors/services/offline_database.dart';
import 'package:dorada_motors/services/caja_comercial.dart';

void main(){
  test('Caja suma efectivo, gastos y cierre con diferencia',(){
    final base=<String,dynamic>{};
    int id=100;
    int siguiente()=>id++;
    const fecha='2026-12-05T12:00:00';
    final r=CajaComercial.operar(base,{'accion':'caja_abrir','fondo':'50.00'},siguiente,fecha);
    final codigo=r['id_caja'];
    base['pagos']=[
      {'id_caja':codigo,'metodo_pago':'Efectivo','estado_pago':'Pagado','monto':25.30},
      {'id_caja':codigo,'metodo_pago':'Yape','estado_pago':'Pagado','monto':100},
      {'id_caja':codigo,'metodo_pago':'Efectivo','estado_pago':'Pendiente','monto':100},
    ];
    CajaComercial.operar(base,{'accion':'caja_movimiento','id_caja':codigo,'tipo':'Gasto','monto':'5.10','motivo':'Transporte'},siguiente,fecha);
    expect(CajaComercial.consultar(base)['caja']['esperado'],70.2);
    expect(()=>CajaComercial.operar(base,{'accion':'caja_movimiento','id_caja':codigo,'tipo':'Gasto','monto':'80','motivo':'Exceso'},siguiente,fecha),throwsStateError);
    CajaComercial.operar(base,{'accion':'caja_cerrar','id_caja':codigo,'contado':'70.00'},siguiente,fecha);
    final cierre=(CajaComercial.consultar(base)['items'] as List).single;
    expect(cierre['diferencia'],-.2);
    expect(CajaComercial.abierta(base),isNull);
  });
  test('Venta, confirmación, devolución completa y cierre persisten sin duplicar stock',() async {
    const scope=AdminOfflineRepository.scope;
    await OfflineDatabase.limpiarScope(scope);
    Future<Map<String,dynamic>> op(Map<String,dynamic> d)=>AdminOfflineRepository.operar(d,actor:'Administrador');
    try{
      final id=await AdminOfflineRepository.registrarComprador(nombres:'Cliente',apellidos:'Caja',correo:'caja@example.test',telefono:'',contrasena:'PruebaCaja2026!');
      final producto=((await AdminOfflineRepository.consultar('productos'))['items'] as List).first;
      final stock=producto['stock'] as int;
      final caja=await op({'accion':'caja_abrir','fondo':'200'});
      final venta=await op({'accion':'pedido_manual','id_usuario':id,'tipo_entrega':'Recojo en tienda','metodo_pago':'Efectivo','items':[{'id_producto':producto['id_producto'],'cantidad':1}]});
      final pago=((await AdminOfflineRepository.consultar('pedido_detalle',id:venta['id_pedido'] as int))['pagos'] as List).single;
      final total=venta['total'] as num;
      expect((await AdminOfflineRepository.consultar('finanzas',periodo:'hoy'))['por_cobrar'],total);
      await op({'accion':'pago_confirmar','id_pago':pago['id_pago']});
      expect((await AdminOfflineRepository.consultar('caja'))['caja']['esperado'],closeTo(200+total,.001));
      for(final estado in ['Procesando','Enviado','Completado']){
        await op({'accion':'pedido_estado','id_pedido':venta['id_pedido'],'estado_pedido':estado});
      }
      final args={'accion':'devolucion_total','id_pedido':venta['id_pedido'],'motivo':'Repuesto incorrecto','reembolso_confirmado':true};
      await op(args);
      await expectLater(op(args),throwsStateError);
      final detalle=await AdminOfflineRepository.consultar('pedido_detalle',id:venta['id_pedido'] as int);
      expect(detalle['pedido']['estado_pedido'],'Devuelto');
      final p=((await AdminOfflineRepository.consultar('productos'))['items'] as List).first;
      expect(p['stock'],stock);
      expect((await AdminOfflineRepository.consultar('caja'))['caja']['esperado'],200);
      final f=await AdminOfflineRepository.consultar('finanzas',periodo:'hoy');
      expect(f['reembolsos'],total);
      expect(f['por_cobrar'],0);
      expect(f['flujo'],0);
      await op({'accion':'caja_cerrar','id_caja':caja['id_caja'],'contado':'200'});
      await OfflineDatabase.cerrarPruebas();
      expect((await AdminOfflineRepository.consultar('devoluciones'))['items'],hasLength(1));
    }finally{await OfflineDatabase.limpiarScope(scope);}
  });
  test('Venta directa usa consumidor final, confirma efectivo y evita precios desactualizados',() async {
    const scope=AdminOfflineRepository.scope;
    await OfflineDatabase.limpiarScope(scope);
    Future<Map<String,dynamic>> op(Map<String,dynamic> d)=>AdminOfflineRepository.operar(d,actor:'Administrador');
    try{
      final p=((await AdminOfflineRepository.consultar('productos'))['items'] as List).first;
      final precio=double.parse(p['precio'].toString());
      final oferta=double.tryParse(p['precio_oferta']?.toString()??'')??0;
      final total=oferta>0&&oferta<precio?oferta:precio;
      final args=<String,dynamic>{'accion':'pedido_manual','id_usuario':0,'tipo_entrega':'Recojo en tienda',
        'metodo_pago':'Efectivo','venta_directa':true,'cobro_confirmado':true,
        'total_confirmado':total.toStringAsFixed(2),'items':[{'id_producto':p['id_producto'],'cantidad':1}]};
      await expectLater(op(args),throwsStateError);
      await op({'accion':'caja_abrir','fondo':'0'});
      await expectLater(op({...args,'total_confirmado':'0.00'}),throwsStateError);
      final venta=await op(args);
      final detalle=await AdminOfflineRepository.consultar('pedido_detalle',id:venta['id_pedido'] as int);
      expect(detalle['pedido']['estado_pedido'],'Completado');
      expect(detalle['pedido']['nombres'],'Consumidor final');
      expect((detalle['pagos'] as List).single['estado_pago'],'Pagado');
      expect((await AdminOfflineRepository.consultar('caja'))['caja']['esperado'],closeTo(total,.001));
      final garantia=await op({'accion':'garantia_registrar','id_pedido':venta['id_pedido'],'id_producto':p['id_producto'],'motivo':'Revisión'});
      await op({'accion':'garantia_resolver','id_garantia':garantia['id_garantia'],'estado':'Atendida','motivo':'Revisión realizada'});
      expect(((await AdminOfflineRepository.consultar('garantias'))['items'] as List).single['estado'],'Atendida');
    }finally{await OfflineDatabase.limpiarScope(scope);}
  });

}
