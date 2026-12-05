import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

double _numero(Object? v) {
  final n = double.tryParse(v?.toString() ?? '') ?? 0;
  return n.isFinite && n >= 0 ? n : 0;
}

String _fecha(DateTime f) => f.toIso8601String().substring(0,10);

/// Completa los días sin actividad, ordena cronológicamente y agrupa el año
/// por meses, sin modificar los registros persistidos.
List<Map<String,dynamic>> puntosDashboard(List<Map<String,dynamic>> datos,
    String periodo, DateTime hoy) {
  final fin = DateTime(hoy.year,hoy.month,hoy.day);
  final inicio = switch(periodo) {
    'hoy' => fin,
    'mes' => DateTime(fin.year,fin.month),
    'anio' => DateTime(fin.year),
    _ => DateTime(fin.year,fin.month,fin.day-6),
  };
  final grupos = <String,Map<String,dynamic>>{};
  for (var d = inicio; !d.isAfter(fin);
      d = periodo == 'anio' ? DateTime(d.year,d.month+1) : DateTime(d.year,d.month,d.day+1)) {
    final key = _fecha(d);
    grupos[key] = {'fecha':key,'ventas':0.0,'cobros':0.0,'pedidos':0.0};
  }
  for (final p in datos) {
    final f = DateTime.tryParse(p['fecha']?.toString() ?? '');
    if (f == null) continue;
    final d = DateTime(f.year,f.month,f.day);
    if (d.isBefore(inicio) || d.isAfter(fin)) continue;
    final key = _fecha(periodo == 'anio' ? DateTime(d.year,d.month) : d);
    final g = grupos[key];
    if (g == null) continue;
    for (final campo in ['ventas','cobros','pedidos']) {
      g[campo] = _numero(g[campo]) + _numero(p[campo]);
    }
  }
  return grupos.values.toList();
}

class DashboardGraficas extends StatefulWidget {
  final Map<String,dynamic> datos;
  final String periodo;
  final ValueChanged<String> onPeriodo;
  final VoidCallback onActualizar;
  final bool error;
  const DashboardGraficas({super.key,required this.datos,required this.periodo,
    required this.onPeriodo,required this.onActualizar,this.error=false});
  @override
  State<DashboardGraficas> createState()=>_DashboardGraficasState();
}

class _DashboardGraficasState extends State<DashboardGraficas> {
  String metrica = 'ventas';
  String? seleccionado;
  String _valor(double v) => metrica == 'pedidos' ? '${v.toInt()} pedidos' : 'S/ ${v.toStringAsFixed(2)}';

