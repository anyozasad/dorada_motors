// ignore_for_file: prefer_interpolation_to_compose_strings
import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'admin_offline_repository.dart';

/// Copia de seguridad de datos comerciales, no sincronización de los IDs
/// del catálogo local con las tablas operativas de MySQL.
/// Nunca se exportan huellas, sales, contraseñas ni tokens del celular.
class AdminLocalBackup {
  static const _dispositivoKey = 'dmd_respaldo_id_dispositivo';

  static Future<String> dispositivo() async {
    final prefs = await SharedPreferences.getInstance();
    final actual = prefs.getString(_dispositivoKey);
    if (actual != null && RegExp(r'^[a-f0-9]{40}$').hasMatch(actual)) {
      return actual;
    }
    final random = Random.secure();
    final nuevo = List<int>.generate(20, (_) => random.nextInt(256))
        .map((n) => n.toRadixString(16).padLeft(2, '0')).join();
    await prefs.setString(_dispositivoKey, nuevo);
    return nuevo;
  }

  static Future<Map<String, dynamic>> preparar() async {
    final base = await AdminOfflineRepository.estado();
    // Lista explícita: si se añaden nuevos secretos a SQLite, no se
    // publican accidentalmente en un servidor remoto.
    const tablas = [
      'categorias','marcas','productos','clientes','direcciones',
      'proveedores','pedidos','detalle_pedido','pagos','inventario',
      'compras','detalle_compra','comprobantes',
    ];
    final copia = <String, dynamic>{
      'version': 1,
      'siguiente_id': base['siguiente_id'],
      'ejemplo': base['ejemplo'] == true,
      'configuracion': base['configuracion'],
    };
    for (final tabla in tablas) {
      final contenido = base[tabla];
      if (contenido is! List) {
        throw StateError('Los datos locales de $tabla están dañados.');
      }
      copia[tabla] = contenido.map((row) {
        if (row is! Map) {
          throw StateError('Registro local inválido en $tabla.');
        }
        return Map<String, dynamic>.from(row)
          ..remove('contrasena')
          ..remove('hash')
          ..remove('salt')
          ..remove('token');
      }).toList();
    }
    final texto = jsonEncode(copia);
    if (utf8.encode(texto).length > 2 * 1024 * 1024) {
      throw StateError('El respaldo excede los 2 MB permitidos.');
    }
    return {'accion':'respaldo_local_guardar',
      'dispositivo': await dispositivo(), 'respaldo':copia};
  }

  static String huellaComercial(Map<String, dynamic> datos) {
    final copia = datos['respaldo'];
    return sha256.convert(utf8.encode(jsonEncode(copia))).toString();
  }
}
