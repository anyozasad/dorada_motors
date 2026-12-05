import 'dart:convert';
import 'package:flutter/material.dart';

class IdentidadTienda extends StatelessWidget {
  final Map<String,dynamic> config;
  final double size;
  const IdentidadTienda({super.key,required this.config,this.size=40});
  @override
  Widget build(BuildContext context){
    final logo=config['logo_base64']?.toString()??'';
    if(logo.isEmpty){return Image.asset('assets/imagenes/logo_adn_imports.png',width:size,height:size,fit:BoxFit.contain,
      errorBuilder:(_,_,_)=>Icon(Icons.storefront,size:size));}
    try{
      return Image.memory(base64Decode(logo),width:size,height:size,fit:BoxFit.contain,
        errorBuilder:(_,_,_)=>Icon(Icons.storefront,size:size));
    }catch(_){return Icon(Icons.storefront,size:size);}
  }
}
