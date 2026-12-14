import '../../domain/entities/health_record.dart';
import '../../domain/entities/record_review.dart';
import '../../domain/entities/record_upload.dart';
import '../../domain/repositories/record_review_repository.dart';

class RecordReviewMockRepository implements RecordReviewRepository {
  const RecordReviewMockRepository();

  @override
  Future<RecordReviewData> extract(RecordUploadDraft draft) async {
    await Future<void>.delayed(const Duration(milliseconds: 800));

    final patientName = switch (draft.familyMember) {
      FamilyMember.father => 'Father’s name (demo)',
      FamilyMember.mother => 'Mother’s name (demo)',
      FamilyMember.myself => 'Demo user',
    };

    final isDemoLabReport =
        draft.category == RecordCategory.labReports &&
        draft.document.id == 'demo-pdf';

    return RecordReviewData(
      patientName: patientName,
      reportDate: DateTime(2026, 11, 10),
      hospital: draft.hospital.isEmpty
          ? 'Apollo Hospital (demo)'
          : draft.hospital,
      results: isDemoLabReport
          ? const [
              ExtractedTestResult(
                name: 'Hemoglobin',
                value: '13.5',
                unit: 'g/dL',
              ),
              ExtractedTestResult(name: 'Glucose', value: '98', unit: 'mg/dL'),
              ExtractedTestResult(name: 'WBC', value: '7,200', unit: '/µL'),
            ]
          : const [],
    );
  }
}
