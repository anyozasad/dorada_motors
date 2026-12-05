import 'package:dorada_motors/screens/local_customer_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('Registro de cliente presenta un formulario profesional y único',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: LocalCustomerScreen(registrarInicialmente: true),
    ));
    await tester.pump();

    expect(find.text('Crea tu cuenta'), findsOneWidget);
    expect(find.text('Compra sin internet'), findsNothing);
    expect(find.text('Tienda local · sin laptop'), findsNothing);
    expect(find.textContaining('SQLite'), findsNothing);
    expect(find.textContaining('MySQL'), findsNothing);
    expect(find.byType(SegmentedButton<bool>), findsNothing);
    expect(find.text('Ingresar'), findsNothing);
    expect(find.byType(TextField), findsNWidgets(5));
    expect(find.text('Crear cuenta'), findsWidgets);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Ingreso de cliente local no obliga a rellenar registro',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: LocalCustomerScreen(),
    ));
    await tester.pump();

    expect(find.text('Bienvenido de nuevo'), findsOneWidget);
    expect(find.byType(TextField), findsNWidgets(2));
    expect(find.byType(SegmentedButton<bool>), findsNothing);
    expect(find.text('Iniciar sesión'), findsWidgets);
    expect(find.text('Crear cuenta y entrar'), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
  });
}