  @override
  Widget build(BuildContext context) {
    final datos = ((widget.datos['diario'] as List?) ?? const []).whereType<Map>()
        .map((p)=>Map<String,dynamic>.from(p)).toList();
    final fin = DateTime.tryParse(widget.datos['hasta']?.toString() ?? '') ?? DateTime.now();
    final puntos = puntosDashboard(datos,widget.periodo,fin);
    final top = ((widget.datos['top'] as List?) ?? const []).whereType<Map>().take(5).toList();
    final maximo = puntos.fold<double>(0,(v,p)=>_numero(p[metrica])>v?_numero(p[metrica]):v);
    final total = puntos.fold<double>(0,(v,p)=>v+_numero(p[metrica]));
    final elegido = puntos.firstWhere((p)=>p['fecha']==seleccionado,
      orElse:()=>puntos.last);
    final fechaElegida = elegido['fecha'].toString();
    final color = metrica == 'cobros' ? const Color(0xFF167B65) : metrica == 'pedidos' ? AppColors.navy : AppColors.goldDark;
    final duracion = Duration(milliseconds:MediaQuery.of(context).disableAnimations?0:350);
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Card(child:Padding(padding:const EdgeInsets.all(16),child:Column(
        crossAxisAlignment:CrossAxisAlignment.start,children:[
          Row(children:[
            const Expanded(child:Text('Análisis comercial',style:TextStyle(fontSize:20,fontWeight:FontWeight.w900))),
            IconButton(tooltip:'Actualizar gráficas',onPressed:widget.onActualizar,icon:const Icon(Icons.refresh_rounded)),
          ]),
          Wrap(spacing:6,runSpacing:4,children:[
            for(final op in const {'hoy':'Hoy','semana':'7 días','mes':'Mes','anio':'Año'}.entries)
              ChoiceChip(label:Text(op.value),selected:widget.periodo==op.key,onSelected:(_){
                setState(()=>seleccionado=null);
                widget.onPeriodo(op.key);
              }),
          ]),
          const SizedBox(height:10),
          if(widget.error) ...[
            const Text('No se pudo consultar el análisis. Actualiza para reintentar.'),
            OutlinedButton(onPressed:widget.onActualizar,child:const Text('Reintentar')),
          ] else ...[
            Wrap(spacing:6,runSpacing:4,children:[
              for(final op in const {'ventas':'Ventas','cobros':'Cobros','pedidos':'Pedidos'}.entries)
                ChoiceChip(label:Text(op.value),selected:metrica==op.key,
                  onSelected:(_)=>setState(()=>metrica=op.key)),
            ]),
            const SizedBox(height:12),
            Text(_valor(total),style:const TextStyle(fontSize:26,fontWeight:FontWeight.w900)),
            Text(switch(metrica) {
              'ventas'=>'Ventas brutas de pedidos no cancelados (antes de devoluciones)',
              'cobros'=>'Pagos confirmados, antes de reembolsos',
              _=>'Cantidad de pedidos no cancelados',
            },style:const TextStyle(color:AppColors.muted,fontSize:12)),
            const SizedBox(height:16),
            if(maximo==0) const Padding(padding:EdgeInsets.only(bottom:10),
              child:Text('Sin actividad en este periodo.',style:TextStyle(color:AppColors.muted))),
            Container(width:double.infinity,padding:const EdgeInsets.all(12),
              decoration:BoxDecoration(color:AppColors.background,borderRadius:BorderRadius.circular(12)),
              child:Text('${widget.periodo=='anio'?fechaElegida.substring(0,7):fechaElegida}  ·  ${_valor(_numero(elegido[metrica]))}',
                key:const Key('detalle_grafica'),style:const TextStyle(fontWeight:FontWeight.w800))),
            const SizedBox(height:8),
            LayoutBuilder(builder:(context,box){
              final ancho=(box.maxWidth/puntos.length).clamp(44.0,92.0).toDouble();
              return SingleChildScrollView(scrollDirection:Axis.horizontal,child:Row(
                crossAxisAlignment:CrossAxisAlignment.end,children:[
                  for(final p in puntos) SizedBox(width:ancho,child:Semantics(button:true,
                    selected:p['fecha']==fechaElegida,
                    label:'${p['fecha']}: ${_valor(_numero(p[metrica]))}',
                    child:InkWell(borderRadius:BorderRadius.circular(9),
                      key:ValueKey('barra_${p['fecha']}'),
                      onTap:()=>setState(()=>seleccionado=p['fecha'].toString()),
                      child:Padding(padding:const EdgeInsets.symmetric(horizontal:4,vertical:5),
                        child:Column(children:[
                          SizedBox(height:132,child:Align(alignment:Alignment.bottomCenter,
                            child:TweenAnimationBuilder<double>(
                              tween:Tween(begin:0.0,end:maximo>0?125*_numero(p[metrica])/maximo:0.0),
                              duration:duracion,builder:(context,alto,_)=>Container(
                                height:alto,width:ancho*.58,
                                decoration:BoxDecoration(
                                  color:p['fecha']==fechaElegida?color:color.withValues(alpha:.44),
                                  borderRadius:const BorderRadius.vertical(top:Radius.circular(7))))))),
                          const Divider(height:1),
                          const SizedBox(height:8),
                          Text(widget.periodo=='anio'?p['fecha'].toString().substring(5,7):p['fecha'].toString().substring(8,10),
                            style:const TextStyle(fontSize:11,fontWeight:FontWeight.w700)),
                        ]))),
                  )),
                ]));
            }),
            const SizedBox(height:8),
            const Text('Toca una barra para ver el valor exacto.',style:TextStyle(fontSize:12,color:AppColors.muted)),
          ],
        ]))),
      if(!widget.error) Card(child:Padding(padding:const EdgeInsets.all(16),child:Column(
        crossAxisAlignment:CrossAxisAlignment.start,children:[
          const Text('Productos más vendidos',style:TextStyle(fontSize:18,fontWeight:FontWeight.w900)),
          const SizedBox(height:6),
          const Text('Unidades de pedidos no cancelados del mismo periodo.',style:TextStyle(fontSize:12,color:AppColors.muted)),
          const SizedBox(height:12),
          if(top.isEmpty) const Text('Sin ventas de productos en este periodo.'),
          for(final p in top) Padding(padding:const EdgeInsets.only(bottom:12),child:Column(
            crossAxisAlignment:CrossAxisAlignment.start,children:[
              Text(p['nombre_producto']?.toString()??'Producto',style:const TextStyle(fontWeight:FontWeight.w700)),
              Text('${_numero(p['cantidad']).toInt()} unidades · S/ ${_numero(p['importe']).toStringAsFixed(2)}'),
              const SizedBox(height:6),
              TweenAnimationBuilder<double>(
                tween:Tween(begin:0.0,end:(_numero(p['cantidad'])/(_numero(top.first['cantidad'])>0?_numero(top.first['cantidad']):1)).clamp(0.0,1.0).toDouble()),
                duration:duracion,builder:(context,v,_)=>LinearProgressIndicator(value:v,minHeight:9,
                  color:AppColors.goldDark,borderRadius:BorderRadius.circular(6))),
            ])),
        ]))),
    ]);
  }
}
