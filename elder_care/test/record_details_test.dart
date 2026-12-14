import 'package:elder_care/app/routes/app_routes.dart';
import 'package:elder_care/app/theme/app_theme.dart';
import 'package:elder_care/features/dashboard/data/repositories/dashboard_mock_repository.dart';
import 'package:elder_care/features/dashboard/presentation/screens/family_dashboard_screen.dart';
import 'package:elder_care/features/records/data/repositories/records_mock_repository.dart';
import 'package:elder_care/features/records/domain/entities/health_record.dart';
import 'package:elder_care/features/records/domain/entities/record_review.dart';
import 'package:elder_care/features/records/domain/entities/record_upload.dart';
import 'package:elder_care/features/records/presentation/screens/health_records_screen.dart';
import 'package:elder_care/features/records/presentation/screens/record_details_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

RecordReviewSave savedReview({bool originalOnly = false}) => RecordReviewSave(
  upload: const RecordUploadDraft(
    document: RecordDocument(
      id: 'demo-pdf',
      name: 'Original.pdf',
      fileType: 'PDF',
      sizeLabel: '240 KB',
    ),
    familyMember: FamilyMember.father,
    category: RecordCategory.labReports,
    title: 'Reviewed report',
    hospital: 'Demo Hospital',
    notes: 'Preserved note',
  ),
  patientName: 'Demo patient',
  reportDate: originalOnly ? null : DateTime(2026, 11, 10),
  hospital: 'Demo Hospital',
  category: RecordCategory.labReports,
  results: originalOnly
      ? const []
      : const [
          ExtractedTestResult(name: 'Hemoglobin', value: '14.2', unit: 'g/dL'),
        ],
  originalOnly: originalOnly,
);

