import 'dart:convert';
import 'package:elder_care/features/records/presentation/widgets/lab_result_editor.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'live_lab_report_test.dart' as fixtures;

Future<void> tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> openEditor(
  WidgetTester tester,
  Map<String, dynamic> source,
  void Function(Map<String, dynamic>?) received, {
  bool keyboard = false,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(keyboard ? 1.4 : 1),
          viewInsets: keyboard
              ? const EdgeInsets.only(bottom: 220)
              : EdgeInsets.zero,
        ),
        child: child!,
      ),
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: ElevatedButton(
              onPressed: () async => received(
                await showModalBottomSheet<Map<String, dynamic>>(
                  context: context,
                  useSafeArea: true,
                  isScrollControlled: true,
                  builder: (_) => LabResultEditor(result: source),
                ),
              ),
              child: const Text('Edit'),
            ),
          ),
        ),
      ),
    ),
  );
  await tap(tester, find.text('Edit'));
}

Map<String, dynamic> sourceResult() =>
    fixtures.reportJson()['parameters'][0] as Map<String, dynamic>;

void main() {
  testWidgets(
    'Save returns an isolated draft and preserves source information',
    (tester) async {
      final source = sourceResult();
      final before = jsonEncode(source);
      Map<String, dynamic>? saved;
      await openEditor(tester, source, (result) => saved = result);
      expect(find.text('Cholesterol'), findsOneWidget);
      expect(find.text('AI confidence estimate'), findsNothing);
      await tester.enterText(
        find.byKey(const ValueKey('result/value_numeric')),
        '165',
      );
      await tap(tester, find.text('Save changes'));
      expect(saved!['value_numeric'], '165');
      expect(jsonEncode(source), before);
      expect(saved!['reference_ranges'], source['reference_ranges']);
      expect(saved!['components'], source['components']);
      expect(find.text('Edit test result'), findsNothing);
    },
  );

  for (final dismiss in ['Cancel', 'Close', 'Back']) {
    testWidgets('$dismiss discards all edits', (tester) async {
      final source = sourceResult();
      final before = jsonEncode(source);
      var finished = false;
      Map<String, dynamic>? returned;
      await openEditor(tester, source, (result) {
        finished = true;
        returned = result;
      });
      await tester.enterText(
        find.byKey(const ValueKey('result/value_numeric')),
        '999',
      );
      if (dismiss == 'Cancel') {
        await tap(tester, find.text('Cancel'));
      } else if (dismiss == 'Close') {
        await tap(tester, find.byTooltip('Cancel editing'));
      } else {
        Navigator.of(tester.element(find.text('Edit test result'))).pop();
        await tester.pumpAndSettle();
      }
      expect(finished, isTrue);
      expect(returned, isNull);
      expect(jsonEncode(source), before);
    });
  }

  testWidgets('Nested component edits are discarded on Cancel', (tester) async {
    final source = sourceResult();
    final before = jsonEncode(source);
    await openEditor(tester, source, (_) {});
    await tap(tester, find.text('Component 1'));
    final text = find.byKey(const ValueKey('result/component/0/value_text'));
    await tester.ensureVisible(text);
    await tester.enterText(text, 'Positive');
    await tap(tester, find.text('Cancel'));
    expect(jsonEncode(source), before);
  });

  testWidgets('Invalid numeric values stay in the editor until corrected', (
    tester,
  ) async {
    var finished = false;
    await openEditor(tester, sourceResult(), (_) => finished = true);
    await tester.enterText(
      find.byKey(const ValueKey('result/value_numeric')),
      'invalid',
    );
    await tap(tester, find.text('Save changes'));
    expect(finished, isFalse);
    expect(
      find.text('Enter a number without commas, or leave blank.'),
      findsOneWidget,
    );
  });

  testWidgets(
    'Header, fields and footer align and remain usable with a keyboard',
    (tester) async {
      tester.view.physicalSize = const Size(320, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await openEditor(tester, sourceResult(), (_) {}, keyboard: true);
      expect(tester.getTopLeft(find.text('Edit test result')).dx, 16);
      expect(
        tester.getTopLeft(find.byKey(const ValueKey('result/test_name'))).dx,
        16,
      );
      await tap(tester, find.text('Cancel'));
      expect(tester.takeException(), isNull);
    },
  );
}
