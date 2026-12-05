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
  // El sistema Android entrega Atrás a la ruta activa mediante maybePop.
  // Se prueba cada rol tanto cancelando como confirmando la salida.
  for (final rol in ['Administrador', 'Cliente']) {
    testWidgets('Atrás protege la sesión de $rol', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: Builder(builder: (context) {
          return TextButton(
            onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
              builder: (routeContext) => ProtegerSalidaSesion(
                onSalir: () async {
                  if (await confirmarCierreSesion(routeContext) &&
                      routeContext.mounted) {
                    Navigator.of(routeContext).pop();
                  }
                },
                child: Scaffold(body: Center(child: Text(rol))),
              ),
            )),
            child: const Text('Login'),
          );
        })),
      ));
      await tester.tap(find.text('Login'));
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('¿Estás seguro de cerrar sesión?'), findsOneWidget);
      expect(find.text(rol), findsOneWidget);
      await tester.tap(find.text('No'));
      await tester.pumpAndSettle();
      expect(find.text(rol), findsOneWidget);
      expect(find.text('Login'), findsNothing);

      // Atrás con la ventana abierta equivale a cancelarla.
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text(rol), findsOneWidget);
      expect(find.text('¿Estás seguro de cerrar sesión?'), findsNothing);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sí, cerrar'));
      await tester.pumpAndSettle();
      expect(find.text('Login'), findsOneWidget);
      expect(find.text(rol), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

}