Future<void> tapVisible(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'Dashboard Records tab opens overview, report row opens details, Back restores overview',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          routes: AppRoutes.routesFor(RecordsMockRepository()),
          home: const FamilyDashboardScreen(
            repository: DashboardMockRepository(),
          ),
        ),
      );
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      await tapVisible(tester, find.text('Records'));
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(find.text('Health overview'), findsOneWidget);
      final report = find.byKey(const ValueKey('record-father-lab-1'));
      await tapVisible(tester, report);
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(find.byType(RecordDetailsScreen), findsOneWidget);
      expect(find.text('Health overview'), findsNothing);
      expect(find.text('Original document'), findsOneWidget);
      expect(find.text('Extracted medical data'), findsOneWidget);
      await tapVisible(tester, find.text('Record Details'));
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(find.text('Health overview'), findsOneWidget);
      expect(find.byKey(const ValueKey('record-father-lab-1')), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  test(
    'Metadata edits preserve reviewed results, original document, and upload time',
    () async {
      final repository = RecordsMockRepository();
      await repository.saveRecord(savedReview());
      final before = (await repository.fetchRecordDetails('demo-upload-1'))!;
      await repository.updateRecordMetadata(
        'demo-upload-1',
        title: 'Updated report',
        hospital: 'Updated clinic',
        reportDate: null,
      );
      final after = (await repository.fetchRecordDetails('demo-upload-1'))!;
      expect(after.summary.title, 'Updated report');
      expect(after.summary.reportDate, isNull);
      expect(after.results.single.value, '14.2');
      expect(after.document.name, 'Original.pdf');
      expect(after.notes, 'Preserved note');
      expect(after.uploadedAt, before.uploadedAt);
      expect(after.isReviewed, isTrue);
    },
  );

  test(
    'Deleted records disappear from details and lists without affecting other records',
    () async {
      final repository = RecordsMockRepository();
      await repository.saveRecord(savedReview());
      await repository.deleteRecord('father-lab-1');
      await repository.deleteRecord('demo-upload-1');
      expect(await repository.fetchRecordDetails('father-lab-1'), isNull);
      expect(await repository.fetchRecordDetails('demo-upload-1'), isNull);
      expect(await repository.fetchRecords(), hasLength(5));
      await repository.saveRecord(savedReview());
      expect(await repository.fetchRecordDetails('demo-upload-2'), isNotNull);
    },
  );

  test(
    'Unknown records and invalid edits are handled without creating entries',
    () async {
      final repository = RecordsMockRepository();
      expect(await repository.fetchRecordDetails('missing'), isNull);
      await expectLater(repository.deleteRecord('missing'), throwsStateError);
      await expectLater(
        repository.updateRecordMetadata(
          'missing',
          title: 'Report',
          hospital: '',
          reportDate: null,
        ),
        throwsStateError,
      );
      await expectLater(
        repository.updateRecordMetadata(
          'father-lab-1',
          title: ' ',
          hospital: '',
          reportDate: null,
        ),
        throwsArgumentError,
      );
      expect(await repository.fetchRecords(), hasLength(6));
    },
  );

  testWidgets(
    'Records opens details; edit, cancel deletion, and delete refresh the list',
    (tester) async {
      final repository = RecordsMockRepository();
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          routes: AppRoutes.routesFor(repository),
          home: HealthRecordsScreen(repository: repository),
        ),
      );
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      await tapVisible(tester, find.text('Blood Test Report'));
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(find.text('Record Details'), findsOneWidget);
      await tapVisible(tester, find.text('Edit record details'));
      await tester.enterText(find.byType(TextFormField).first, '');
      await tapVisible(tester, find.text('Save changes'));
      expect(find.text('Enter a document title.'), findsOneWidget);
      await tester.enterText(
        find.byType(TextFormField).first,
        'Updated lab report',
      );
      await tester.enterText(find.byType(TextFormField).last, 'Updated Clinic');
      await tapVisible(tester, find.text('Clear report date'));
      await tapVisible(tester, find.text('Save changes'));
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(find.text('Updated lab report'), findsOneWidget);
      expect(find.text('Updated Clinic'), findsOneWidget);
      await tapVisible(tester, find.text('Record Details'));
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(find.text('Updated lab report'), findsOneWidget);
      expect(find.textContaining('Report date not provided'), findsOneWidget);
      await tapVisible(tester, find.text('Updated lab report'));
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      await tapVisible(tester, find.text('Delete record'));
      await tapVisible(tester, find.text('Cancel'));
      expect(
        await tester.runAsync(
          () => repository.fetchRecordDetails('father-lab-1'),
        ),
        isNotNull,
      );
      await tapVisible(tester, find.text('Delete record'));
      await tapVisible(tester, find.widgetWithText(TextButton, 'Delete'));
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(
        find.text('Manage your family’s medical documents.'),
        findsOneWidget,
      );
      expect(find.text('Updated lab report'), findsNothing);
    },
  );

  testWidgets(
    'Original-only records have no reviewed results or real download claims',
    (tester) async {
      final repository = RecordsMockRepository();
      await tester.runAsync(
        () => repository.saveRecord(savedReview(originalOnly: true)),
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: RecordDetailsScreen(
            recordId: 'demo-upload-1',
            repository: repository,
          ),
        ),
      );
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(find.text('Original document only'), findsOneWidget);
      expect(find.text('User confirmed · Demo values'), findsNothing);
      await tapVisible(tester, find.text('Download original document'));
      expect(
        find.textContaining('No actual document is attached'),
        findsOneWidget,
      );
      await tapVisible(tester, find.text('Close'));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Details fit phone and web widths in both themes with larger text',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      for (final size in [const Size(320, 640), const Size(1024, 768)]) {
        tester.view.physicalSize = size;
        for (final dark in [false, true]) {
          await tester.pumpWidget(
            MaterialApp(
              theme: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(textScaler: const TextScaler.linear(1.5)),
                child: child!,
              ),
              home: RecordDetailsScreen(
                recordId: 'father-lab-1',
                repository: RecordsMockRepository(),
              ),
            ),
          );
          await tester.pump(const Duration(seconds: 1));
          await tester.pumpAndSettle();
          await tester.ensureVisible(find.text('Extracted medical data'));
          await tester.ensureVisible(find.text('Delete record'));
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox());
        }
      }
    },
  );
}
