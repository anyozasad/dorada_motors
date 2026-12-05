import 'package:dorada_motors/widgets/dashboard_graficas.dart';
import 'package:flutter/material.dart';
import 'package:dorada_motors/services/admin_offline_repository.dart';
import 'package:dorada_motors/services/offline_database.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Completa días sin ventas y agrupa cronológicamente',(){
    final datos = <Map<String,dynamic>>[
      {'fecha':'2026-12-05','ventas':12,'pedidos':1,'cobros':0},
      {'fecha':'2026-12-02','ventas':35,'pedidos':2,'cobros':5},
      {'fecha':'2026-11-01','ventas':900,'pedidos':1,'cobros':0},
    ];
    final hoy = DateTime(2026,12,5);
    final semana = puntosDashboard(datos,'semana',hoy);
    expect(semana,hasLength(7));
    expect(semana.first['fecha'],'2026-11-29');
    expect(semana.first['ventas'],0);
    expect(semana.last['ventas'],12);
    final anio = puntosDashboard(datos,'anio',hoy);
    expect(anio,hasLength(12));
    expect(anio.last['ventas'],47);
    expect(anio[10]['ventas'],900);
  });
  testWidgets('Tocar una barra muestra el dato exacto y cambia el filtro',(tester) async {
    String? elegido;
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:SingleChildScrollView(child:
      DashboardGraficas(datos:const {'hasta':'2026-12-05','diario':[
        {'fecha':'2026-12-02','ventas':35,'pedidos':2,'cobros':5},
      ]},periodo:'semana',onPeriodo:(v)=>elegido=v,onActualizar:(){})))));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('barra_2026-12-02')));
    await tester.pumpAndSettle();
    expect(find.text('2026-12-02  ·  S/ 35.00'),findsOneWidget);
    await tester.tap(find.text('Año'));
    expect(elegido,'anio');
    expect(tester.takeException(),isNull);
  });
  test('Ventas y cobros reflejan operaciones persistidas y excluyen cancelaciones', () async {
    const scope = AdminOfflineRepository.scope;
    await OfflineDatabase.limpiarScope(scope);
    try {
      final inicial = await AdminOfflineRepository.consultar('reportes',periodo:'hoy');
      expect(inicial['diario'],isEmpty);
      final cliente = await AdminOfflineRepository.registrarComprador(
        nombres:'Cliente',apellidos:'Prueba',correo:'graficas@example.test',
        telefono:'',contrasena:'Prueba2026!');
      final productos = (await AdminOfflineRepository.consultar('productos'))['items'] as List;
      final producto = productos.firstWhere((p)=>int.parse(p['stock'].toString()) >= 2);
      final args = <String,dynamic>{
        'accion':'pedido_manual','id_usuario':cliente,'id_direccion':0,
        'tipo_entrega':'Recojo en tienda','metodo_pago':'Efectivo',
        'items':[{'id_producto':producto['id_producto'],'cantidad':1}],
      };
      final pedido = await AdminOfflineRepository.operar(args);
      final total = double.parse(pedido['total'].toString());
      final segundo = await AdminOfflineRepository.operar(args);
      final antes = await AdminOfflineRepository.consultar('reportes',periodo:'semana');
      final fila = (antes['diario'] as List).single;
      expect(fila['ventas'],closeTo(total*2,.01));
      expect(fila['pedidos'],2);
      expect(fila['cobros'],0);
      await AdminOfflineRepository.operar({'accion':'cliente_cancelar_pedido',
        'id_usuario':cliente,'id_pedido':segundo['id_pedido']});
      final pagos = (await AdminOfflineRepository.consultar('pagos'))['items'] as List;
      final pago = pagos.firstWhere((p)=>p['id_pedido']==pedido['id_pedido']);
      await AdminOfflineRepository.operar({'accion':'pago_confirmar','id_pago':pago['id_pago']});
      for (final periodo in ['hoy','semana','mes','anio']) {
        final reporte = await AdminOfflineRepository.consultar('reportes',periodo:periodo);
        final dato = (reporte['diario'] as List).single;
        expect(dato['ventas'],closeTo(total,.01));
        expect(dato['cobros'],closeTo(total,.01));
        expect(dato['pedidos'],1);
        expect((reporte['top'] as List).single['cantidad'],1);
      }
    } finally {
      await OfflineDatabase.limpiarScope(scope);
    }
  });
}
