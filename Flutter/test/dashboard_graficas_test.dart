import 'package:dorada_motors/widgets/dashboard_graficas.dart';
import 'package:flutter/material.dart';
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
}
