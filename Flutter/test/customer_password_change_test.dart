import 'package:dorada_motors/services/admin_offline_repository.dart';
import 'package:dorada_motors/services/offline_database.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('Customer password changes persist and preserve other accounts and data', () async {
    const scope = AdminOfflineRepository.scope;
    await OfflineDatabase.limpiarScope(scope);
    try {
      final id = await AdminOfflineRepository.registrarComprador(
        nombres: 'Cliente', apellidos: 'Prueba', correo: 'clave@example.test',
        telefono: '987654321', contrasena: 'ClaveAnterior2026');
      final otro = await AdminOfflineRepository.registrarComprador(
        nombres: 'Otro', apellidos: 'Cliente', correo: 'otro@example.test',
        telefono: '', contrasena: 'ClaveOtro2026');
      await expectLater(AdminOfflineRepository.cambiarClaveComprador(id,
        actual: 'Incorrecta', nueva: 'NuevaClave2026'), throwsStateError);
      await expectLater(AdminOfflineRepository.cambiarClaveComprador(id,
        actual: 'ClaveAnterior2026', nueva: 'corta'), throwsStateError);
      expect(await AdminOfflineRepository.autenticarComprador('clave@example.test', 'ClaveAnterior2026'), id);
      final perfil = await AdminOfflineRepository.perfilComprador(id);
      await AdminOfflineRepository.cambiarClaveComprador(id,
        actual: 'ClaveAnterior2026', nueva: 'NuevaClave2026');
      await OfflineDatabase.cerrarPruebas();
      expect(await AdminOfflineRepository.autenticarComprador('clave@example.test', 'ClaveAnterior2026'), isNull);
      expect(await AdminOfflineRepository.autenticarComprador('clave@example.test', 'NuevaClave2026'), id);
      expect(await AdminOfflineRepository.autenticarComprador('otro@example.test', 'ClaveOtro2026'), otro);
      expect(await AdminOfflineRepository.perfilComprador(id), perfil);
      await AdminOfflineRepository.operar({'accion': 'cliente_estado', 'id_usuario': id, 'estado': 'Bloqueado'});
      await expectLater(AdminOfflineRepository.cambiarClaveComprador(id,
        actual: 'NuevaClave2026', nueva: 'OtraClave2026'), throwsStateError);
    } finally {
      await OfflineDatabase.limpiarScope(scope);
    }
  });
}
