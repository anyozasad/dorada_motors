import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class ArchivosComerciales {
  static const _canal = MethodChannel('dorada_motors/archivos');
  static bool get disponible => !kIsWeb && defaultTargetPlatform==TargetPlatform.android;

  static String csv(List<String> columnas,List<Map> filas) {
    String celda(Object? valor) {
      var s=(valor??'').toString();
      // Neutralizar fórmulas introducidas en nombres o campos de texto.
      if(RegExp(r'^[\s]*[=+\-@\t\r\n]').hasMatch(s)) s="'$s";
      return '"${s.replaceAll('"','""')}"';
    }
    return '\ufeff${[
      columnas.map(celda).join(';'),
      for(final fila in filas) columnas.map((k)=>celda(fila[k])).join(';'),
    ].join('\r\n')}\r\n';
  }
  static void _android() {
    if(!disponible)throw UnsupportedError('Exportación disponible en Android');
  }
  static Future<bool> guardarCsv(String nombre,String texto) async {
    _android();
    return await _canal.invokeMethod<bool>('guardarCsv',{'nombre':nombre,'texto':texto})??false;
  }
  static Future<bool> guardarReporte(String nombre,String formato,String titulo,
      List<String> columnas,List<Map> filas) async {
    _android();
    if(!['pdf','xlsx'].contains(formato))throw ArgumentError('Formato inválido');
    if(filas.length>10000)throw StateError('Reduce el periodo para exportar hasta 10 000 filas.');
    final texto=jsonEncode({'titulo':titulo,'columnas':columnas,
      'filas':[for(final fila in filas) [for(final k in columnas)
        if(fila[k] is num || fila[k] is bool) fila[k] else (fila[k]??'').toString()]]});
    return await _canal.invokeMethod<bool>('guardarReporte',
      {'nombre':nombre,'formato':formato,'texto':texto})??false;
  }
  static Future<bool> guardarCopia(String texto,String clave) async {
    _android();
    return await _canal.invokeMethod<bool>('guardarCopia',{'texto':texto,'clave':clave})??false;
  }
  static Future<String?> abrirCopia(String clave) async {
    _android();
    return _canal.invokeMethod<String>('abrirCopia',{'clave':clave});
  }
}
