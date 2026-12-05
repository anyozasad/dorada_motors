// ignore_for_file: prefer_interpolation_to_compose_strings, curly_braces_in_flow_control_structures, unnecessary_underscores
import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../services/admin_offline_repository.dart';
import '../services/offline_database.dart';
import '../services/local_customer_sync.dart';
import '../services/api_service.dart';
import '../services/api_server_address.dart';
import '../services/local_store.dart';
import '../theme/app_theme.dart';
import '../widgets/ui_motion.dart';
import '../widgets/identidad_tienda.dart';
import '../widgets/confirmar_cierre_sesion.dart';
import 'cliente_servicios_screen.dart';

/// Tienda y administrador usan exactamente el mismo catálogo SQLite.
/// Esta pantalla no necesita red, Apache ni la base MySQL de una laptop.
class LocalCustomerScreen extends StatefulWidget {
  final bool registrarInicialmente;
  final String? correoInicial;
  final String? claveInicial;

  const LocalCustomerScreen({
    super.key,
    this.registrarInicialmente = false,
    this.correoInicial,
    this.claveInicial,
  });
  @override
  State<LocalCustomerScreen> createState() => _LocalCustomerScreenState();
}

class _LocalCustomerScreenState extends State<LocalCustomerScreen> with WidgetsBindingObserver {
  final correo = TextEditingController();
  final clave = TextEditingController();
  final nombre = TextEditingController();
  final apellido = TextEditingController();
  final telefono = TextEditingController();
  final buscar = TextEditingController();
  int? idCliente;
  int tab = 0;
  bool reducirAnimaciones = false;
  Map<String,dynamic> perfil = {};
  Map<String,dynamic> datosTienda = {};
  String marcaFiltro = '';
  bool nuevo = false;
  bool trabajando = false;
  bool _cerrandoSesion = false;
  bool sincronizando = false;
  int pendientesMysql = 0;
  Timer? reintento;
  List<Map<String,dynamic>> productos = [];
  List<Map<String,dynamic>> pedidos = [];
  Map<int,int> carrito = {};
  Set<int> favoritos = {};
  bool soloFavoritos = false;
  bool soloDisponibles = false;
  bool soloOfertas = false;
  String ordenCatalogo = 'Recomendados';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    reintento = Timer.periodic(const Duration(seconds: 60), (_) {
      if (mounted && idCliente != null) {
        unawaited(reintentarSync());
      }
    });
    nuevo = widget.registrarInicialmente;
    correo.text = widget.correoInicial?.trim() ?? '';
    clave.text = widget.claveInicial ?? '';
    if (!nuevo && correo.text.isNotEmpty && clave.text.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) autenticar();
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && idCliente != null) {
      unawaited(cargar());
      unawaited(reintentarSync());
    }
  }

  @override
  void dispose() {
    reintento?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    for (final c in [correo,clave,nombre,apellido,telefono,buscar]) {
      c.dispose();
    }
    super.dispose();
  }

  void aviso(String mensaje) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(mensaje)));
  }

  Future<void> autenticar() async {
    if (trabajando) return;
    setState(() => trabajando = true);
    try {
      final int? id = nuevo
        ? await AdminOfflineRepository.registrarComprador(
            nombres: nombre.text, apellidos: apellido.text,
            correo: correo.text, telefono: telefono.text,
            contrasena: clave.text)
        : await AdminOfflineRepository.autenticarComprador(
            correo.text, clave.text);
      if (id == null) throw StateError('Correo o contraseña incorrectos');
      final copia = await OfflineDatabase.leer('carrito-cliente-local:$id',
        'carrito');
      final recuperado = <int,int>{};
      if (copia is Map) {
        for (final e in copia.entries) {
          final pid = int.tryParse(e.key.toString());
          final qty = int.tryParse(e.value.toString());
          if (pid != null && qty != null && qty > 0) recuperado[pid] = qty;
        }
      }
      final preferencias = await OfflineDatabase.leer('preferencias-cliente:$id', 'ajustes');
      final datosPerfil = await AdminOfflineRepository.perfilComprador(id);
      final guardados = await OfflineDatabase.leer('preferencias-cliente:$id', 'favoritos');
      if (!mounted) return;
      setState(() {
        perfil = datosPerfil;
        favoritos = guardados is List ? guardados.whereType<int>().toSet() : <int>{};
        soloFavoritos = false;
        soloDisponibles = false;
        ordenCatalogo = 'Recomendados';
        reducirAnimaciones = preferencias is Map && preferencias['reducir_animaciones'] == true;
        idCliente = id;
        carrito = recuperado;
        tab = 0;
      });
      await cargar();
      await actualizarPendientes();
      final password = clave.text;
      clave.clear();
      if (!ApiService.requiereConfigurarServidorEnAndroid) {
        unawaited(sincronizarAlEntrar(password));
      }
    } catch (e) {
      aviso(e.toString().replaceFirst('Bad state: ', ''));
    } finally {
      if (mounted) setState(() => trabajando = false);
    }
  }

  Future<void> actualizarPendientes() async {
    final id = idCliente;
    if (id == null) return;
    final cantidad = await LocalCustomerSync.pendientes(id);
    if (mounted) setState(() => pendientesMysql = cantidad);
  }

  Future<void> sincronizarAlEntrar(String password) async {
    if (sincronizando || idCliente == null ||
        ApiService.requiereConfigurarServidorEnAndroid) return;
    setState(() => sincronizando = true);
    try {
      final r = await LocalCustomerSync().conClave(idCliente!, password);
      if (r.enviados > 0 && mounted) {
        aviso('Se enviaron ' + r.enviados.toString() +
            ' pedido(s). Los pagos están pendientes de verificación.');
      }
      if (r.errores.isNotEmpty) aviso(r.errores.first);
    } catch (e) {
      // No se elimina ningún pedido local por fallas del servidor.
      aviso('No se pudieron enviar los pedidos: ' +
          e.toString().replaceFirst('Bad state: ', ''));
    } finally {
      if (mounted) setState(() => sincronizando = false);
      await actualizarPendientes();
    }
  }

  Future<void> reintentarSync() async {
    if (sincronizando || idCliente == null ||
        ApiService.requiereConfigurarServidorEnAndroid) return;
    setState(() => sincronizando = true);
    try {
      final r = await LocalCustomerSync().reintentar(idCliente!);
      if (r != null && r.enviados > 0) {
        aviso('Se actualizaron ' + r.enviados.toString() + ' pedido(s).');
      }
    } catch (_) {
      // El servidor puede estar temporalmente apagado. Retener SQLite.
    } finally {
      if (mounted) setState(() => sincronizando = false);
      await actualizarPendientes();
    }
  }

  Future<void> sincronizarAhora() async {
    final id = idCliente;
    if (id == null || sincronizando) return;
    final servidor = TextEditingController(
        text: (await LocalStore.getApiBaseUrl()) ?? '');
    final claveSync = TextEditingController();
    if (!mounted) { servidor.dispose(); claveSync.dispose(); return; }
    final valores = await showDialog<Map<String,String>>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Actualizar mis pedidos'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Text('Puedes enviar tus pedidos a la tienda para su revisión. '
                'Se verificarán los productos, precios y disponibilidad.'),
            const SizedBox(height: 12),
            TextField(controller: servidor,
              keyboardType: TextInputType.url,
              decoration: const InputDecoration(
                labelText: 'Dirección del servicio de la tienda',
                hintText: 'https://tu-servidor.com/dorada_api',
                border: OutlineInputBorder(),
              )),
            const SizedBox(height: 12),
            TextField(controller: claveSync, obscureText: true,
              decoration: const InputDecoration(
                labelText: 'Contraseña de tu cuenta',
                border: OutlineInputBorder(),
              )),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancelar')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, {
              'servidor': servidor.text.trim(),
              'clave': claveSync.text,
            }),
            child: const Text('Actualizar pedidos'),
          ),
        ],
      ),
    );
    servidor.dispose();
    claveSync.dispose();
    if (valores == null || !mounted) return;
    final original = ApiService.baseUrl;
    setState(() => sincronizando = true);
    var validado = false;
    try {
      final url = ApiServerAddress.normalizar(valores['servidor'] ?? '');
      if (url.isEmpty) {
        throw StateError('Ingresa la dirección del servicio de la tienda.');
      }
      final uri = Uri.parse(url);
      final host = uri.host.toLowerCase();
      final privado = host.startsWith('192.168.') ||
          host.startsWith('10.') ||
          RegExp(r'^172\.(1[6-9]|2[0-9]|3[01])\.').hasMatch(host);
      if (uri.scheme != 'https' && !privado) {
        throw StateError('Utiliza HTTPS para enviar contraseñas fuera '
            'de la red Wi-Fi privada.');
      }
      ApiService.configurarServidor(url);
      final sync = LocalCustomerSync();
      await sync.verificarServidor();
      await LocalStore.saveApiBaseUrl(url);
      validado = true;
      final r = await sync.conClave(id, valores['clave'] ?? '');
      await actualizarPendientes();
      if (!mounted) return;
      if (r.errores.isEmpty) {
        aviso(r.enviados == 0
            ? 'Tus pedidos están actualizados.'
            : 'Se enviaron ' + r.enviados.toString() +
                ' pedido(s). Puedes comprobarlos en el dashboard.');
      } else {
        aviso('Se enviaron ' + r.enviados.toString() +
            ' pedido(s), pero aún quedan pendientes: ' + r.errores.first);
      }
    } catch (e) {
      if (!validado) ApiService.configurarServidor(original);
      aviso('No se pudo actualizar la información. Tus pedidos se conservaron: ' +
          e.toString().replaceFirst('Bad state: ', ''));
    } finally {
      if (mounted) setState(() => sincronizando = false);
      await actualizarPendientes();
    }
  }

  Future<void> cargar() async {
    try {
      final catalogo = await AdminOfflineRepository.consultar('productos');
      final tienda = await AdminOfflineRepository.consultar('configuracion');
      final lista = idCliente == null ? [] :
        (await AdminOfflineRepository.consultar(
          'mis_pedidos',id:idCliente))['items'] as List;
      if (mounted) setState(() {
        datosTienda = Map<String,dynamic>.from(tienda['configuracion'] as Map);
        productos = ((catalogo['items'] as List?) ?? const [])
          .whereType<Map>().map((p)=>Map<String,dynamic>.from(p)).toList();
        pedidos = lista.whereType<Map>()
          .map((p)=>Map<String,dynamic>.from(p)).toList();
      });
    } catch(e) {
      aviso(e.toString().replaceFirst('Bad state: ', ''));
    }
  }

  double precio(Map<String,dynamic> p) {
    final base = double.tryParse(p['precio']?.toString() ?? '') ?? 0;
    final oferta = double.tryParse(p['precio_oferta']?.toString() ?? '') ?? 0;
    return oferta > 0 && oferta < base ? oferta : base;
  }

  int stock(Map<String,dynamic> p) =>
    int.tryParse(p['stock']?.toString() ?? '') ?? 0;

  Future<void> cambiar(Map<String,dynamic> p,int delta) async {
    if (idCliente == null || trabajando) return;
    final id = int.tryParse(p['id_producto'].toString()) ?? 0;
    final qty = (carrito[id] ?? 0) + delta;
    if (qty < 0 || (delta > 0 && qty > stock(p))) {
      aviso('Cantidad no disponible en el inventario');
      return;
    }
    final nuevos = Map<int,int>.from(carrito);
    if (qty == 0) { nuevos.remove(id); } else { nuevos[id] = qty; }
    await guardarCarrito(nuevos);
  }

  Future<void> guardarCarrito(Map<int,int> nuevos) async {
    if (idCliente == null || trabajando) return;
    final anterior = Map<int,int>.from(carrito);
    setState(() { carrito = nuevos; trabajando = true; });
    try {
      await OfflineDatabase.guardar('carrito-cliente-local:$idCliente',
        'carrito',{
          for (final e in nuevos.entries) e.key.toString():e.value,
        });
    } catch (_) {
      if (mounted) setState(() => carrito = anterior);
      aviso('No se pudo guardar el carrito. Inténtalo nuevamente.');
    } finally {
      if (mounted) setState(() => trabajando = false);
    }
  }

  Map<int, int> get existencias => {
    for (final p in productos)
      (int.tryParse(p['id_producto'].toString()) ?? 0): stock(p),
  };

  List<int> get articulosRetirados {
    final actuales = existencias;
    return carrito.keys.where((id) => !actuales.containsKey(id)).toList();
  }

  bool get carritoValido {
    final actuales = existencias;
    return carrito.isNotEmpty && carrito.entries.every((e) =>
        e.value > 0 && e.value <= (actuales[e.key] ?? 0));
  }

  double get total => productos.fold<double>(0,(s,p) =>
      s + precio(p)*(carrito[int.tryParse(p['id_producto'].toString()) ?? 0] ?? 0));

  Future<Map<String,dynamic>> operarCliente(Map<String,dynamic> datos) =>
      AdminOfflineRepository.operar(datos,actor:'Cliente #${idCliente ?? 0}');

  Future<void> confirmarCompra() async {
    if (idCliente == null || trabajando || carrito.isEmpty) return;
    setState(() => trabajando = true);
    try {
      await cargar();
      if (!mounted || idCliente == null) return;
      if (!carritoValido) {
        aviso('Revisa las cantidades y los artículos retirados antes de comprar.');
        return;
      }
      final direcciones = (await AdminOfflineRepository.consultar('direcciones', id:idCliente))['items'] as List;
      if (!mounted) return;
      final tarifa = double.tryParse(datosTienda['costo_delivery']?.toString() ?? '') ?? 0;
      final opciones = await Navigator.push<Map<String,dynamic>>(context,
        MaterialPageRoute(builder: (_) => _LocalCheckout(
          total: total, costoDelivery: tarifa.isFinite && tarifa >= 0 ? tarifa : 0,
          direcciones: direcciones.whereType<Map>().map((p) => Map<String,dynamic>.from(p)).toList(),
          unidades: carrito.values.fold<int>(0, (a,b) => a+b),
        )));
      if (opciones == null || !mounted) return;
      var idDireccion = int.tryParse(opciones['id_direccion']?.toString() ?? '') ?? 0;
      if (opciones['tipo_entrega'] == 'Delivery' && idDireccion == 0) {
        final d = await operarCliente({
          'accion':'direccion_guardar','id_usuario':idCliente!,
          'id_direccion':0,
          'departamento':opciones['departamento'],
          'provincia':opciones['provincia'],
          'distrito':opciones['distrito'],
          'direccion_detalle':opciones['direccion_detalle'],
          'referencia':opciones['referencia'],
        });
        idDireccion = int.tryParse(d['id_direccion'].toString()) ?? 0;
        if (idDireccion <= 0) throw StateError('Dirección no guardada');
      }
      final r = await operarCliente({
        'accion':'pedido_manual',
        'id_usuario':idCliente!,'id_direccion':idDireccion,
        'tipo_entrega':opciones['tipo_entrega'],
        'metodo_pago':opciones['metodo_pago'],
        'total_confirmado':opciones['total_confirmado'],
        'items':[
          for (final e in carrito.entries)
            {'id_producto':e.key,'cantidad':e.value},
        ],
      });
      // Pedido y descuento de inventario son un cambio atómico de SQLite.
      // El carrito se vacía al confirmarse la venta, nunca antes.
      carrito = {};
      await OfflineDatabase.guardar('carrito-cliente-local:$idCliente',
        'carrito',{});
      await cargar();
      await actualizarPendientes();
      if (mounted) setState(() => tab=2);
      aviso('Pedido #' + r['id_pedido'].toString() +
        ' registrado correctamente. Pago pendiente de verificación.');
    } catch(e) {
      aviso(e.toString().replaceFirst('Bad state: ', ''));
      await cargar();
    } finally {
      if (mounted) setState(() => trabajando = false);
    }
  }

  Future<void> salir() async {
    if (_cerrandoSesion || trabajando || !mounted) return;
    _cerrandoSesion = true;
    try {
      if (!await confirmarCierreSesion(context) || !mounted || trabajando) return;
      if (Navigator.of(context).canPop()) {
        Navigator.of(context).pop();
        return;
      }
      setState(() {
        idCliente=null;tab=0;carrito={};productos=[];pedidos=[];
        correo.clear();clave.clear();nombre.clear();apellido.clear();
        pendientesMysql=0;
        telefono.clear();buscar.clear();nuevo=false;
        marcaFiltro='';categoriaFiltro='';portadaActual=0;
        favoritos={};soloFavoritos=false;soloDisponibles=false;soloOfertas=false;ordenCatalogo='Recomendados';
      });
    } finally {
      _cerrandoSesion = false;
    }
  }

  Widget foto(String valor) {
    if (valor.startsWith('assets/')) {
      return Image.asset(valor,fit:BoxFit.contain,
        errorBuilder:(_,__,___)=>const Icon(Icons.image_not_supported));
    }
    if (!kIsWeb && valor.startsWith('/')) {
      return Image.file(File(valor),fit:BoxFit.contain,
        errorBuilder:(_,__,___)=>const Icon(Icons.image_not_supported));
    }
    return const Icon(Icons.inventory_2_outlined);
  }

  Future<void> alternarFavorito(int id) async {
    final cliente = idCliente;
    if (cliente == null || trabajando) return;
    final nuevos = Set<int>.of(favoritos);
    if (!nuevos.remove(id)) nuevos.add(id);
    setState(() => trabajando = true);
    try {
      await OfflineDatabase.guardar('preferencias-cliente:$cliente', 'favoritos', nuevos.toList());
      if (mounted && idCliente == cliente) setState(() => favoritos = nuevos);
    } catch (_) {
      aviso('No se pudo guardar el favorito');
    } finally {
      if (mounted) setState(() => trabajando = false);
    }
  }

  Iterable<Map<String,dynamic>> get filtrados {
    final texto = buscar.text.trim().toLowerCase();
    final lista = productos.where((p) {
      final campos = [p['nombre_producto'], p['nombre_marca'], p['nombre_categoria'],p['compatibilidad'],p['tipo_vehiculo'],p['codigo_barras']].join(' ').toLowerCase();
      final id = int.tryParse(p['id_producto'].toString()) ?? 0;
      return campos.contains(texto) &&
        (marcaFiltro.isEmpty || p['nombre_marca'].toString() == marcaFiltro) &&
        (categoriaFiltro.isEmpty || p['nombre_categoria'].toString() == categoriaFiltro) &&
        (!soloFavoritos || favoritos.contains(id)) &&
        (!soloDisponibles || stock(p) > 0) &&
        (!soloOfertas || precio(p)<(double.tryParse(p['precio'].toString())??0));
    }).toList();
    if (ordenCatalogo == 'Menor precio') lista.sort((a,b) => precio(a).compareTo(precio(b)));
    if (ordenCatalogo == 'Mayor precio') lista.sort((a,b) => precio(b).compareTo(precio(a)));
    if (ordenCatalogo == 'Nombre A-Z') lista.sort((a,b) => a['nombre_producto'].toString().compareTo(b['nombre_producto'].toString()));
    return lista;
  }

  int portadaActual = 0;
  String categoriaFiltro = '';

  Widget portadaTienda() {
    final destacados = productos.where((p) => stock(p) > 0 && (p['imagen_url']?.toString() ?? '').isNotEmpty).take(5).toList();
    final cantidad = destacados.isEmpty ? 1 : destacados.length;
    return Column(children: [
      SizedBox(height: MediaQuery.textScalerOf(context).scale(1) > 1.2 ? 300 : 246, child: PageView.builder(
        itemCount: cantidad,
        onPageChanged: (i) => setState(() => portadaActual = i),
        itemBuilder: (context, i) {
          final producto = destacados.isEmpty ? null : destacados[i];
          return MetalSurface(
            radius: 26,
            padding: EdgeInsets.zero,
            child: Stack(children: [
              Positioned(right: -32, top: -30, child: Container(width: 194, height: 194,
                decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: AppColors.gold.withValues(alpha: .18), width: 22)))),
              Positioned(right: -26, bottom: -60, child: Container(width: 180, height: 180,
                decoration: BoxDecoration(shape: BoxShape.circle, color: AppColors.gold.withValues(alpha: .08)))),
              Padding(padding: const EdgeInsets.all(18), child: Row(children: [
                Expanded(flex: 6, child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
                  Text((datosTienda['nombre_comercial']??'Dorada Motors').toString().toUpperCase(),maxLines:2,overflow:TextOverflow.ellipsis, style: const TextStyle(color: AppColors.gold, fontSize: 10, letterSpacing: 1.6, fontWeight: FontWeight.w900)),
                  const SizedBox(height: 10),
                  Text(producto == null ? 'Equipa tu próxima ruta' : producto['nombre_producto'].toString(),
                    maxLines: 3, overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white, fontSize: 23, height: 1.06, fontWeight: FontWeight.w900)),
                  const SizedBox(height: 8),
                  Text(producto == null ? 'Moto y motokar' : 'S/ '+precio(producto).toStringAsFixed(2),
                    style: const TextStyle(color: Colors.white70, fontSize: 14, fontWeight: FontWeight.w700)),
                  if (producto != null) ...[
                    const SizedBox(height: 10),
                    FilledButton(onPressed: trabajando || (carrito[int.tryParse(producto['id_producto'].toString()) ?? 0] ?? 0) >= stock(producto) ? null : () => cambiar(producto, 1),
                      style: FilledButton.styleFrom(backgroundColor: AppColors.gold, foregroundColor: AppColors.navy, minimumSize: const Size(0, 40), padding: const EdgeInsets.symmetric(horizontal: 12)),
                      child: const Text('Agregar al carrito')),
                  ],
                ])),
                const SizedBox(width: 10),
                Expanded(flex: 4, child: producto == null ? const Icon(Icons.two_wheeler_rounded, color: AppColors.gold, size: 58)
                  : RevealOnMount(key: ValueKey(producto['id_producto']), beginOffset: const Offset(.12, 0), child: foto(producto['imagen_url']?.toString() ?? ''))),
              ])),
            ]),
          );
        },
      )),
      const SizedBox(height: 12),
      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        for (var i = 0; i < cantidad; i++)
          AnimatedContainer(duration: Duration(milliseconds: MediaQuery.of(context).disableAnimations ? 0 : 200),
            margin: const EdgeInsets.symmetric(horizontal: 3),
            width: portadaActual == i ? 22 : 7, height: 7,
            decoration: BoxDecoration(color: portadaActual == i ? AppColors.goldDark : AppColors.border, borderRadius: BorderRadius.circular(8))),
      ]),
      const SizedBox(height: 18),
    ]);
  }

  Future<void> verRepuesto(Map<String,dynamic> p) async {
    final id = int.tryParse(p['id_producto'].toString()) ?? 0;
    await showModalBottomSheet<void>(
      context: context, isScrollControlled: true,
      showDragHandle: true, useSafeArea: true,
      backgroundColor: AppColors.surface,
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .86),
      builder: (ctx) => StatefulBuilder(builder: (ctx, actualizar) {
        final cantidad = carrito[id] ?? 0;
        final disponible = stock(p);
        return SafeArea(top: false, child: Column(mainAxisSize: MainAxisSize.min, children: [
          Flexible(child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              SizedBox(height: 180, child: MetalSurface(dark: false, child: Center(child: foto(p['imagen_url']?.toString() ?? '')))),
              const SizedBox(height: 18),
              Text(p['nombre_producto'].toString(), style: const TextStyle(color: AppColors.ink, fontSize: 24, fontWeight: FontWeight.w900)),
              const SizedBox(height: 8),
              Text([p['nombre_marca'], p['nombre_categoria']].where((v) => v != null).join(' · '), style: const TextStyle(color: AppColors.muted)),
              const SizedBox(height: 12),
              Text('S/ '+precio(p).toStringAsFixed(2), style: const TextStyle(color: AppColors.ink, fontSize: 28, fontWeight: FontWeight.w900)),
              const SizedBox(height: 8),
              Text(disponible > 0 ? '$disponible unidades disponibles' : 'Producto agotado', style: TextStyle(color: disponible > 0 ? AppColors.success : AppColors.danger, fontWeight: FontWeight.w700)),
              if ((p['descripcion']?.toString() ?? '').trim().isNotEmpty) ...[
                const SizedBox(height: 14),
                Text(p['descripcion'].toString()),
              ],
            ]),
          )),
          Container(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
            decoration: const BoxDecoration(color: AppColors.surface, border: Border(top: BorderSide(color: AppColors.border))),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
              FilledButton.icon(onPressed: trabajando || cantidad >= disponible ? null : () async {
                final operacion = cambiar(p, 1);
                actualizar(() {});
                await operacion;
                if (ctx.mounted) actualizar(() {});
              }, icon: const Icon(Icons.add_shopping_cart_rounded),
                label: Text(disponible == 0 ? 'Agotado' : cantidad >= disponible ? 'Stock máximo en carrito' : cantidad > 0 ? 'Agregar otra unidad' : 'Agregar al carrito')),
              if (cantidad > 0) ...[
                const SizedBox(height: 8),
                OutlinedButton.icon(onPressed: trabajando ? null : () {
                  Navigator.pop(ctx);
                  if (mounted) setState(() => tab = 1);
                }, icon: const Icon(Icons.shopping_bag_outlined), label: Text('Ver mi carrito ($cantidad)')),
              ],
            ]),
          ),
        ]));
      }));
  }

  void limpiarFiltros() {
    setState(() { buscar.clear(); marcaFiltro = ''; categoriaFiltro = ''; soloFavoritos = false; soloDisponibles = false; soloOfertas=false; ordenCatalogo = 'Recomendados'; });
  }

  Widget tarjetaCatalogo(Map<String,dynamic> p) {
    final id = int.tryParse(p['id_producto'].toString()) ?? 0;
    final qty = carrito[id] ?? 0;
    final disponible = stock(p);
    final marca = p['nombre_marca']?.toString() ?? '';
    final nombre = p['nombre_producto']?.toString() ?? '';
    return Card(
      key: ValueKey('catalogo-$id'),
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(child: InkWell(onTap: () => verRepuesto(p), borderRadius: BorderRadius.circular(16), child: Stack(fit: StackFit.expand, children: [
            MetalSurface(dark: false, radius: 16, padding: const EdgeInsets.all(12),
              child: foto(p['imagen_url']?.toString() ?? '')),
            Positioned(top: 7, left: 7, right: 43, child: Align(alignment: Alignment.centerLeft,
              child: Container(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(8)),
                child: Text(marca, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 10, color: AppColors.goldDark, fontWeight: FontWeight.w800))))),
            Positioned(top: 2, right: 2, child: Material(
              color: Colors.white, shape: const CircleBorder(),
              child: IconButton(tooltip: favoritos.contains(id) ? 'Quitar de favoritos' : 'Guardar favorito',
                onPressed: trabajando ? null : () => alternarFavorito(id),
                icon: Icon(favoritos.contains(id) ? Icons.favorite_rounded : Icons.favorite_border_rounded, color: favoritos.contains(id) ? AppColors.danger : AppColors.ink, size: 20)),
            )),
          ]))),
          const SizedBox(height: 10),
          GestureDetector(onTap: () => verRepuesto(p), child: Text(nombre, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, height: 1.2, fontWeight: FontWeight.w800))),
          const SizedBox(height: 5),
          Text(disponible > 0 ? '$disponible disponibles' : 'Agotado', style: TextStyle(fontSize: 11, color: disponible > 0 ? AppColors.success : AppColors.danger)),
          const SizedBox(height: 6),
          Text('S/ '+precio(p).toStringAsFixed(2), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w900, letterSpacing: -.6)),
          const SizedBox(height: 8),
          if (qty == 0)
            FilledButton.icon(onPressed: trabajando || disponible == 0 ? null : () => cambiar(p, 1),
              style: FilledButton.styleFrom(minimumSize: const Size(0, 44), padding: const EdgeInsets.symmetric(horizontal: 8)),
              icon: const Icon(Icons.add_shopping_cart_rounded, size: 17), label: Text(disponible > 0 ? 'Agregar' : 'Agotado'))
          else
            Container(decoration: BoxDecoration(color: AppColors.goldSoft, borderRadius: BorderRadius.circular(14)),
              child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                IconButton(tooltip: 'Quitar', onPressed: trabajando ? null : () => cambiar(p, -1), icon: const Icon(Icons.remove_rounded)),
                AnimatedSwitcher(duration: Duration(milliseconds: MediaQuery.of(context).disableAnimations ? 0 : 180), child: Text('$qty', key: ValueKey(qty), style: const TextStyle(fontWeight: FontWeight.w900))),
                IconButton(tooltip: 'Agregar', onPressed: trabajando || qty >= disponible ? null : () => cambiar(p, 1), icon: const Icon(Icons.add_rounded)),
              ])),
        ]),
      ),
    );
  }

  Widget estadoVacio(IconData icono, String titulo, String detalle, {bool comprar = false}) => Card(
    child: Padding(padding: const EdgeInsets.all(28), child: Column(children: [
      CircleAvatar(radius: 30, backgroundColor: AppColors.goldSoft, child: Icon(icono, color: AppColors.goldDark, size: 30)),
      const SizedBox(height: 14),
      Text(titulo, textAlign: TextAlign.center, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w900)),
      const SizedBox(height: 8),
      Text(detalle, textAlign: TextAlign.center, style: const TextStyle(color: AppColors.muted)),
      if (comprar) ...[const SizedBox(height: 18), FilledButton(onPressed: () => setState(() => tab = 0), child: const Text('Explorar productos'))],
    ])),
  );

  Future<void> verMiPedido(Map<String,dynamic> p) async {
    final cliente = idCliente;
    final id = int.tryParse(p['id_pedido'].toString());
    if (cliente == null || id == null || trabajando) return;
    setState(() => trabajando = true);
    try {
      final detalle = await AdminOfflineRepository.consultar('pedido_detalle', id: id);
      if (!mounted || idCliente != cliente) return;
      final pedido = Map<String,dynamic>.from(detalle['pedido'] as Map);
      if (pedido['id_usuario'].toString() != cliente.toString()) {
        throw StateError('Pedido no disponible');
      }
      final lineas = (detalle['lineas'] as List).whereType<Map>().toList();
      final pagos = (detalle['pagos'] as List).whereType<Map>().toList();
      await showModalBottomSheet<void>(context: context, isScrollControlled: true,
        useSafeArea: true, showDragHandle: true, backgroundColor: AppColors.surface,
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .85),
        builder: (ctx) => SafeArea(top: false, child: Column(mainAxisSize: MainAxisSize.min, children: [
          Flexible(child: ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(20,0,20,16), children: [
            Text('Pedido #$id', style: const TextStyle(color: AppColors.ink, fontSize: 24, fontWeight: FontWeight.w900)),
            const SizedBox(height: 8),
            Text('Estado: ${pedido['estado_pedido']} · ${pedido['tipo_entrega']}'),
            const SizedBox(height: 18),
            const Text('Productos', style: TextStyle(fontWeight: FontWeight.w900, color: AppColors.ink)),
            for (final linea in lineas) ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(linea['nombre_producto']?.toString() ?? 'Producto #${linea['id_producto']}'),
              subtitle: Text('${linea['cantidad']} unidades'),
              trailing: Text('S/ ${linea['subtotal'] ?? linea['precio_unitario'] ?? '—'}'),
            ),
            const Divider(),
            Text('Total: S/ ${pedido['total']}', style: const TextStyle(color: AppColors.ink, fontSize: 22, fontWeight: FontWeight.w900)),
            const SizedBox(height: 16),
            const Text('Pagos registrados', style: TextStyle(fontWeight: FontWeight.w900, color: AppColors.ink)),
            for (final pago in pagos) ListTile(contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.payments_outlined),
              title: Text(pago['metodo_pago']?.toString() ?? 'Pago'),
              subtitle: Text(pago['estado_pago']?.toString() ?? ''),
              trailing: Text('S/ ${pago['monto']}')),
            if (pagos.isEmpty) const Text('No hay pagos registrados.'),
          ])),
          Padding(padding: const EdgeInsets.fromLTRB(20,8,20,16), child: SizedBox(width: double.infinity,
            child: FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cerrar detalle')))),
        ])),
      );
    } catch (e) {
      aviso(e.toString().replaceFirst('Bad state: ', ''));
    } finally {
      if (mounted) setState(() => trabajando = false);
    }
  }

  Future<void> cancelarMiPedido(Map<String,dynamic> p) async {
    final id = idCliente;
    if (id == null || trabajando) return;
    final acepta = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: const Text('Cancelar pedido'),
      content: const Text('Solo se cancelan pedidos pendientes sin pagos confirmados. ¿Deseas continuar?'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx,false), child: const Text('Volver')),
        FilledButton(onPressed: () => Navigator.pop(ctx,true), child: const Text('Cancelar pedido')),
      ],
    ));
    if (acepta != true || !mounted || idCliente != id || trabajando) return;
    setState(() => trabajando = true);
    try {
      await operarCliente({'accion':'cliente_cancelar_pedido',
        'id_usuario':id, 'id_pedido':p['id_pedido']});
      await cargar();
      aviso('Pedido cancelado correctamente');
    } catch(e) {
      aviso(e.toString().replaceFirst('Bad state: ', ''));
    } finally {
      if (mounted) setState(() => trabajando = false);
    }
  }

  Future<void> abrirServicio(String vista, String titulo) async {
    final id = idCliente;
    if (id == null || trabajando) return;
    await Navigator.push<void>(context, MaterialPageRoute(builder: (_) =>
      ClienteServiciosScreen(idCliente:id, vista:vista, titulo:titulo)));
    if (mounted && idCliente == id) await cargar();
  }

  Widget pedidoTarjeta(Map<String,dynamic> p) => Card(
    child: Padding(padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        const CircleAvatar(backgroundColor: AppColors.goldSoft, child: Icon(Icons.receipt_long_outlined, color: AppColors.goldDark)),
        const SizedBox(width: 12),
        Expanded(child: Text('Pedido #'+p['id_pedido'].toString(), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900))),
        Text('S/ '+p['total'].toString(), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900)),
      ]),
      const Divider(height: 24),
      Wrap(spacing: 10, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
        Container(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6), decoration: BoxDecoration(color: AppColors.goldSoft, borderRadius: BorderRadius.circular(10)),
          child: Text(p['estado_pedido'].toString(), style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.goldDark))),
        Text(p['tipo_entrega'].toString(), style: const TextStyle(color: AppColors.muted)),
      ]),
      const SizedBox(height: 12),
      OutlinedButton.icon(onPressed: trabajando ? null : () => verMiPedido(p), icon: const Icon(Icons.receipt_long_outlined), label: const Text('Ver detalle del pedido')),
      if (p['estado_pedido'] == 'Pendiente')
        TextButton(onPressed: trabajando ? null : () => cancelarMiPedido(p), child: const Text('Cancelar pedido')),
    ])),
  );

  Widget repuesto(Map<String,dynamic> p) {
    final id = int.tryParse(p['id_producto'].toString()) ?? 0;
    final qty = carrito[id] ?? 0;
    final disponible = stock(p);
    final reducirMovimiento = MediaQuery.of(context).disableAnimations;
    return Card(
      key: ValueKey('repuesto-$id'),
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(22),
        side: const BorderSide(color: AppColors.border),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
          Container(
            width: 108, height: 122,
            padding: const EdgeInsets.all(7),
            decoration: BoxDecoration(
              color: AppColors.background,
              borderRadius: BorderRadius.circular(16),
            ),
            child: foto(p['imagen_url']?.toString() ?? ''),
          ),
          const SizedBox(width: 12),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(p['nombre_producto'].toString(),
                style: const TextStyle(color: AppColors.ink,
                    fontWeight: FontWeight.w900, fontSize: 15)),
              const SizedBox(height: 4),
              Text(p['nombre_marca'].toString() + ' · ' +
                p['nombre_categoria'].toString(),
                style: const TextStyle(fontSize: 11, color: AppColors.muted)),
              const SizedBox(height: 6),
              Text('S/ ' + precio(p).toStringAsFixed(2),
                style: const TextStyle(fontSize: 22, color: AppColors.navy,
                    fontWeight: FontWeight.w900)),
              Text('Stock: $disponible',
                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700,
                    color: disponible > 0 ? AppColors.success : AppColors.danger)),
              Row(children: [
                IconButton(tooltip: 'Quitar', onPressed: !trabajando && qty > 0
                  ? () => cambiar(p, -1) : null,
                  icon: const Icon(Icons.remove_circle_outline)),
                AnimatedSwitcher(
                  duration: Duration(milliseconds: reducirMovimiento ? 0 : 180),
                  child: Text(qty.toString(), key: ValueKey(qty),
                    style: const TextStyle(fontWeight: FontWeight.w900,
                        color: AppColors.ink)),
                ),
                IconButton(tooltip: 'Agregar', onPressed: !trabajando && qty < disponible
                  ? () => cambiar(p, 1) : null,
                  color: AppColors.goldDark,
                  icon: const Icon(Icons.add_circle_rounded)),
              ]),
            ])),
        ]),
      ),
    );
  }

  Future<void> editarMiPerfil() async {
    final id = idCliente;
    if (id == null || trabajando) return;
    final campos = [for (final k in ['nombres', 'apellidos', 'telefono']) TextEditingController(text: perfil[k]?.toString() ?? '')];
    final form = GlobalKey<FormState>();
    final resultado = await showDialog<List<String>>(context: context, builder: (ctx) => AlertDialog(
      title: const Text('Editar mis datos'),
      content: Form(key: form, child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
        for (var i = 0; i < campos.length; i++) Padding(padding: const EdgeInsets.only(bottom: 12), child: TextFormField(
          controller: campos[i],
          keyboardType: i == 2 ? TextInputType.phone : TextInputType.name,
          maxLength: i == 2 ? 30 : 100,
          decoration: InputDecoration(labelText: ['Nombres', 'Apellidos', 'Teléfono'][i], counterText: ''),
          validator: (v) => i == 0 && (v ?? '').trim().isEmpty ? 'Ingresa tus nombres' : null,
        )),
      ]))),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
        FilledButton(onPressed: () {
          if (form.currentState!.validate()) Navigator.pop(ctx, campos.map((c) => c.text).toList());
        }, child: const Text('Guardar cambios')),
      ],
    ));
    for (final c in campos) { c.dispose(); }
    if (resultado == null || !mounted) return;
    setState(() => trabajando = true);
    try {
      await AdminOfflineRepository.actualizarPerfilComprador(id, nombres: resultado[0], apellidos: resultado[1], telefono: resultado[2]);
      final actualizado = await AdminOfflineRepository.perfilComprador(id);
      if (mounted) setState(() => perfil = actualizado);
      aviso('Tus datos se guardaron correctamente');
    } catch (e) {
      aviso(e.toString().replaceFirst('Bad state: ', ''));
    } finally {
      if (mounted) setState(() => trabajando = false);
    }
  }

  Future<void> cambiarMiClave() async {
    final id = idCliente;
    if (id == null || trabajando) return;
    final cambio = await Navigator.push<List<String>>(context,
      MaterialPageRoute(builder: (_) => const _CambiarClaveCliente()));
    if (cambio == null || !mounted || idCliente != id) return;
    setState(() => trabajando = true);
    try {
      await AdminOfflineRepository.cambiarClaveComprador(id, actual: cambio[0], nueva: cambio[1]);
      aviso('Contraseña actualizada correctamente');
    } catch (e) {
      aviso(e.toString().replaceFirst('Bad state: ', ''));
    } finally {
      if (mounted) setState(() => trabajando = false);
    }
  }

  Future<void> guardarPreferencia(bool valor) async {
    final id = idCliente;
    if (id == null || trabajando) return;
    setState(() => trabajando = true);
    try {
      await OfflineDatabase.guardar('preferencias-cliente:$id', 'ajustes', {'reducir_animaciones': valor});
      if (mounted) setState(() => reducirAnimaciones = valor);
    } catch (_) {
      aviso('No se pudo guardar la preferencia');
    } finally {
      if (mounted) setState(() => trabajando = false);
    }
  }

  Widget opcionCuenta(IconData icono, String titulo, String detalle, VoidCallback? accion) => Card(
    child: ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      leading: CircleAvatar(backgroundColor: AppColors.goldSoft, foregroundColor: AppColors.goldDark, child: Icon(icono)),
      title: Text(titulo, style: const TextStyle(color: AppColors.ink, fontWeight: FontWeight.w800)),
      subtitle: Text(detalle),
      trailing: const Icon(Icons.chevron_right_rounded),
      onTap: accion,
    ),
  );

  void ayudaCompra() {
    showDialog<void>(context: context, builder: (ctx) => AlertDialog(
      title: const Text('Ayuda con tus compras'),
      content: const SingleChildScrollView(child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        Text('1. Busca el repuesto y agrégalo al carrito.'),
        SizedBox(height: 12),
        Text('2. Revisa las cantidades y elige recojo en tienda o delivery.'),
        SizedBox(height: 12),
        Text('3. Confirma tu pedido. La tienda verifica el pago.'),
        SizedBox(height: 12),
        Text('4. Consulta el estado en Mis pedidos.'),
      ])),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Entendido'))],
    ));
  }

  void informacionTienda() {
    showDialog<void>(context: context, builder: (ctx) => AlertDialog(
      title: Text(datosTienda['nombre_comercial']?.toString() ?? 'Dorada Motors'),
      content: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        Center(child:IdentidadTienda(config:datosTienda,size:100)),
        const Text('Repuestos para motos y motokar'),
        for (final k in ['telefono', 'direccion'])
          if ((datosTienda[k]?.toString() ?? '').trim().isNotEmpty)
            Padding(padding: const EdgeInsets.only(top: 12), child: Text((k == 'telefono' ? 'Teléfono: ' : 'Dirección: ') + datosTienda[k].toString())),
        if (['telefono', 'direccion'].every((k) => (datosTienda[k]?.toString() ?? '').trim().isEmpty))
          const Padding(padding: EdgeInsets.only(top: 12), child: Text('La tienda aún no ha registrado sus datos de contacto.')),
      ]),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cerrar'))],
    ));
  }

  List<Widget> cuenta() => [
    MetalSurface(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const CircleAvatar(radius: 26, backgroundColor: AppColors.gold, foregroundColor: AppColors.navy, child: Icon(Icons.person_rounded, size: 30)),
      const SizedBox(height: 14),
      Text([perfil['nombres'], perfil['apellidos']].where((v) => v != null).join(' ').trim(), style: const TextStyle(color: Colors.white, fontSize: 23, fontWeight: FontWeight.w900)),
      const SizedBox(height: 4),
      Text(perfil['correo']?.toString() ?? '', style: const TextStyle(color: Colors.white70)),
    ])),
    const SizedBox(height: 20),
    const Text('Mi cuenta', style: TextStyle(color: AppColors.ink, fontSize: 20, fontWeight: FontWeight.w900)),
    const SizedBox(height: 10),
    opcionCuenta(Icons.person_outline, 'Mis datos', 'Edita tu nombre y teléfono', trabajando ? null : editarMiPerfil),
    opcionCuenta(Icons.lock_outline_rounded, 'Cambiar contraseña', 'Protege el acceso a tu cuenta', trabajando ? null : cambiarMiClave),
    opcionCuenta(Icons.location_on_outlined, 'Mis direcciones', 'Gestiona tus lugares de entrega', trabajando ? null : () => abrirServicio('direcciones','Mis direcciones')),
    opcionCuenta(Icons.description_outlined, 'Mis comprobantes', 'Consulta documentos de tus pedidos', trabajando ? null : () => abrirServicio('mis_comprobantes','Mis comprobantes')),
    opcionCuenta(Icons.favorite_border_rounded, 'Mis favoritos', '${favoritos.length} repuestos guardados', () { limpiarFiltros(); setState(() { soloFavoritos = true; tab = 0; }); }),
    opcionCuenta(Icons.receipt_long_outlined, 'Mis pedidos', 'Consulta tus compras y estados', () => setState(() => tab = 2)),
    Card(child:ListTile(leading:const Icon(Icons.workspace_premium_outlined),title:const Text('Mis compras completadas'),subtitle:Text('${pedidos.where((p)=>p['estado_pedido']=='Completado').length} compras completadas'),onTap:()=>setState(()=>tab=2))),
    const SizedBox(height: 14),
    const Text('Configuración', style: TextStyle(color: AppColors.ink, fontSize: 20, fontWeight: FontWeight.w900)),
    const SizedBox(height: 10),
    Card(child: SwitchListTile(
      secondary: const Icon(Icons.motion_photos_off_outlined),
      title: const Text('Reducir animaciones', style: TextStyle(fontWeight: FontWeight.w800)),
      subtitle: const Text('Ajusta los efectos visuales de la tienda'),
      value: reducirAnimaciones,
      onChanged: trabajando ? null : guardarPreferencia,
    )),
    const SizedBox(height: 14),
    const Text('Ayuda e información', style: TextStyle(color: AppColors.ink, fontSize: 20, fontWeight: FontWeight.w900)),
    const SizedBox(height: 10),
    opcionCuenta(Icons.support_agent_outlined, 'Atención al cliente', 'Envía consultas y revisa respuestas', trabajando ? null : () => abrirServicio('mis_consultas','Atención al cliente')),
    opcionCuenta(Icons.help_outline_rounded, 'Cómo comprar', 'Guía de pedidos y entregas', ayudaCompra),
    opcionCuenta(Icons.storefront_outlined, 'Información de la tienda', 'Datos de contacto registrados', informacionTienda),
    opcionCuenta(Icons.logout_rounded, 'Cerrar sesión', 'Salir de tu cuenta', trabajando ? null : salir),
  ];

  Widget _tituloSeccion(String titulo, String detalle, IconData icono) =>
      Container(
        margin: const EdgeInsets.only(bottom: 16),
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: [AppColors.navy, AppColors.navySoft],
            begin: Alignment.topLeft, end: Alignment.bottomRight),
          borderRadius: BorderRadius.circular(22),
        ),
        child: Row(children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.gold.withValues(alpha: .15),
              borderRadius: BorderRadius.circular(15)),
            child: Icon(icono, color: AppColors.gold, size: 26)),
          const SizedBox(width: 13),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(titulo, style: const TextStyle(color: Colors.white,
                fontSize: 20, fontWeight: FontWeight.w900)),
              const SizedBox(height: 5),
              Text(detalle, style: const TextStyle(color: Colors.white70,
                fontSize: 12, height: 1.4)),
            ])),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    if (idCliente == null) {
      return Scaffold(
        appBar:AppBar(title:Text(nuevo ? 'Crear cuenta' : 'Iniciar sesión')),
        body:Center(child:SingleChildScrollView(
          padding:const EdgeInsets.all(20),
          child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:430),
            child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,
              children:[
                Center(child: Container(
                  width: 78, height: 78,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFF0E5),
                    borderRadius: BorderRadius.circular(24),
                  ),
                  child: Icon(
                    nuevo ? Icons.person_add_alt_1_rounded
                        : Icons.account_circle_outlined,
                    size: 42, color: const Color(0xFFC94E17),
                  ),
                )),
                const SizedBox(height:18),
                Text(nuevo ? 'Crea tu cuenta' : 'Bienvenido de nuevo',
                  textAlign:TextAlign.center,
                  style:const TextStyle(fontSize:26,
                    color:Color(0xFF172033),fontWeight:FontWeight.w900)),
                const SizedBox(height:8),
                Text(nuevo
                    ? 'Completa tus datos para registrarte en Dorada Motors.'
                    : 'Ingresa tus datos para consultar productos y pedidos.',
                  textAlign:TextAlign.center,
                  style:const TextStyle(
                    fontSize:14,color:Color(0xFF667085),height:1.45)),
                const SizedBox(height:22),
                if (nuevo)...[
                  TextField(controller:nombre,
                    decoration:const InputDecoration(labelText:'Nombres')),
                  const SizedBox(height:12),
                  TextField(controller:apellido,
                    decoration:const InputDecoration(labelText:'Apellidos')),
                  const SizedBox(height:12),
                  TextField(controller:telefono,
                    keyboardType:TextInputType.phone,
                    decoration:const InputDecoration(labelText:'Teléfono')),
                ],
                if (nuevo) const SizedBox(height:12),
                TextField(controller:correo,
                  keyboardType:TextInputType.emailAddress,
                  decoration:const InputDecoration(labelText:'Correo')),
                const SizedBox(height:12),
                TextField(controller:clave,obscureText:true,
                  decoration:const InputDecoration(
                    labelText:'Contraseña (mínimo 8 caracteres)')),
                const SizedBox(height:18),
                FilledButton.icon(onPressed:trabajando?null:autenticar,
                  icon:const Icon(Icons.login),
                  label:Text(trabajando?'Guardando...':
                    nuevo?'Crear cuenta':'Iniciar sesión')),
                if (!nuevo) ...[
                  const SizedBox(height:14),
                  TextButton(
                    onPressed: trabajando ? null : () =>
                      setState(() => nuevo = true),
                    child:const Text('¿No tienes cuenta? Crear cuenta'),
                  ),
                ],
              ])))));
    }
    final media = MediaQuery.of(context);
    return ProtegerSalidaSesion(
      onSalir: salir,
      child: MediaQuery(data: media.copyWith(disableAnimations: media.disableAnimations || reducirAnimaciones), child: Builder(builder: (context) => Scaffold(
      appBar:AppBar(title:Text(tab == 3 ? 'Mi cuenta' : (datosTienda['nombre_comercial']??'Dorada Motors').toString(),maxLines:1,overflow:TextOverflow.ellipsis),
        actions:[
          IconButton(tooltip:'Notificaciones',onPressed:trabajando ? null : () => abrirServicio('mis_avisos','Notificaciones'), icon:const Icon(Icons.notifications_none_rounded)),
          if (!ApiService.requiereConfigurarServidorEnAndroid)
            IconButton(tooltip:'Actualizar pedidos',
            onPressed:sincronizando?null:sincronizarAhora,
            icon:Icon(sincronizando
                ? Icons.sync_problem_outlined
                : Icons.cloud_upload_outlined)),
          IconButton(tooltip:'Actualizar',onPressed:cargar,
            icon:const Icon(Icons.refresh)),
          IconButton(tooltip:'Cerrar sesión',onPressed:trabajando ? null : salir,
            icon:const Icon(Icons.logout)),
        ]),
      body:Column(children:[
        if (!ApiService.requiereConfigurarServidorEnAndroid &&
            (pendientesMysql > 0 || sincronizando))
          Container(
            width:double.infinity,
            margin:const EdgeInsets.fromLTRB(12,8,12,0),
            padding:const EdgeInsets.symmetric(
              horizontal:14,vertical:10),
            decoration:BoxDecoration(
              color:const Color(0xFFFFF0E5),
              borderRadius:BorderRadius.circular(12)),
            child:Row(children:[
              const Icon(Icons.receipt_long_outlined,
                color:Color(0xFFC94E17),size:19),
              const SizedBox(width:10),
              Expanded(child:Text(sincronizando
                ? 'Actualizando tus pedidos...'
                : 'Pedidos por enviar: $pendientesMysql',
                style:const TextStyle(fontSize:12,
                  fontWeight:FontWeight.w700))),
            ]),
          ),
        Expanded(child: AnimatedSwitcher(
          duration: Duration(milliseconds: MediaQuery.of(context).disableAnimations ? 0 : 300),
          transitionBuilder: (child, animation) => FadeTransition(
            opacity: animation,
            child: SlideTransition(position: animation.drive(Tween(
              begin: const Offset(0, .025), end: Offset.zero)), child: child)),
          child: ListView(key: ValueKey(tab), padding: const EdgeInsets.all(14),
          children:switch(tab) {
            0 => [
              RevealOnMount(child: portadaTienda()),
              TextField(controller:buscar,
                decoration:InputDecoration(
                  labelText:'Buscar por nombre, marca o categoría',prefixIcon:const Icon(Icons.search), suffixIcon: buscar.text.isEmpty ? null : IconButton(onPressed: () => setState(() => buscar.clear()), tooltip: 'Borrar búsqueda', icon: const Icon(Icons.close))),
                onChanged:(_)=>setState((){})),
              const SizedBox(height:14),
              const Text('Marcas', style: TextStyle(fontWeight: FontWeight.w800)),
              const SizedBox(height:6),
              SingleChildScrollView(scrollDirection: Axis.horizontal, child: Row(children: [
                for (final marca in ['', ...productos.map((p) => p['nombre_marca']?.toString() ?? '').where((m) => m.isNotEmpty).toSet()])
                  Padding(padding: const EdgeInsets.only(right: 8), child: ChoiceChip(
                    label: Text(marca.isEmpty ? 'Todas las marcas' : marca),
                    selected: marcaFiltro == marca,
                    onSelected: (_) => setState(() => marcaFiltro = marca),
                  )),
              ])),
              const SizedBox(height: 8),
              const Text('Categorías', style: TextStyle(fontWeight: FontWeight.w800)),
              const SizedBox(height:6),
              SingleChildScrollView(scrollDirection: Axis.horizontal, child: Row(children: [
                for (final categoria in ['', ...productos.map((p) => p['nombre_categoria']?.toString() ?? '').where((c) => c.isNotEmpty).toSet()])
                  Padding(padding: const EdgeInsets.only(right: 8), child: ChoiceChip(
                    label: Text(categoria.isEmpty ? 'Categorías' : categoria),
                    selected: categoriaFiltro == categoria,
                    onSelected: (_) => setState(() => categoriaFiltro = categoria),
                  )),
              ])),
              const SizedBox(height:12),
              Wrap(spacing: 8, runSpacing: 6, children: [
                FilterChip(label: const Text('Favoritos'), avatar: const Icon(Icons.favorite_border, size: 17), selected: soloFavoritos, onSelected: (v) => setState(() => soloFavoritos = v)),
                FilterChip(label: const Text('Con stock'), selected: soloDisponibles, onSelected: (v) => setState(() => soloDisponibles = v)),
                FilterChip(label: const Text('Ofertas'), selected: soloOfertas,onSelected:(v)=>setState(()=>soloOfertas=v)),
              ]),
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(initialValue: ordenCatalogo, key: ValueKey(ordenCatalogo), isExpanded: true,
                decoration: const InputDecoration(labelText: 'Ordenar productos', prefixIcon: Icon(Icons.sort_rounded)),
                items: [for (final valor in ['Recomendados', 'Menor precio', 'Mayor precio', 'Nombre A-Z']) DropdownMenuItem(value: valor, child: Text(valor))],
                onChanged: (v) { if (v != null) setState(() => ordenCatalogo = v); }),
              const SizedBox(height:18),
              Row(children: [
                const Expanded(child: Text('Explora el catálogo', style: TextStyle(fontSize: 21, fontWeight: FontWeight.w900))),
                Text('${filtrados.length} productos', style: const TextStyle(color: AppColors.muted, fontSize: 12)),
              ]),
              const SizedBox(height:12),
              LayoutBuilder(builder: (context, constraints) => GridView.count(
                shrinkWrap: true, physics: const NeverScrollableScrollPhysics(),
                crossAxisCount: constraints.maxWidth >= 850 ? 4 : constraints.maxWidth >= 560 ? 3 : constraints.maxWidth >= 310 ? 2 : 1,
                mainAxisSpacing: 14, crossAxisSpacing: 12, mainAxisExtent: MediaQuery.textScalerOf(context).scale(1) > 1.2 ? 380 : 330,
                children: [for (final p in filtrados) tarjetaCatalogo(p)],
              )),
              if (filtrados.isEmpty) estadoVacio(Icons.search_off_rounded, 'Sin resultados', 'Prueba otro nombre, marca o categoría.'),
              if (buscar.text.isNotEmpty || marcaFiltro.isNotEmpty || categoriaFiltro.isNotEmpty || soloFavoritos || soloDisponibles || soloOfertas || ordenCatalogo != 'Recomendados') TextButton.icon(onPressed: limpiarFiltros, icon: const Icon(Icons.filter_alt_off_outlined), label: const Text('Limpiar filtros')),
            ],
            1 => [
              _tituloSeccion('Carrito', 'Revisa tus productos antes de realizar el pedido.',
                Icons.shopping_cart_outlined),
              for (final p in productos.where((p)=>
                carrito.containsKey(int.tryParse(p['id_producto'].toString()) ?? 0)))
                repuesto(p),
              for (final id in articulosRetirados) Card(child: ListTile(
                leading: const Icon(Icons.inventory_2_outlined, color: AppColors.danger),
                title: const Text('Producto ya no disponible'),
                subtitle: Text('${carrito[id]} unidades en el carrito'),
                trailing: IconButton(tooltip: 'Retirar producto', onPressed: trabajando ? null : () {
                  final nuevos = Map<int,int>.from(carrito)..remove(id);
                  guardarCarrito(nuevos);
                }, icon: const Icon(Icons.delete_outline_rounded)),
              )),
              if (carrito.isNotEmpty && !carritoValido)
                const Padding(padding: EdgeInsets.only(bottom: 12), child: Text('Algunos productos ya no tienen suficiente stock. Retíralos o reduce las cantidades para continuar.', style: TextStyle(color: AppColors.danger, fontWeight: FontWeight.w700))),
              if (carrito.isEmpty) estadoVacio(Icons.shopping_bag_outlined, 'Tu carrito está vacío', 'Encuentra los repuestos que necesitas.', comprar: true)
              else Card(child: Padding(padding: const EdgeInsets.all(20), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                const Text('Resumen del pedido', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
                const SizedBox(height: 12),
                Text('${carrito.values.fold<int>(0, (a,b) => a+b)} unidades', style: const TextStyle(color: AppColors.muted)),
                const Divider(height: 24),
                Row(children: [
                  const Expanded(child: Text('Total', style: TextStyle(fontWeight: FontWeight.w800))),
                  Text('S/ '+total.toStringAsFixed(2), style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w900)),
                ]),
                const SizedBox(height: 16),
                FilledButton.icon(onPressed: trabajando || !carritoValido ? null : confirmarCompra, icon: const Icon(Icons.arrow_forward_rounded), label: const Text('Realizar pedido')),
                const SizedBox(height: 10),
                const Text('Los pagos se verifican antes de confirmar el pedido.', textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: AppColors.muted)),
              ]))),

            ],
            2 => [
              _tituloSeccion('Mis pedidos', 'Consulta tus compras y el estado de cada pedido.',
                Icons.receipt_long_outlined),
              if (!ApiService.requiereConfigurarServidorEnAndroid && pendientesMysql > 0)
                Text('Pedidos por enviar: $pendientesMysql',
                  style:const TextStyle(fontSize:13)),
              const SizedBox(height:6),
              OutlinedButton.icon(
                onPressed:cargar,
                icon:const Icon(Icons.refresh_rounded),
                label:const Text('Actualizar pedidos')),
              const SizedBox(height:10),
              for (final p in pedidos) pedidoTarjeta(p),
              if (pedidos.isEmpty) estadoVacio(Icons.receipt_long_outlined, 'Aún no hay pedidos', 'Tus compras aparecerán aquí.', comprar: true),
            ],
            _ => cuenta(),
          }))),
      ]),
      bottomNavigationBar:Column(mainAxisSize: MainAxisSize.min, children: [
        if (tab == 0 && carrito.isNotEmpty) Material(color: Colors.white, child: SafeArea(top: false, bottom: false, child: Padding(padding: const EdgeInsets.fromLTRB(14, 8, 14, 8), child: FilledButton.icon(onPressed: trabajando ? null : () => setState(() => tab = 1), icon: const Icon(Icons.shopping_bag_outlined), label: Text('Ver carrito · S/ '+total.toStringAsFixed(2)))))),
        NavigationBar(
        selectedIndex:tab,
        onDestinationSelected:(v)=>setState(()=>tab=v),
        destinations:[
          const NavigationDestination(icon:Icon(Icons.storefront_outlined),
            selectedIcon:Icon(Icons.storefront), label:'Productos'),
          NavigationDestination(icon:Badge(isLabelVisible: carrito.isNotEmpty, label: Text(carrito.values.fold<int>(0, (a,b) => a+b).toString()), child: const Icon(Icons.shopping_cart_outlined)),
            selectedIcon:Badge(isLabelVisible: carrito.isNotEmpty, label: Text(carrito.values.fold<int>(0, (a,b) => a+b).toString()), child: const Icon(Icons.shopping_cart)), label:'Carrito'),
          const NavigationDestination(icon:Icon(Icons.receipt_long_outlined),
            selectedIcon:Icon(Icons.receipt_long), label:'Pedidos'),
          const NavigationDestination(icon: Icon(Icons.person_outline_rounded), selectedIcon: Icon(Icons.person_rounded), label: 'Cuenta'),
        ]),
      ]),
      ))),
    );
  }
}

