import 'package:flutter/material.dart';
import '../services/admin_offline_repository.dart';

/// Servicios del comprador: cada consulta y operación se acota a su cuenta.
class ClienteServiciosScreen extends StatefulWidget {
  final int idCliente;
  final String vista;
  final String titulo;
  const ClienteServiciosScreen({super.key, required this.idCliente,
    required this.vista, required this.titulo});
  @override
  State<ClienteServiciosScreen> createState() => _ClienteServiciosScreenState();
}

class _ClienteServiciosScreenState extends State<ClienteServiciosScreen> {
  bool ocupado = true;
  String? error;
  List<Map<String,dynamic>> filas = [];
  @override
  void initState() {
    super.initState();
    cargar();
  }
  Future<void> cargar() async {
    if (!mounted) return;
    setState(() { ocupado = true; error = null; });
    try {
      await AdminOfflineRepository.perfilComprador(widget.idCliente);
      final r = await AdminOfflineRepository.consultar(widget.vista,id:widget.idCliente);
      if (!mounted) return;
      setState(() => filas = (r['items'] as List).whereType<Map>()
        .map((p) => Map<String,dynamic>.from(p)).toList());
    } catch(e) {
      if (mounted) setState(() => error = e.toString().replaceFirst('Bad state: ', ''));
    } finally {
      if (mounted) setState(() => ocupado = false);
    }
  }

  void aviso(String texto) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(texto)));
  }

  Future<void> guardar(Map<String,dynamic> datos) async {
    if (ocupado || !mounted) return;
    setState(() => ocupado = true);
    try {
      await AdminOfflineRepository.perfilComprador(widget.idCliente);
      await AdminOfflineRepository.operar({...datos,'id_usuario':widget.idCliente},actor:'Cliente #${widget.idCliente}');
      aviso('Cambios guardados correctamente');
    } catch(e) {
      aviso(e.toString().replaceFirst('Bad state: ', ''));
    } finally {
      if (mounted) await cargar();
    }
  }

  Future<void> editar([Map<String,dynamic>? fila]) async {
    if (ocupado) return;
    final direccion = widget.vista == 'direcciones';
    final campos = direccion
        ? ['departamento','provincia','distrito','direccion_detalle','referencia']
        : ['asunto','mensaje'];
    final etiquetas = direccion
        ? ['Departamento','Provincia','Distrito','Dirección','Referencia (opcional)']
        : ['Asunto','Mensaje'];
    final valores = <String,String>{for(final k in campos) k: fila?[k]?.toString() ?? ''};
    final form = GlobalKey<FormState>();
    final result = await showDialog<Map<String,String>>(context:context,builder:(ctx) => AlertDialog(
      title:Text(direccion ? (fila == null ? 'Nueva dirección' : 'Editar dirección') : 'Nueva consulta'),
      content:Form(key:form,child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
        for(var i=0;i<campos.length;i++) Padding(padding:const EdgeInsets.only(bottom:12),child:TextFormField(
          initialValue:valores[campos[i]], maxLength:campos[i]=='mensaje'?1000:100,
          maxLines:campos[i]=='mensaje'?4:1,
          decoration:InputDecoration(labelText:etiquetas[i],counterText:''),
          onChanged:(v)=>valores[campos[i]]=v,
          validator:(v)=>campos[i]!='referencia' && (v??'').trim().isEmpty?'Completa este campo':null,
        )),
      ]))),
      actions:[
        TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Cancelar')),
        FilledButton(onPressed:(){if(form.currentState!.validate()) Navigator.pop(ctx,valores);},child:const Text('Guardar')),
      ],
    ));
    if (result == null || !mounted) return;
    await guardar({'accion':direccion?'direccion_guardar':'soporte_crear',
      if(direccion) 'id_direccion':fila?['id_direccion']??0,...result});
  }

  Future<void> eliminar(Map<String,dynamic> fila) async {
    final ok = await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
      title:const Text('Eliminar dirección'),
      content:const Text('¿Deseas eliminar esta dirección de tu cuenta?'),
      actions:[
        TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('No')),
        FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Eliminar')),
      ],
    ));
    if(ok!=true || !mounted) return;
    await guardar({'accion':'direccion_eliminar','id_direccion':fila['id_direccion']});
  }

  @override
  Widget build(BuildContext context) {
    final direcciones = widget.vista == 'direcciones';
    final soporte = widget.vista == 'mis_consultas';
    return Scaffold(
      appBar:AppBar(title:Text(widget.titulo),actions:[
        IconButton(tooltip:'Actualizar',onPressed:ocupado?null:cargar,icon:const Icon(Icons.refresh)),
      ]),
      floatingActionButton:direcciones || soporte?FloatingActionButton.extended(
        onPressed:ocupado?null:()=>editar(),icon:const Icon(Icons.add),
        label:Text(direcciones?'Nueva dirección':'Nueva consulta')):null,
      body: ocupado?const Center(child:CircularProgressIndicator()):error!=null
        ?Center(child:Padding(padding:const EdgeInsets.all(20),child:Text(error!,textAlign:TextAlign.center)))
        :RefreshIndicator(onRefresh:cargar,child:ListView(
          physics:const AlwaysScrollableScrollPhysics(),
          padding:const EdgeInsets.fromLTRB(16,16,16,100),
          children:[
            if(widget.vista=='mis_avisos') const Padding(padding:EdgeInsets.only(bottom:16),
              child:Text('Actualizaciones de tus pedidos, documentos y consultas.')),
            if(filas.isEmpty) const Card(child:Padding(padding:EdgeInsets.all(24),child:Text('Todavía no tienes registros.',textAlign:TextAlign.center))),
            for(final p in filas) Card(child:Padding(padding:const EdgeInsets.all(16),child:Column(
              crossAxisAlignment:CrossAxisAlignment.start,children:[
                Text((direcciones?p['direccion_detalle']:soporte?p['asunto']:widget.vista=='mis_avisos'?p['titulo']:p['numero_comprobante']).toString(),
                  style:const TextStyle(fontWeight:FontWeight.w900,fontSize:17)),
                const SizedBox(height:8),
                if(direcciones)...[
                  Text([p['departamento'],p['provincia'],p['distrito']].join(' · ')),
                  if((p['referencia']??'').toString().isNotEmpty) Text('Referencia: ${p['referencia']}'),
                  Wrap(children:[
                    TextButton.icon(onPressed:()=>editar(p),icon:const Icon(Icons.edit_outlined),label:const Text('Editar')),
                    TextButton.icon(onPressed:()=>eliminar(p),icon:const Icon(Icons.delete_outline),label:const Text('Eliminar')),
                  ]),
                ] else if(soporte)...[
                  Text(p['mensaje'].toString()),
                  Text('Estado: ${p['estado']}'),
                  if((p['respuesta']??'').toString().isNotEmpty) Text('Respuesta: ${p['respuesta']}'),
                ] else if(widget.vista=='mis_avisos')...[
                  Text(p['detalle'].toString()),
                  Text((p['fecha']??'').toString().split('T').first),
                ] else ...[
                  Text('${p['tipo_comprobante']} · Pedido #${p['id_pedido']}'),
                  Text('Subtotal: S/ ${p['subtotal']}'),
                  Text('IGV: S/ ${p['igv_monto']}'),
                  Text('Total: S/ ${p['total']}',style:const TextStyle(fontWeight:FontWeight.bold)),
                  Text((p['observacion']??'Documento interno; no emitido ante SUNAT.').toString()),
                ],
              ],
            ))),
          ],
        )),
    );
  }
}
