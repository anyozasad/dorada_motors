// ignore_for_file: prefer_interpolation_to_compose_strings
import 'package:flutter/material.dart';
import '../widgets/escaner_producto.dart';

/// Formulario de pedido manual con múltiples repuestos y dirección opcional.
class AdminMobileOrderForm extends StatefulWidget {
  final List<Map<String, dynamic>> clientes, productos;
  final bool directa;
  final Future<List<Map<String, dynamic>>> Function(String) cargarDirecciones;

  const AdminMobileOrderForm({super.key, required this.clientes,
      required this.productos, required this.cargarDirecciones, this.directa=false});

  static Future<Map<String, dynamic>?> abrir(BuildContext context, {
    required List<Map<String, dynamic>> clientes,
    required List<Map<String, dynamic>> productos,
    bool directa=false,
    required Future<List<Map<String, dynamic>>> Function(String)
        cargarDirecciones,
  }) => showDialog<Map<String, dynamic>>(context: context,
      builder: (_) => AdminMobileOrderForm(clientes: clientes,
          productos: productos, cargarDirecciones: cargarDirecciones,directa:directa));

  @override
  State<AdminMobileOrderForm> createState() => _AdminMobileOrderFormState();
}

class _LineaVenta {
  String? producto;
  int revision=0;
  final cantidad = TextEditingController(text: '1');
  void dispose() => cantidad.dispose();
}

class _AdminMobileOrderFormState extends State<AdminMobileOrderForm> {
  final formulario = GlobalKey<FormState>();
  final lineas = <_LineaVenta>[_LineaVenta()];
  String? cliente, direccion;
  String entrega = 'Recojo en tienda';
  String metodo = 'Efectivo';
  bool cargando = false;
  List<Map<String, dynamic>> direcciones = [];

  @override
  void initState() {
    super.initState();
    cliente = widget.clientes.first['id_usuario'].toString();
    lineas.first.producto = widget.productos.first['id_producto'].toString();
    if(!widget.directa)cargarDirecciones();
  }

  Future<void> cargarDirecciones() async {
    final actual = cliente;
    if (actual == null) return;
    setState(() { cargando = true; direccion = null; direcciones = []; });
    try {
      final lista = await widget.cargarDirecciones(actual);
      if (!mounted || actual != cliente) return;
      setState(() {
        direcciones = lista;
        direccion = lista.isEmpty ? null : lista.first['id_direccion'].toString();
      });
    } catch (_) {
      if (mounted && actual == cliente) {
        setState(() { direcciones = []; direccion = null; });
      }
    } finally {
      if (mounted && actual == cliente) setState(() => cargando = false);
    }
  }

  @override
  void dispose() {
    for (final linea in lineas) { linea.dispose(); }
    super.dispose();
  }

  double get totalMostrador {
    var centimos=0;
    for(final l in lineas){
      final matches=widget.productos.where((p)=>p['id_producto'].toString()==l.producto);
      if(matches.isEmpty)continue;
      final p=matches.first;
      final precio=double.tryParse(p['precio'].toString())??0;
      final oferta=double.tryParse(p['precio_oferta']?.toString()??'')??0;
      final efectivo=oferta>0&&oferta<precio?oferta:precio;
      final cantidad=int.tryParse(l.cantidad.text)??0;
      if(efectivo.isFinite&&cantidad>0&&cantidad<=100000)centimos+=(efectivo*cantidad*100).round();
    }
    return centimos/100;
  }

  void buscarCodigo(_LineaVenta linea,String codigo){
    final consulta=codigo.trim().toLowerCase();
    if(consulta.isEmpty)return;
    final resultados=widget.productos.where((p)=>(p['codigo_barras']??'').toString().toLowerCase()==consulta||
      p['id_producto'].toString()==consulta).toList();
    if(resultados.length!=1){
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Código no encontrado o ambiguo.')));
      return;
    }
    setState((){linea.producto=resultados.single['id_producto'].toString();linea.revision++;});
  }

  Future<void> escanearLinea(_LineaVenta linea) async {
    final codigo=await EscanerProducto.abrir(context);
    if(!mounted||codigo==null||!lineas.contains(linea))return;
    buscarCodigo(linea,codigo);
  }

