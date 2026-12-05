import 'package:dorada_motors/screens/admin_mobile_forms.dart';
import 'package:dorada_motors/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('Formulario administrativo rechaza importes inválidos y guarda datos válidos', (tester) async {
    Map<String, dynamic>? resultado;
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light,
      home: Scaffold(body: Builder(builder: (context) => TextButton(
        onPressed: () async {
          resultado = await AdminMobileForm.open(context,
            title: 'Editar producto',
            fields: const [
              AdminMobileField('precio', 'Precio', requiredValue: true, numeric: true),
            ],
          );
        },
        child: const Text('Abrir formulario'),
      ))),
    ));
    await tester.tap(find.text('Abrir formulario'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Guardar cambios'));
    await tester.pumpAndSettle();
    expect(find.text('Campo obligatorio'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField), '-1');
    await tester.tap(find.text('Guardar cambios'));
    await tester.pumpAndSettle();
    expect(find.text('Escribe un número válido'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField), '35.50');
    await tester.tap(find.text('Guardar cambios'));
    await tester.pumpAndSettle();
    expect(resultado?['precio'], '35.50');
    expect(tester.takeException(), isNull);
  });
}
