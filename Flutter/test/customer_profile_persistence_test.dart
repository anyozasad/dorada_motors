import 'package:dorada_motors/services/admin_offline_repository.dart';
import 'package:dorada_motors/services/offline_database.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Customer edits persist in SQLite and update the administrator list', () async {
    const scope = AdminOfflineRepository.scope;
    await OfflineDatabase.limpiarScope(scope);
    try {
      final id = await AdminOfflineRepository.registrarComprador(
        nombres: 'Cliente', apellidos: 'Prueba', correo: 'perfil@example.test',
        telefono: '900000000', contrasena: 'ClaveLocal2026!',
      );
      await AdminOfflineRepository.actualizarPerfilComprador(id,
        nombres: 'Nuevo nombre', apellidos: 'Prueba', telefono: '987654321');
      await OfflineDatabase.guardar('preferencias-cliente:$id', 'ajustes', {'reducir_animaciones': true});
      await OfflineDatabase.cerrarPruebas();
      final perfil = await AdminOfflineRepository.perfilComprador(id);
      expect(perfil['nombres'], 'Nuevo nombre');
      expect(perfil['telefono'], '987654321');
      expect(perfil['correo'], 'perfil@example.test');
      final clientes = (await AdminOfflineRepository.consultar('clientes'))['items'] as List;
      expect(clientes.single['nombres'], 'Nuevo nombre');
      expect(await AdminOfflineRepository.autenticarComprador('perfil@example.test', 'ClaveLocal2026!'), id);
      expect((await OfflineDatabase.leer('preferencias-cliente:$id', 'ajustes'))['reducir_animaciones'], true);
      await OfflineDatabase.limpiarScope('preferencias-cliente:$id');
      await AdminOfflineRepository.operar({'accion': 'cliente_estado', 'id_usuario': id, 'estado': 'Bloqueado'});
      await expectLater(AdminOfflineRepository.actualizarPerfilComprador(id, nombres: 'Otro', apellidos: '', telefono: ''), throwsStateError);
    } finally {
      await OfflineDatabase.limpiarScope(scope);
    }
  });
}
