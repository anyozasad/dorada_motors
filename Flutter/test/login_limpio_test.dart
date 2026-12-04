import 'package:dorada_motors/screens/login_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('login de compradores muestra solo acciones del cliente',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: LoginScreen(
        onAuthenticated: () {},
        onGuest: () {},
      ),
    ));
    await tester.pump(const Duration(seconds: 1));

    expect(find.text('INICIAR SESIÓN'), findsOneWidget);
    expect(find.text('Crear cuenta'), findsOneWidget);
    expect(find.text('Continuar como invitado'), findsOneWidget);
    expect(find.text('Acceso del personal'), findsNothing);
    expect(find.text('Un solo acceso para clientes y administradores.'),
        findsOneWidget);

    // Las credenciales del mismo formulario se validan según el rol.
    for (final etiqueta in <String>[
      'Conectar cuenta a MySQL',
      'Entrar sin conexión · SQLite',
      'Dashboard local · SQLite',
      'Dashboard conectado · MySQL',
      'Conectar dashboard a MySQL',
      'Dashboard sin conexión · SQLite',
      'Configurar conexión con PHP',
      'SIN SERVIDOR',
    ]) {
      expect(find.textContaining(etiqueta), findsNothing,
          reason: 'El acceso de compradores no debe mostrar: $etiqueta');
    }
  });
}