  void guardar() {
    if (cargando || !(formulario.currentState?.validate() ?? false)) return;
    if (entrega == 'Delivery' && direccion == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('El cliente necesita una dirección')));
      return;
    }
    final vistos = <String>{};
    for (final linea in lineas) {
      if (linea.producto == null || !vistos.add(linea.producto!)) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No repitas repuestos en el pedido')));
        return;
      }
    }
    Navigator.pop(context, <String, dynamic>{
      'id_usuario': cliente,
      'id_direccion': entrega == 'Delivery' ? direccion : 0,
      'tipo_entrega': entrega,
      'metodo_pago': metodo,
      if(widget.directa)'venta_directa':true,
      if(widget.directa)'total_confirmado':totalMostrador.toStringAsFixed(2),
      'items': [for (final l in lineas) {
        'id_producto': l.producto, 'cantidad': l.cantidad.text.trim(),
      }],
    });
  }

  @override
  Widget build(BuildContext context) => Dialog(
    child: ConstrainedBox(constraints:
      const BoxConstraints(maxHeight: 670, maxWidth: 540),
      child: Padding(padding: const EdgeInsets.all(15),
        child: Form(key: formulario, child: Column(children: [
          Row(children: [
            Expanded(child: Text(widget.directa?'Venta rápida en mostrador':'Registrar pedido', style: const TextStyle(
                fontSize: 20, fontWeight: FontWeight.w900))),
            IconButton(icon: const Icon(Icons.close),
                onPressed: () => Navigator.pop(context)),
          ]),
          Expanded(child: SingleChildScrollView(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: cliente, isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Cliente activo',
                    border: OutlineInputBorder()),
                  items: [for (final c in widget.clientes) DropdownMenuItem(
                    value: c['id_usuario'].toString(),
                    child: Text(c['nombres'].toString() + ' ' +
                        c['apellidos'].toString(),
                        overflow: TextOverflow.ellipsis))],
                  onChanged: (v) {
                    setState(() => cliente = v);
                    if(!widget.directa)cargarDirecciones();
                  },
                ),
                const SizedBox(height: 12),
                if(!widget.directa) DropdownButtonFormField<String>(
                  initialValue: entrega,
                  decoration: const InputDecoration(labelText: 'Entrega',
                    border: OutlineInputBorder()),
                  items: const [
                    DropdownMenuItem(value: 'Recojo en tienda',
                      child: Text('Recojo en tienda')),
                    DropdownMenuItem(value: 'Delivery', child: Text('Delivery')),
                  ],
                  onChanged: (v) { if (v != null) setState(() => entrega = v); },
                ),
                if (entrega == 'Delivery') ...[
                  const SizedBox(height: 12),
                  if (cargando) const LinearProgressIndicator(),
                  DropdownButtonFormField<String>(
                    key: ValueKey('direccion-$cliente-$direccion'),
                    initialValue: direccion, isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Dirección del cliente',
                      border: OutlineInputBorder()),
                    items: [for (final d in direcciones) DropdownMenuItem(
                      value: d['id_direccion'].toString(),
                      child: Text(d['direccion_detalle'].toString(),
                          overflow: TextOverflow.ellipsis))],
                    onChanged: cargando ? null : (v) => direccion = v,
                    validator: (v) => entrega == 'Delivery' && v == null
                        ? 'Selecciona una dirección' : null,
                  ),
                ],
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: metodo,
                  decoration: const InputDecoration(labelText: 'Pago',
                    border: OutlineInputBorder()),
                  items: const [
                    DropdownMenuItem(value: 'Efectivo', child: Text('Efectivo')),
                    DropdownMenuItem(value: 'Yape', child: Text('Yape')),
                    DropdownMenuItem(value: 'Plin', child: Text('Plin')),
                    DropdownMenuItem(value: 'Transferencia',
                      child: Text('Transferencia')),
                  ],
                  onChanged: (v) { if (v != null) metodo = v; },
                ),
                const SizedBox(height: 10),
                for (var i = 0; i < lineas.length; i++)
                  Card(key: ObjectKey(lineas[i]), child: Padding(
                    padding: const EdgeInsets.all(10),
                    child: Column(children: [
                      Row(children: [
                        Expanded(child: Text('Repuesto ' + (i+1).toString())),
                        if (lineas.length > 1)
                          IconButton(icon: const Icon(Icons.delete_outline),
                            onPressed: () => setState(() {
                              final item = lineas.removeAt(i);
                              WidgetsBinding.instance.addPostFrameCallback(
                                  (_) => item.dispose());
                            })),
                      ]),
                      if(widget.directa&&EscanerProducto.disponible) OutlinedButton.icon(
                        onPressed:()=>escanearLinea(lineas[i]),icon:const Icon(Icons.qr_code_scanner),
                        label:const Text('Escanear producto')),
                      if(widget.directa) Padding(padding:const EdgeInsets.only(bottom:8),child:TextFormField(
                        decoration:const InputDecoration(labelText:'Buscar código / ID y presionar Intro',prefixIcon:Icon(Icons.qr_code_scanner)),
                        textInputAction:TextInputAction.search,onFieldSubmitted:(v)=>buscarCodigo(lineas[i],v))),
                      DropdownButtonFormField<String>(
                        key:ValueKey(lineas[i].revision),
                        initialValue: lineas[i].producto,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Producto', border: OutlineInputBorder()),
                        items: [for (final p in widget.productos)
                          DropdownMenuItem(
                            value: p['id_producto'].toString(),
                            child: Text(p['nombre_producto'].toString() +
                              ' (stock ' + p['stock'].toString() + ')',
                              overflow: TextOverflow.ellipsis))],
                        onChanged: (v) => setState(()=>lineas[i].producto = v),
                      ),
                      const SizedBox(height: 9),
                      TextFormField(controller: lineas[i].cantidad,
                        keyboardType: TextInputType.number,
                        onChanged:(_)=>setState((){}),
                        decoration: const InputDecoration(
                          labelText: 'Cantidad', border: OutlineInputBorder()),
                        validator: (v) {
                          final qty = int.tryParse(v ?? '');
                          return qty == null || qty < 1 || qty > 100000
                            ? 'Cantidad incorrecta' : null;
                        },
                      ),
                    ]))),
                TextButton.icon(onPressed: lineas.length >= 30 ? null : () {
                  setState(() => lineas.add(_LineaVenta()
                    ..producto = widget.productos.first['id_producto']
                        .toString()));
                }, icon: const Icon(Icons.add),
                  label: const Text('Agregar otro repuesto')),
                if(widget.directa) Text('TOTAL A COBRAR: S/ ${totalMostrador.toStringAsFixed(2)}',
                  style:const TextStyle(fontSize:21,fontWeight:FontWeight.w900))
                else const Text('Los precios, las ofertas, el costo de entrega y el stock se verifican al guardar.'),
              ]))),
          const SizedBox(height: 8),
          SizedBox(width: double.infinity, child: FilledButton.icon(
            onPressed: cargando ? null : guardar,
            icon: const Icon(Icons.save_outlined),
            label: Text(widget.directa?'Revisar y cobrar':'Guardar pedido'))),
        ])),
      ),
    ),
  );
}