class _LocalCheckout extends StatefulWidget {
  final double total;
  final double costoDelivery;
  final List<Map<String,dynamic>> direcciones;
  final int unidades;
  const _LocalCheckout({required this.total, required this.costoDelivery, required this.unidades, required this.direcciones});
  @override
  State<_LocalCheckout> createState()=>_LocalCheckoutState();
}

class _LocalCheckoutState extends State<_LocalCheckout> {
  String entrega='Recojo en tienda', metodo='Efectivo';
  int direccionSeleccionada = 0;
  double get tarifaEntrega => entrega == 'Delivery' ? widget.costoDelivery : 0;
  double get totalFinal => widget.total + tarifaEntrega;
  final departamento=TextEditingController(text:'Ucayali');
  final provincia=TextEditingController(text:'Coronel Portillo');
  final distrito=TextEditingController(text:'Callería');
  final direccion=TextEditingController();
  final referencia=TextEditingController();
  @override
  void dispose() {
    for(final c in [departamento,provincia,distrito,direccion,referencia]) {
      c.dispose();
    }
    super.dispose();
  }
  void aceptar() {
    if(entrega=='Delivery' && direccionSeleccionada == 0 &&
      [departamento,provincia,distrito,direccion]
        .any((c)=>c.text.trim().isEmpty)) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content:Text('Completa la dirección de entrega')));
      return;
    }
    Navigator.pop(context,<String,dynamic>{
      'tipo_entrega':entrega,'metodo_pago':metodo,
      'id_direccion': entrega == 'Delivery' ? direccionSeleccionada : 0,
      'total_confirmado':totalFinal.toStringAsFixed(2),
      'departamento':departamento.text.trim(),
      'provincia':provincia.text.trim(),
      'distrito':distrito.text.trim(),
      'direccion_detalle':direccion.text.trim(),
      'referencia':referencia.text.trim(),
    });
  }
  @override
  Widget build(BuildContext context)=>Scaffold(
    appBar:AppBar(title:const Text('Confirmar pedido')),
    body:ListView(padding:const EdgeInsets.all(16),children:[
      Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          gradient: const LinearGradient(colors: [AppColors.navy, AppColors.navySoft]),
          borderRadius: BorderRadius.circular(24),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('RESUMEN DE COMPRA', style: TextStyle(color: AppColors.gold, fontSize: 11, letterSpacing: 1.5, fontWeight: FontWeight.w900)),
          const SizedBox(height: 12),
          Text('${widget.unidades} unidades', style: const TextStyle(color: Colors.white70)),
          const SizedBox(height: 6),
          Text('S/ '+widget.total.toStringAsFixed(2), style: const TextStyle(color: Colors.white, fontSize: 32, fontWeight: FontWeight.w900)),
          const SizedBox(height: 8),
          const Text('Subtotal de productos', style: TextStyle(color: Colors.white70, fontSize: 12)),
        ]),
      ),
      const SizedBox(height: 24),
      const Text('01  Entrega', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w900)),
      const SizedBox(height: 12),
      DropdownButtonFormField<String>(
        initialValue:entrega,
        decoration:const InputDecoration(labelText:'Entrega', prefixIcon: Icon(Icons.local_shipping_outlined)),
        items:const [
          DropdownMenuItem(value:'Recojo en tienda',child:Text('Recojo en tienda')),
          DropdownMenuItem(value:'Delivery',child:Text('Delivery')),
        ],onChanged:(v){if(v!=null)setState(()=>entrega=v);}),
      if (entrega=='Delivery')...[
        if (widget.direcciones.isNotEmpty)
          DropdownButtonFormField<int>(initialValue:direccionSeleccionada, isExpanded:true,
            decoration:const InputDecoration(labelText:'Dirección de entrega'),
            items:[
              const DropdownMenuItem(value:0,child:Text('Nueva dirección')),
              for(final d in widget.direcciones) DropdownMenuItem(
                value:int.parse(d['id_direccion'].toString()),
                child:Text(d['direccion_detalle'].toString(),overflow:TextOverflow.ellipsis)),
            ],onChanged:(v){if(v!=null)setState(()=>direccionSeleccionada=v);}),
        if (direccionSeleccionada == 0)
        for (final campo in [
          (departamento,'Departamento'),(provincia,'Provincia'),
          (distrito,'Distrito'),(direccion,'Dirección'),
          (referencia,'Referencia'),
        ]) Padding(padding:const EdgeInsets.only(top:10),
          child:TextField(controller:campo.$1,
            decoration:InputDecoration(labelText:campo.$2))),
      ],
      const SizedBox(height:24),
      const Text('02  Método de pago', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w900)),
      const SizedBox(height:12),
      DropdownButtonFormField<String>(
        initialValue:metodo,
        decoration:const InputDecoration(labelText:'Método de pago', prefixIcon: Icon(Icons.payments_outlined)),
        items:const [
          DropdownMenuItem(value:'Efectivo',child:Text('Efectivo')),
          DropdownMenuItem(value:'Yape',child:Text('Yape')),
          DropdownMenuItem(value:'Plin',child:Text('Plin')),
          DropdownMenuItem(value:'Transferencia',child:Text('Transferencia')),
        ],onChanged:(v){if(v!=null)setState(()=>metodo=v);}),
      const SizedBox(height:12),
      const Card(child: Padding(padding: EdgeInsets.all(16), child: Row(children: [
        Icon(Icons.info_outline, color: AppColors.goldDark), SizedBox(width: 12),
        Expanded(child: Text('El pago se verifica en la tienda. No se realiza ningún cobro automático.')),
      ]))),
      const SizedBox(height:12),
    ]),
    bottomNavigationBar: MediaQuery.viewInsetsOf(context).bottom > 0 ? null : SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
        decoration: const BoxDecoration(color: AppColors.surface, border: Border(top: BorderSide(color: AppColors.border))),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            const Expanded(child: Text('Subtotal de productos')),
            Text('S/ '+widget.total.toStringAsFixed(2)),
          ]),
          if (entrega == 'Delivery') Row(children: [
            const Expanded(child: Text('Delivery')),
            Text('S/ '+tarifaEntrega.toStringAsFixed(2)),
          ]),
          const SizedBox(height: 6),
          Row(children: [
            const Expanded(child: Text('Total a pagar', style: TextStyle(fontWeight: FontWeight.w900))),
            Text('S/ '+totalFinal.toStringAsFixed(2), style: const TextStyle(color: AppColors.ink, fontSize: 20, fontWeight: FontWeight.w900)),
          ]),
          const SizedBox(height: 8),
          FilledButton.icon(onPressed: aceptar,
            icon: const Icon(Icons.check_circle_outline),
            label: const Text('Confirmar pedido')),
        ]),
      ),
    ),
  );
}


