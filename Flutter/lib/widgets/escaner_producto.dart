import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

class EscanerProducto extends StatefulWidget {
  const EscanerProducto({super.key});
  static bool get disponible => !kIsWeb && defaultTargetPlatform==TargetPlatform.android;
  static Future<String?> abrir(BuildContext context)=>Navigator.of(context).push<String>(
    MaterialPageRoute(builder:(_)=>const EscanerProducto()));
  @override
  State<EscanerProducto> createState()=>_EscanerProductoState();
}
class _EscanerProductoState extends State<EscanerProducto>{
  bool _leido=false;
  @override
  Widget build(BuildContext context)=>Scaffold(
    appBar:AppBar(title:const Text('Escanear código de barras')),
    body:Column(children:[
      Expanded(child:MobileScanner(
        onDetect:(captura){
          if(_leido||!mounted)return;
          for(final b in captura.barcodes){
            final codigo=b.rawValue?.trim()??'';
            if(codigo.isNotEmpty&&codigo.length<=64){
              _leido=true;
              Navigator.of(context).pop(codigo);
              return;
            }
          }
        },
        errorBuilder:(context,error)=>Center(child:Padding(padding:const EdgeInsets.all(24),
          child:Column(mainAxisSize:MainAxisSize.min,children:[
            const Text('No se pudo acceder a la cámara. Revisa el permiso o ingresa el código manualmente.',textAlign:TextAlign.center),
            TextButton(onPressed:()=>Navigator.of(context).pop(),child:const Text('Volver')),
          ]))),
      )),
      const Padding(padding:EdgeInsets.all(20),child:Text('Enfoca el código del producto. La lectura se procesa en el dispositivo.',textAlign:TextAlign.center)),
    ]),
  );
}
