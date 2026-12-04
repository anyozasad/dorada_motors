import 'package:dorada_motors/screens/login_screen.dart';
import 'package:dorada_motors/screens/admin_mobile_screen.dart';
import 'package:dorada_motors/services/admin_offline_repository.dart';
import 'package:dorada_motors/services/api_service.dart';
import 'package:dorada_motors/services/offline_database.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    ApiService.configurarServidor(null);
    await OfflineDatabase.limpiarScope(AdminOfflineRepository.scope);
  });
  tearDown(() async {
    ApiService.configurarServidor(null);
    debugDefaultTargetPlatformOverride = null;
    await OfflineDatabase.limpiarScope(AdminOfflineRepository.scope);
  });

  testWidgets('admin@gmail.com inicia el dashboard local desde login principal '
      'sin localhost ni botón de personal', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await AdminOfflineRepository.crearAcceso('ClaveLocal2026!');
    await tester.pumpWidget(MaterialApp(
      home: LoginScreen(onAuthenticated: () {}, onGuest: () {}),
    ));
    await tester.pump(const Duration(milliseconds: 750));

    expect(find.text('Acceso del personal'), findsNothing);
    expect(find.text('Ajustes de conexión'), findsNothing);
    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), 'admin@gmail.com');
    await tester.enterText(fields.at(1), 'ClaveLocal2026!');
    await tester.ensureVisible(find.text('INICIAR SESIÓN'));
    await tester.tap(find.text('INICIAR SESIÓN'));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.byType(AdminMobileDashboardScreen), findsOneWidget);
    expect(find.textContaining('SQLite local'), findsWidgets);
    expect(tester.takeException(), isNull);
    // Cerrar la ruta para completar el Future del login antes del tearDown.
    await tester.binding.handlePopRoute();
    await tester.pump(const Duration(milliseconds: 700));
    expect(find.byType(AdminMobileDashboardScreen), findsNothing);
  });

  testWidgets('primera entrada de administrador explica diferencia entre '
      'PHP y SQLite antes de crear cuenta local', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    await tester.pumpWidget(MaterialApp(
      home: LoginScreen(onAuthenticated: () {}, onGuest: () {}),
    ));
    await tester.pump(const Duration(milliseconds: 700));
    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), 'admin@gmail.com');
    await tester.enterText(fields.at(1), 'ClaveLocal2026!');
    await tester.ensureVisible(find.text('INICIAR SESIÓN'));
    await tester.tap(find.text('INICIAR SESIÓN'));
    await tester.pump(const Duration(milliseconds: 550));

    expect(find.text('Primer ingreso como administrador'), findsOneWidget);
    expect(find.text('Conectar PHP'), findsOneWidget);
    expect(find.text('Crear acceso local'), findsOneWidget);
    await tester.tap(find.text('Crear acceso local'));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(milliseconds: 600));

    expect(await AdminOfflineRepository.estaConfigurado(), isTrue);
    expect(await AdminOfflineRepository.comprobarAcceso('ClaveLocal2026!'),
        isTrue);
    expect(find.byType(AdminMobileDashboardScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.binding.handlePopRoute();
    await tester.pump(const Duration(milliseconds: 700));
    expect(find.byType(AdminMobileDashboardScreen), findsNothing);
  });
}
