import 'package:dorada_motors/widgets/ui_motion.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('La superficie metálica no bloquea los botones', (tester) async {
    var pulsaciones = 0;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: Center(child: SizedBox(width: 280, child: MetalSurface(
        child: FilledButton(onPressed: () => pulsaciones++, child: const Text('Abrir')),
      )))),
    ));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.tap(find.text('Abrir'));
    await tester.pumpAndSettle();
    expect(pulsaciones, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('La superficie y la entrada respetan movimiento reducido', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: true),
        child: Scaffold(body: Center(child: MetalSurface(
          child: RevealOnMount(child: Text('Dorada Motors')),
        ))),
      ),
    ));
    expect(find.text('Dorada Motors'), findsOneWidget);
    expect(find.byType(TweenAnimationBuilder<double>), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
