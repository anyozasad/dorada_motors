import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:dorada_motors/services/admin_offline_repository.dart';
import 'package:dorada_motors/services/offline_database.dart';
import 'package:dorada_motors/services/archivos_comerciales.dart';

void main() {
  test('CSV neutraliza fórmulas y conserva comillas',(){
    final csv=ArchivosComerciales.csv(['nombre','importe'],[{'nombre':'=1+1','importe':12},{'nombre':'A"B','importe':2}]);
    expect(csv,contains('"\'=1+1";"12"'));
    expect(csv,contains('"A""B";"2"'));
  });
  test('Auditoría no registra claves, conserva respaldo y restaura solo en tienda nueva',() async {
    const scope=AdminOfflineRepository.scope;
    await OfflineDatabase.limpiarScope(scope);
    try {
      await AdminOfflineRepository.crearAcceso('ClaveLocal2026!');
      await AdminOfflineRepository.operar({'accion':'cliente_guardar','id_usuario':0,
        'nombres':'Cliente','correo':'copia@example.test','contrasena':'ClaveCliente2026!'},actor:'Administrador');
      final logs=(await AdminOfflineRepository.consultar('auditoria'))['items'] as List;
      expect(logs,hasLength(1));
      expect(jsonEncode(logs),isNot(contains('ClaveCliente2026!')));
      final copia=await AdminOfflineRepository.prepararCopia('ClaveLocal2026!');
      expect(copia,isNot(contains('ClaveLocal2026!')));
      await expectLater(AdminOfflineRepository.restaurarCopia(copia,'ClaveLocal2026!'),throwsStateError);
      await OfflineDatabase.limpiarScope(scope);
      await AdminOfflineRepository.crearAcceso('NuevaClave2026!');
      await AdminOfflineRepository.restaurarCopia(copia,'NuevaClave2026!');
      expect((await AdminOfflineRepository.consultar('clientes'))['items'],hasLength(1));
      expect(await AdminOfflineRepository.autenticarComprador('copia@example.test','ClaveCliente2026!'),isNotNull);
      await AdminOfflineRepository.cambiarClaveAdministrador('NuevaClave2026!','CambioSeguro2026!');
      expect(await AdminOfflineRepository.comprobarAcceso('NuevaClave2026!'),false);
      expect(await AdminOfflineRepository.comprobarAcceso('CambioSeguro2026!'),true);
    } finally {await OfflineDatabase.limpiarScope(scope);}
  });
  test('Bloquea temporalmente cinco intentos administrativos fallidos',() async {
    const scope=AdminOfflineRepository.scope;
    await OfflineDatabase.limpiarScope(scope);
    try {
      await AdminOfflineRepository.crearAcceso('ClaveLocal2026!');
      for(var i=0;i<5;i++) {
        expect(await AdminOfflineRepository.comprobarAcceso('incorrecta'),false);
      }
      await expectLater(AdminOfflineRepository.comprobarAcceso('ClaveLocal2026!'),throwsStateError);
    } finally {await OfflineDatabase.limpiarScope(scope);}
  });
}
