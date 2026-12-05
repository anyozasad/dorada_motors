/// Importes en céntimos para que el arqueo no dependa de redondeos binarios.
class CajaComercial {
  static int dinero(Object? raw,{bool permitirCero=false}) {
    final texto=raw?.toString().trim()??'';
    final n=double.tryParse(texto);
    if(n==null||!n.isFinite||n<0||n>99999999||
        (!permitirCero&&n==0)||(n*100-(n*100).round()).abs()>.00001) {
      throw StateError('Ingresa un monto válido con máximo dos decimales');
    }
    return (n*100).round();
  }
  static int centimos(Object? raw) {
    final n=double.tryParse(raw?.toString()??'');
    return n==null||!n.isFinite?0:(n*100).round();
  }
  static double soles(int centimos)=>centimos/100;
  static List<Map<String,dynamic>> filas(Map<String,dynamic> base,String tabla) =>
      ((base[tabla] as List?)??const []).whereType<Map>()
        .map((p)=>Map<String,dynamic>.from(p)).toList();
  static int id(Object? n)=>int.tryParse(n?.toString()??'')??-1;
  static Map<String,dynamic>? abierta(Map<String,dynamic> base) {
    final cajas=filas(base,'cajas').where((c)=>c['estado']=='Abierta');
    return cajas.isEmpty?null:cajas.first;
  }
  static Map<String,dynamic> resumen(Map<String,dynamic> base,Map<String,dynamic> caja) {
    final codigo=id(caja['id_caja']);
    final movimientos=filas(base,'movimientos_caja').where((m)=>id(m['id_caja'])==codigo).toList();
    final cobros=filas(base,'pagos').where((p)=>id(p['id_caja'])==codigo&&
        p['metodo_pago']=='Efectivo'&&p['estado_pago']=='Pagado');
    final efectivo=cobros.fold<int>(0,(a,p)=>a+centimos(p['monto']));
    final ingresos=movimientos.where((m)=>m['tipo']=='Ingreso').fold<int>(0,(a,m)=>a+centimos(m['monto']));
    final gastos=movimientos.where((m)=>m['tipo']=='Gasto').fold<int>(0,(a,m)=>a+centimos(m['monto']));
    final devoluciones=movimientos.where((m)=>m['tipo']=='Reembolso').fold<int>(0,(a,m)=>a+centimos(m['monto']));
    final esperado=centimos(caja['fondo'])+efectivo+ingresos-gastos-devoluciones;
    return {...caja,'cobros_efectivo':soles(efectivo),'ingresos':soles(ingresos),
      'gastos':soles(gastos),'reembolsos':soles(devoluciones),'esperado':soles(esperado)};
  }
  static void movimiento(Map<String,dynamic> base,Map<String,dynamic> caja,
      int codigo,String tipo,int monto,String motivo,String fecha) {
    if(caja['estado']!='Abierta')throw StateError('Abre una caja primero');
    if(tipo!='Ingreso'&&centimos(resumen(base,caja)['esperado'])<monto){
      throw StateError('El efectivo de caja no alcanza para esta salida');
    }
    final movimientos=filas(base,'movimientos_caja');
    movimientos.add({'id_movimiento_caja':codigo,'id_caja':caja['id_caja'],
      'tipo':tipo,'monto':soles(monto),'motivo':motivo,'fecha':fecha});
    base['movimientos_caja']=movimientos;
  }
  static Map<String,dynamic> consultar(Map<String,dynamic> base) {
    final lista=filas(base,'cajas');
    final actual=abierta(base);
    return {'estado':true,'caja':actual==null?null:resumen(base,actual),
      'items':lista.reversed.map((c)=>c['estado']=='Cerrada'?c:resumen(base,c)).toList(),
      'movimientos':actual==null?[]:filas(base,'movimientos_caja')
        .where((m)=>id(m['id_caja'])==id(actual['id_caja'])).toList().reversed.toList()};
  }
  static Map<String,dynamic> operar(Map<String,dynamic> base,Map<String,dynamic> datos,
      int Function() siguiente,String fecha) {
    final accion=datos['accion'];
    final cajas=filas(base,'cajas');
    final actual=abierta(base);
    if(accion=='caja_abrir') {
      if(actual!=null)throw StateError('Ya hay una caja abierta');
      final fondo=dinero(datos['fondo'],permitirCero:true);
      final codigo=siguiente();
      cajas.add({'id_caja':codigo,'estado':'Abierta','fecha_apertura':fecha,'fondo':soles(fondo)});
      base['cajas']=cajas;
      return {'estado':true,'id_caja':codigo,'mensaje':'Caja abierta'};
    }
    if(actual==null)throw StateError('No hay una caja abierta');
    if(id(datos['id_caja'])!=id(actual['id_caja']))throw StateError('La caja cambió. Actualiza los datos');
    if(accion=='caja_movimiento') {
      final tipo=datos['tipo']?.toString()??'';
      final motivo=datos['motivo']?.toString().trim()??'';
      if(!['Ingreso','Gasto'].contains(tipo)||motivo.isEmpty||motivo.length>180)throw StateError('Completa el tipo y concepto');
      movimiento(base,actual,siguiente(),tipo,dinero(datos['monto']),motivo,fecha);
      return {'estado':true,'id_caja':actual['id_caja'],'mensaje':'Movimiento registrado'};
    }
    if(accion=='caja_cerrar') {
      final contado=dinero(datos['contado'],permitirCero:true);
      final r=resumen(base,actual);
      final esperado=centimos(r['esperado']);
      final i=cajas.indexWhere((c)=>id(c['id_caja'])==id(actual['id_caja']));
      cajas[i]={...r,'estado':'Cerrada','fecha_cierre':fecha,'contado':soles(contado),
        'diferencia':soles(contado-esperado)};
      base['cajas']=cajas;
      return {'estado':true,'id_caja':actual['id_caja'],'mensaje':'Caja cerrada correctamente'};
    }
    throw StateError('Operación de caja desconocida');
  }

