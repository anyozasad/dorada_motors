import 'package:flutter/material.dart';

/// Confirmar antes de modificar cualquier sesión, sea cliente o personal.
Future<bool> confirmarCierreSesion(BuildContext context) async {
  final respuesta = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('Cerrar sesión'),
      content: const Text('¿Estás seguro de cerrar sesión?'),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext, false),
          child: const Text('No'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(dialogContext, true),
          child: const Text('Sí, cerrar'),
        ),
      ],
    ),
  );
  return respuesta == true;
}
