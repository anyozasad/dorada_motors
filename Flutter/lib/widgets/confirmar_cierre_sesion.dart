import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// Confirmar antes de modificar cualquier sesión, sea cliente o personal.
Future<bool> confirmarCierreSesion(BuildContext context) async {
  final respuesta = await showDialog<bool>(
    context: context,
    barrierColor: AppColors.navy.withValues(alpha: .56),
    builder: (dialogContext) => Dialog(
      backgroundColor: AppColors.surface,
      surfaceTintColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 22, vertical: 24),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(28),
      ),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 380),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(22, 28, 22, 22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 76,
                  height: 76,
                  decoration: BoxDecoration(
                    color: AppColors.goldSoft,
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(
                      color: AppColors.gold.withValues(alpha: .12),
                    ),
                  ),
                  child: const Icon(
                    Icons.logout_rounded,
                    color: AppColors.goldDark,
                    size: 35,
                  ),
                ),
              ),
              const SizedBox(height: 20),
              const Text(
                'Cerrar sesión',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: AppColors.ink,
                  fontSize: 23,
                  fontWeight: FontWeight.w900,
                  height: 1.2,
                ),
              ),
              const SizedBox(height: 10),
              const Text(
                '¿Estás seguro de cerrar sesión?',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: AppColors.ink,
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 6),
              const Text(
                'Puedes volver a ingresar cuando lo necesites.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: AppColors.muted,
                  fontSize: 13,
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 26),
              LayoutBuilder(
                builder: (context, constraints) {
                  final cancelar = OutlinedButton(
                    onPressed: () => Navigator.pop(dialogContext, false),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.ink,
                      side: const BorderSide(color: AppColors.border),
                      minimumSize: const Size(0, 52),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 14,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(15),
                      ),
                    ),
                    child: const Text('No',
                      style: TextStyle(fontWeight: FontWeight.w700)),
                  );
                  final cerrar = FilledButton(
                    onPressed: () => Navigator.pop(dialogContext, true),
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.navy,
                      foregroundColor: Colors.white,
                      minimumSize: const Size(0, 52),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 14,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(15),
                      ),
                    ),
                    child: const Text('Sí, cerrar',
                      style: TextStyle(fontWeight: FontWeight.w800)),
                  );
                  final escala = MediaQuery.textScalerOf(context).scale(14);
                  if (constraints.maxWidth < 240 || escala > 19) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        cerrar,
                        const SizedBox(height: 10),
                        cancelar,
                      ],
                    );
                  }
                  return Row(
                    children: [
                      Expanded(child: cancelar),
                      const SizedBox(width: 12),
                      Expanded(child: cerrar),
                    ],
                  );
                },
              ),
            ],
          ),
        ),
      ),
    ),
  );
  return respuesta == true;
}

/// Intercepta el botón Atrás físico, el gesto Android y el botón de regreso
/// que llama a maybePop. Solo salir() puede cerrar la ruta tras confirmar.
/// Las páginas secundarias siguen manejando su propia navegación.
class ProtegerSalidaSesion extends StatelessWidget {
  final VoidCallback onSalir;
  final Widget child;

  const ProtegerSalidaSesion({
    super.key,
    required this.onSalir,
    required this.child,
  });

  @override
  Widget build(BuildContext context) => PopScope<Object?>(
    canPop: false,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) onSalir();
    },
    child: child,
  );
}
