import 'package:dorada_motors/screens/login_screen.dart';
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
  });
  tearDown(() {
    ApiService.configurarServidor(null);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('Login de Android usa formulario único para clientes y personal',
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
      await tester.pump(const Duration(milliseconds: 700));

      expect(find.text('INICIAR SESIÓN'), findsOneWidget);
      expect(find.text('Acceso del personal'), findsNothing);
      expect(find.text('Ajustes de conexión'), findsNothing);
      expect(find.text('Un solo acceso para clientes y administradores.'),
          findsOneWidget);
      expect(find.byType(TextField), findsNWidgets(2));
      expect(tester.takeException(), isNull);
    } finally {
      // Flutter exige restaurar esta variable ANTES de cerrar el testWidget.
      debugDefaultTargetPlatformOverride = null;
    }
  });

  test('El correo del administrador no se puede registrar como comprador', () async {
    await OfflineDatabase.limpiarScope(AdminOfflineRepository.scope);
    try {
      await expectLater(AdminOfflineRepository.registrarComprador(
        nombres: 'Prueba', apellidos: 'Cliente',
        correo: AdminOfflineRepository.correoAdministrador,
        telefono: '', contrasena: 'ClaveCliente2026!',
      ), throwsStateError);
      expect(await AdminOfflineRepository.estaConfigurado(), isFalse);
    } finally {
      await OfflineDatabase.limpiarScope(AdminOfflineRepository.scope);
    }
  });

  test('El alta de administrador no permite sustituir credenciales existentes', () async {
    await OfflineDatabase.limpiarScope(AdminOfflineRepository.scope);
    try {
      final resultados = await Future.wait([
        AdminOfflineRepository.crearAcceso('ClaveUnicaA2026!').then((_) => true, onError: (Object _) => false),
        AdminOfflineRepository.crearAcceso('ClaveUnicaB2026!').then((_) => true, onError: (Object _) => false),
      ]);
      expect(resultados.where((r) => r), hasLength(1));
      expect(await AdminOfflineRepository.comprobarAcceso('ClaveUnicaA2026!'), resultados[0]);
      expect(await AdminOfflineRepository.comprobarAcceso('ClaveUnicaB2026!'), resultados[1]);
    } finally {
      await OfflineDatabase.limpiarScope(AdminOfflineRepository.scope);
    }
  });

  test('Contraseña del dashboard local se verifica en SQLite, nunca '
      'por coincidencia de correo', () async {
    await OfflineDatabase.limpiarScope(AdminOfflineRepository.scope);
    try {
      expect(await AdminOfflineRepository.estaConfigurado(), isFalse);
      await AdminOfflineRepository.crearAcceso('ClaveLocal2026!');
      expect(await AdminOfflineRepository.estaConfigurado(), isTrue);
      expect(await AdminOfflineRepository.comprobarAcceso('12345678'), isFalse);
      expect(await AdminOfflineRepository.comprobarAcceso('ClaveLocal2026!'),
          isTrue);
    } finally {
      await OfflineDatabase.limpiarScope(AdminOfflineRepository.scope);
    }
  });
}
