import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mise/ui/kit.dart';

void main() {
  Future<void> open(WidgetTester tester, {bool list = false, bool bouncing = false}) async {
    tester.view.physicalSize = const Size(1080, 2392);
    tester.view.devicePixelRatio = 2.625;
    await tester.pumpWidget(MaterialApp(
      scrollBehavior: bouncing ? const _Bouncy() : null,
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () => showMiseSheet(context, top: 300, (ctx) => list
                  ? ListView(children: [for (var i = 0; i < 40; i++) SizedBox(height: 50, child: Text('row $i'))])
                  : const Center(child: Text('sheet body'))),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  testWidgets('a long drag down closes the sheet', (tester) async {
    await open(tester);
    expect(find.text('sheet body'), findsOneWidget);
    await tester.drag(find.text('sheet body'), const Offset(0, 320));
    await tester.pumpAndSettle();
    expect(find.text('sheet body'), findsNothing);
  });

  testWidgets('a short drag springs back', (tester) async {
    await open(tester);
    await tester.drag(find.text('sheet body'), const Offset(0, 40));
    await tester.pumpAndSettle();
    expect(find.text('sheet body'), findsOneWidget);
  });

  testWidgets('pulling a list down past its top closes the sheet', (tester) async {
    await open(tester, list: true);
    expect(find.text('row 0'), findsOneWidget);
    await tester.drag(find.text('row 2'), const Offset(0, 400));
    await tester.pumpAndSettle();
    expect(find.text('row 0'), findsNothing);
  });

  testWidgets('with Mise\'s bouncing scroll too', (tester) async {
    await open(tester, list: true, bouncing: true);
    await tester.drag(find.text('row 2'), const Offset(0, 400));
    await tester.pumpAndSettle();
    expect(find.text('row 0'), findsNothing);
  });

  testWidgets('scrolling a list inside does not close it', (tester) async {
    await open(tester, list: true);
    await tester.drag(find.text('row 5'), const Offset(0, -300));
    await tester.pumpAndSettle();
    expect(find.text('row 0'), findsNothing); // scrolled
    expect(find.text('row 8'), findsOneWidget); // and still open
  });
}

class _Bouncy extends MaterialScrollBehavior {
  const _Bouncy();
  @override
  ScrollPhysics getScrollPhysics(BuildContext context) => const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics());
}
