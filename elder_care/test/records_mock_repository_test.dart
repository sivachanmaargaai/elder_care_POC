import 'package:elder_care/app/theme/app_theme.dart';
import 'package:elder_care/features/records/data/repositories/records_mock_repository.dart';
import 'package:elder_care/features/records/domain/entities/health_record.dart';
import 'package:elder_care/features/records/domain/entities/record_review.dart';
import 'package:elder_care/features/records/domain/entities/record_upload.dart';
import 'package:elder_care/features/records/presentation/screens/health_records_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const upload = RecordUploadDraft(
  document: RecordDocument(
    id: 'demo-pdf',
    name: 'Demo.pdf',
    fileType: 'PDF',
    sizeLabel: '240 KB',
  ),
  familyMember: FamilyMember.father,
  category: RecordCategory.labReports,
  title: 'Saved demo report',
  hospital: 'Demo Hospital',
  notes: 'Demo notes',
);

RecordReviewSave review({
  bool originalOnly = false,
  DateTime? reportDate,
  String patientName = 'Demo patient',
}) => RecordReviewSave(
  upload: upload,
  patientName: patientName,
  reportDate: reportDate,
  hospital: ' Demo Hospital ',
  category: RecordCategory.labReports,
  results: const [],
  originalOnly: originalOnly,
);

void main() {
  test(
    'Incomplete reviewed records are rejected without changing seed records',
    () async {
      final repository = RecordsMockRepository();
      final initial = await repository.fetchRecords();
      await expectLater(repository.saveRecord(review()), throwsStateError);
      await expectLater(
        repository.saveRecord(
          review(reportDate: DateTime(2026, 11, 10), patientName: ' '),
        ),
        throwsStateError,
      );
      expect(await repository.fetchRecords(), hasLength(initial.length));
    },
  );

  test(
    'Saved records appear first, retain dates, and have distinct IDs',
    () async {
      final repository = RecordsMockRepository();
      final date = DateTime(2026, 11, 10);
      await repository.saveRecord(review(reportDate: date));
      await repository.saveRecord(review(originalOnly: true));
      final records = await repository.fetchRecords();
      expect(records, hasLength(8));
      expect(records[0].id, 'demo-upload-2');
      expect(records[0].reportDate, isNull);
      expect(records[1].id, 'demo-upload-1');
      expect(records[1].reportDate, date);
      expect(records[1].hospital, 'Demo Hospital');
      expect(records[1].familyMember, FamilyMember.father);
      expect(await RecordsMockRepository().fetchRecords(), hasLength(6));
    },
  );

  testWidgets(
    'Records without dates render and sort safely in both directions',
    (tester) async {
      final repository = RecordsMockRepository();
      await tester.runAsync(
        () => repository.saveRecord(review(originalOnly: true)),
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: HealthRecordsScreen(repository: repository),
        ),
      );
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(find.textContaining('Report date not provided'), findsOneWidget);
      for (final label in ['Recent', 'Oldest']) {
        final chip = find.widgetWithText(ChoiceChip, label);
        await tester.ensureVisible(chip);
        await tester.tap(chip);
        await tester.pumpAndSettle();
        final rows = tester
            .widgetList<ListTile>(find.byType(ListTile))
            .toList();
        expect((rows.last.title! as Text).data, 'Saved demo report');
        final subtitle = rows.last.subtitle! as Text;
        expect(subtitle.data, contains('Report date not provided'));
        expect(tester.takeException(), isNull);
      }
    },
  );
}
