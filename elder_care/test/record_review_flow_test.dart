import 'package:elder_care/app/routes/app_routes.dart';
import 'package:elder_care/app/theme/app_theme.dart';
import 'package:elder_care/features/records/data/repositories/records_mock_repository.dart';
import 'package:elder_care/features/records/domain/entities/health_record.dart';
import 'package:elder_care/features/records/presentation/screens/health_records_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> tapVisible(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<RecordsMockRepository> openReview(WidgetTester tester) async {
  final repository = RecordsMockRepository();
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.lightTheme,
      routes: AppRoutes.routesFor(repository),
      home: HealthRecordsScreen(repository: repository),
    ),
  );
  await tester.pumpAndSettle();
  await tester.pump(const Duration(seconds: 1));
  await tester.pumpAndSettle();
  await tapVisible(tester, find.text('Add New Health record'));
  await tapVisible(tester, find.text('Browse Files'));
  await tapVisible(tester, find.text('Demo_Blood_Test_Report.pdf'));
  await tapVisible(
    tester,
    find.byType(DropdownButtonFormField<RecordCategory>),
  );
  await tapVisible(tester, find.text('Lab Reports').last);
  await tester.enterText(
    find.byType(TextFormField).at(0),
    'Uploaded demo report',
  );
  await tester.enterText(find.byType(TextFormField).at(1), 'Demo Hospital');
  await tapVisible(tester, find.text('Upload & Continue'));
  await tester.pump(const Duration(seconds: 2));
  await tester.pumpAndSettle();
  expect(find.text('Review Extracted Data'), findsOneWidget);
  expect(find.text('Extracted information'), findsOneWidget);
  return repository;
}

void main() {
  testWidgets(
    'Reviewed save returns to Records and refreshes edited metadata',
    (tester) async {
      final repository = await openReview(tester);
      await tester.enterText(
        find.byType(TextFormField).at(1),
        'Updated Demo Hospital',
      );
      await tapVisible(tester, find.text('Confirm & Save Record'));
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(
        find.text('Manage your family’s medical documents.'),
        findsOneWidget,
      );
      expect(find.text('Uploaded demo report'), findsOneWidget);
      expect(find.textContaining('Updated Demo Hospital'), findsOneWidget);
      expect(find.text('Review Extracted Data'), findsNothing);
      final records = await tester.runAsync(repository.fetchRecords);
      expect(records, hasLength(7));
      expect(records!.first.reportDate, DateTime(2026, 11, 10));
    },
  );

  testWidgets(
    'Original-only save skips extracted validation and preserves upload metadata',
    (tester) async {
      final repository = await openReview(tester);
      await tester.enterText(find.byType(TextFormField).first, '');
      await tester.enterText(
        find.byType(TextFormField).at(1),
        'Unconfirmed extracted hospital',
      );
      await tapVisible(tester, find.text('Save original document only'));
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(find.text('Uploaded demo report'), findsOneWidget);
      expect(find.textContaining('Report date not provided'), findsOneWidget);
      final records = await tester.runAsync(repository.fetchRecords);
      expect(records, hasLength(7));
      expect(records!.first.reportDate, isNull);
      expect(records.first.hospital, 'Demo Hospital');
    },
  );

  testWidgets('Back from review retains upload fields without saving', (
    tester,
  ) async {
    final repository = await openReview(tester);
    await tapVisible(tester, find.text('Review Extracted Data'));
    expect(find.text('Add a health document'), findsOneWidget);
    expect(
      tester
          .widget<TextFormField>(find.byType(TextFormField).first)
          .controller!
          .text,
      'Uploaded demo report',
    );
    expect(find.text('Demo_Blood_Test_Report.pdf'), findsOneWidget);
    final records = await tester.runAsync(repository.fetchRecords);
    expect(records, hasLength(6));
  });
}