class _CambiarClaveCliente extends StatefulWidget {
  const _CambiarClaveCliente();
  @override
  State<_CambiarClaveCliente> createState() => _CambiarClaveClienteState();
}

class _CambiarClaveClienteState extends State<_CambiarClaveCliente> {
  final form = GlobalKey<FormState>();
  final actual = TextEditingController();
  final nueva = TextEditingController();
  final confirmar = TextEditingController();
  final visibles = [false, false, false];

  @override
  void dispose() {
    actual.dispose();
    nueva.dispose();
    confirmar.dispose();
    super.dispose();
  }

  void guardar() {
    if (form.currentState!.validate()) {
      FocusScope.of(context).unfocus();
      Navigator.pop(context, [actual.text, nueva.text]);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Cambiar contraseña')),
    body: SafeArea(top: false, child: Form(key: form, child: ListView(
      padding: const EdgeInsets.all(18),
      children: [
        MetalSurface(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Icon(Icons.verified_user_outlined, color: AppColors.gold, size: 36),
          const SizedBox(height: 12),
          const Text('Seguridad de tu cuenta', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 23)),
          const SizedBox(height: 8),
          const Text('Usa una contraseña diferente de al menos 8 caracteres. Tus compras y datos se conservarán.', style: TextStyle(color: Colors.white70)),
        ])),
        const SizedBox(height: 22),
        for (var i = 0; i < 3; i++) Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: TextFormField(
            controller: [actual, nueva, confirmar][i],
            obscureText: !visibles[i], maxLength: 128,
            autocorrect: false, enableSuggestions: false,
            textInputAction: i == 2 ? TextInputAction.done : TextInputAction.next,
            decoration: InputDecoration(
              labelText: ['Contraseña actual', 'Nueva contraseña', 'Confirmar contraseña'][i],
              counterText: '',
              prefixIcon: const Icon(Icons.lock_outline),
              suffixIcon: IconButton(tooltip: visibles[i] ? 'Ocultar contraseña' : 'Mostrar contraseña',
                onPressed: () => setState(() => visibles[i] = !visibles[i]),
                icon: Icon(visibles[i] ? Icons.visibility_off_outlined : Icons.visibility_outlined)),
            ),
            validator: (v) {
              if ((v ?? '').trim().isEmpty) return 'Completa este campo';
              if (i == 1 && v!.length < 8) return 'Mínimo 8 caracteres';
              if (i == 1 && v == actual.text) return 'Usa una contraseña diferente';
              if (i == 2 && v != nueva.text) return 'Las contraseñas no coinciden';
              return null;
            },
            onFieldSubmitted: i == 2 ? (_) => guardar() : null,
          ),
        ),
        const SizedBox(height: 8),
        FilledButton.icon(onPressed: guardar, icon: const Icon(Icons.check_circle_outline), label: const Text('Actualizar contraseña')),
        const SizedBox(height: 12),
      ],
    ))),
  );
}
