import 'package:dorada_motors/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final inset in [24.0, 48.0]) {
    testWidgets('Android navigation inset $inset keeps route and modal actions visible', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 720);
      tester.view.padding = FakeViewPadding(top: 24, bottom: inset);
      tester.view.viewPadding = FakeViewPadding(top: 24, bottom: inset);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPadding);
      addTearDown(tester.view.resetViewPadding);
      var confirmed = false;
      await tester.pumpWidget(MaterialApp(
        builder: (context, child) => AppSystemInsets(child: child!),
        home: Scaffold(
          appBar: AppBar(title: const Text('Tienda')),
          bottomNavigationBar: Builder(builder: (context) => FilledButton(
            onPressed: () => showModalBottomSheet<void>(
              context: context,
              isScrollControlled: true,
              builder: (context) => Column(mainAxisSize: MainAxisSize.min, children: [
                const Text('Detalle'),
                FilledButton(onPressed: () {
                  confirmed = true;
                  Navigator.pop(context);
                }, child: const Text('Confirmar')),
              ]),
            ),
            child: const Text('Ver carrito'),
          )),
        ),
      ));
      await tester.pumpAndSettle();
      expect(tester.getBottomRight(find.text('Ver carrito')).dy, lessThanOrEqualTo(720 - inset));
      await tester.tap(find.text('Ver carrito'));
      await tester.pumpAndSettle();
      final button = find.widgetWithText(FilledButton, 'Confirmar');
      expect(tester.getBottomRight(button).dy, lessThanOrEqualTo(720 - inset));
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(confirmed, isTrue);
      expect(tester.takeException(), isNull);
    });
  }
}
