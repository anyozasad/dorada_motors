import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dorada_motors/widgets/confirmar_cierre_sesion.dart';

void main() {
  testWidgets('Cancelar conserva la sesión; confirmar permite cerrarla',
      (tester) async {
    var cierres = 0;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: Builder(builder: (context) {
        return TextButton(
          onPressed: () async {
            if (await confirmarCierreSesion(context)) cierres++;
          },
          child: const Text('Salir'),
        );
      })),
    ));
    await tester.tap(find.text('Salir'));
    await tester.pumpAndSettle();
    expect(find.text('¿Estás seguro de cerrar sesión?'), findsOneWidget);
    await tester.tap(find.text('No'));
    await tester.pumpAndSettle();
    expect(cierres, 0);
    await tester.tap(find.text('Salir'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sí, cerrar'));
    await tester.pumpAndSettle();
    expect(cierres, 1);
  });
}
