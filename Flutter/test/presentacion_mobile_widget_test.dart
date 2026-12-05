import 'package:dorada_motors/screens/admin_offline_login_screen.dart';
import 'package:dorada_motors/screens/local_customer_screen.dart';
import 'package:dorada_motors/screens/login_screen.dart';
import 'package:dorada_motors/services/api_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Cliente local presenta entrada y registro en pantalla de 320px',
      (tester) async {
    tester.view.physicalSize = const Size(320, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await tester.pumpWidget(const MaterialApp(home: LocalCustomerScreen()));
    await tester.pumpAndSettle();
    expect(find.text('Bienvenido de nuevo'), findsOneWidget);
    expect(find.text('Compra sin internet'), findsNothing);
    expect(find.byType(SegmentedButton<bool>), findsNothing);
    expect(tester.takeException(), isNull);

    final crear = find.text('¿No tienes cuenta? Crear cuenta');
    await tester.ensureVisible(crear);
    await tester.tap(crear);
    await tester.pumpAndSettle();
    expect(find.text('Nombres'), findsOneWidget);
    expect(find.text('Apellidos'), findsOneWidget);
    expect(find.text('Crea tu cuenta'), findsOneWidget);
    expect(find.text('Crear cuenta'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Android abre registro SQLite sin exigir dirección localhost',
      (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    try {
      await tester.pumpWidget(MaterialApp(
        home: LoginScreen(onAuthenticated: () {}, onGuest: () {}),
      ));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Crear cuenta'));
      await tester.tap(find.text('Crear cuenta'));
      await tester.pumpAndSettle();

      expect(find.text('Crea tu cuenta'), findsOneWidget);
      expect(find.text('Crear cuenta'), findsWidgets);
      expect(find.text('Compra sin internet'), findsNothing);
      expect(find.text('Vincular cuenta de la empresa'), findsNothing);
      expect(tester.takeException(), isNull);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('Android con API configurada registra directamente en MySQL',
      (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    ApiService.configurarServidor('https://servidor.example/dorada_api');
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    try {
      await tester.pumpWidget(MaterialApp(
        home: LoginScreen(onAuthenticated: () {}, onGuest: () {}),
      ));
      await tester.pumpAndSettle();
      // El servidor sigue configurado, pero los controles técnicos ya no
      // aparecen en la pantalla de acceso de los compradores.
      expect(find.textContaining('SERVIDOR CONFIGURADO'), findsNothing);
      expect(find.text('Dashboard conectado · MySQL'), findsNothing);
      expect(find.text('Dashboard sin conexión · SQLite'), findsNothing);
      expect(find.text('INICIAR SESIÓN'), findsOneWidget);
      await tester.ensureVisible(find.text('Crear cuenta'));
      await tester.tap(find.text('Crear cuenta'));
      await tester.pumpAndSettle();

      expect(find.text('Únete a Dorada Motors'), findsOneWidget);
      expect(find.text('Tienda local · sin laptop'), findsNothing);
      expect(find.text('Conectar con Dorada Motors'), findsNothing);
      expect(tester.takeException(), isNull);
    } finally {
      ApiService.configurarServidor(null);
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('Acceso administrador local sin IP no desborda en 320px',
      (tester) async {
    tester.view.physicalSize = const Size(320, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await tester.pumpWidget(
      const MaterialApp(home: AdminOfflineLoginScreen()));
    // El primer frame puede mostrar un indicador indeterminado mientras
    // SQLite abre el archivo. pumpAndSettle NO debe usarse porque ese
    // indicador se anima indefinidamente y provoca un falso timeout.
    await tester.pump(const Duration(milliseconds: 120));
    expect(find.text('Administración Dorada Motors'), findsOneWidget);
    expect(find.textContaining('sin laptop'), findsNothing);
    expect(find.textContaining('192.168'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