  /// Los cobros históricos se mantienen; los reembolsos se restan por su fecha.
  /// No confundir flujo registrado con utilidad contable.
  static Map<String,dynamic> finanzas(Map<String,dynamic> base,String? periodo) {
    final hoy=DateTime.now();
    final fin=DateTime(hoy.year,hoy.month,hoy.day+1);
    final inicio=switch(periodo){
      'hoy'=>DateTime(hoy.year,hoy.month,hoy.day),
      'semana'=>DateTime(hoy.year,hoy.month,hoy.day-6),
      'anio'=>DateTime(hoy.year),
      _=>DateTime(hoy.year,hoy.month),
    };
    bool dentro(Object? v){
      final d=DateTime.tryParse(v?.toString()??'');
      return d!=null&&!d.isBefore(inicio)&&d.isBefore(fin);
    }
    final pedidos=filas(base,'pedidos').where((p)=>p['estado_pedido']!='Cancelado').toList();
    final ids=pedidos.map((p)=>id(p['id_pedido'])).toSet();
    final pagos=filas(base,'pagos').where((p)=>p['estado_pago']=='Pagado'&&ids.contains(id(p['id_pedido']))).toList();
    final cobros=pagos.where((p)=>dentro(p['fecha_confirmacion']??p['fecha_pago'])).fold<int>(0,(a,p)=>a+centimos(p['monto']));
    final ventas=pedidos.where((p)=>dentro(p['fecha_pedido'])).fold<int>(0,(a,p)=>a+centimos(p['total']));
    final reembolsos=filas(base,'devoluciones').where((p)=>dentro(p['fecha'])).fold<int>(0,(a,p)=>a+centimos(p['total']));
    final gastos=filas(base,'movimientos_caja').where((p)=>p['tipo']=='Gasto'&&dentro(p['fecha'])).fold<int>(0,(a,p)=>a+centimos(p['monto']));
    final otros=filas(base,'movimientos_caja').where((p)=>p['tipo']=='Ingreso'&&dentro(p['fecha'])).fold<int>(0,(a,p)=>a+centimos(p['monto']));
    final compras=filas(base,'compras').where((p)=>p['estado']!='Anulado'&&dentro(p['fecha_compra'])).fold<int>(0,(a,p)=>a+centimos(p['total']));
    final completados=pedidos.where((p)=>['Completado','Devuelto'].contains(p['estado_pedido'])&&
      dentro(p['fecha_completado']??p['fecha_pedido'])).map((p)=>id(p['id_pedido'])).toSet();
    var margen=0;
    var sinCosto=0;
    void agregarLinea(Map<String,dynamic> linea,int signo) {
      if(linea['costo_historico']==null){sinCosto++;return;}
      margen+=signo*(centimos(linea['subtotal'])-centimos(linea['costo_historico'])*id(linea['cantidad']));
    }
    for(final linea in filas(base,'detalle_pedido')){
      if(completados.contains(id(linea['id_pedido'])))agregarLinea(linea,1);
    }
    for(final dev in filas(base,'devoluciones').where((p)=>dentro(p['fecha']))){
      for(final linea in ((dev['lineas'] as List?)??const []).whereType<Map>()){
        agregarLinea(Map<String,dynamic>.from(linea),-1);
      }
    }
    final pagosProv=filas(base,'pagos_proveedor');
    final comprasActivas=filas(base,'compras').where((p)=>p['estado']!='Anulado'&&p['control_pago']==true);
    final porPagar=comprasActivas.fold<int>(0,(a,p){
      final pagado=pagosProv.where((x)=>id(x['id_compra'])==id(p['id_compra'])).fold<int>(0,(v,x)=>v+centimos(x['monto']));
      return a+centimos(p['total'])-pagado;
    });
    final pagoDigitalProv=pagosProv.where((p)=>p['metodo_pago']!='Efectivo'&&dentro(p['fecha'])).fold<int>(0,(a,p)=>a+centimos(p['monto']));
    final pagoProvPeriodo=pagosProv.where((p)=>dentro(p['fecha'])).fold<int>(0,(a,p)=>a+centimos(p['monto']));
    final porCliente=<int,Map<String,dynamic>>{};
    for(final p in pedidos.where((p)=>p['estado_pedido']!='Devuelto')){
      final abonado=pagos.where((a)=>id(a['id_pedido'])==id(p['id_pedido'])).fold<int>(0,(a,x)=>a+centimos(x['monto']));
      final saldo=centimos(p['total'])-abonado;
      if(saldo<=0)continue;
      final cliente=id(p['id_usuario']);
      final fila=porCliente.putIfAbsent(cliente,()=>{'id_usuario':cliente,'nombre':'${p['nombres']??''} ${p['apellidos']??''}'.trim(),'saldo':0.0,'pedidos':0});
      fila['saldo']=soles(centimos(fila['saldo'])+saldo);
      fila['pedidos']=(fila['pedidos'] as int)+1;
    }
    final cuentas=porCliente.values.toList()..sort((a,b)=>centimos(b['saldo']).compareTo(centimos(a['saldo'])));
    return {'estado':true,'ventas':soles(ventas),'cobros':soles(cobros),'reembolsos':soles(reembolsos),
      'gastos':soles(gastos),'otros_ingresos':soles(otros),'compras':soles(compras),
      'flujo':soles(cobros+otros-gastos-reembolsos-pagoDigitalProv),
      'por_pagar':soles(porPagar),'pagos_proveedor':soles(pagoProvPeriodo),
      'margen_conocido':soles(margen),'lineas_sin_costo':sinCosto,
      'por_cobrar':soles(cuentas.fold<int>(0,(a,p)=>a+centimos(p['saldo']))),'items':cuentas};
  }
}
