import '../../domain/entities/health_record.dart';
import '../../domain/entities/health_record_details.dart';
import '../../domain/entities/record_review.dart';
import '../../domain/entities/record_upload.dart';
import '../../domain/repositories/records_repository.dart';

class RecordsMockRepository implements RecordsRepository {
  RecordsMockRepository();

  final _savedRecords = <({HealthRecord summary, RecordReviewSave review})>[];
  final _deletedIds = <String>{};
  final _metadataOverrides = <String, HealthRecord>{};
  final _uploadTimes = <String, DateTime>{};

  @override
  Future<List<HealthRecord>> fetchRecords() async {
    await Future<void>.delayed(const Duration(milliseconds: 400));

    return [
          ..._savedRecords.reversed.map((saved) => saved.summary),
          HealthRecord(
            id: 'father-lab-1',
            title: 'Blood Test Report',
            hospital: 'Apollo Hospital',
            familyMember: FamilyMember.father,
            category: RecordCategory.labReports,
            reportDate: DateTime(2026, 11, 10),
            fileType: 'PDF',
          ),
          HealthRecord(
            id: 'father-prescription-1',
            title: 'Prescription',
            hospital: 'City Clinic',
            familyMember: FamilyMember.father,
            category: RecordCategory.prescriptions,
            reportDate: DateTime(2026, 11, 8),
            fileType: 'Image',
          ),
          HealthRecord(
            id: 'father-scan-1',
            title: 'Chest X-ray',
            hospital: 'Mother Scan Centre',
            familyMember: FamilyMember.father,
            category: RecordCategory.scans,
            reportDate: DateTime(2026, 11, 5),
            fileType: 'PDF',
          ),
          HealthRecord(
            id: 'mother-lab-1',
            title: 'Routine Blood Report',
            hospital: 'Family Health Centre',
            familyMember: FamilyMember.mother,
            category: RecordCategory.labReports,
            reportDate: DateTime(2026, 11, 12),
            fileType: 'PDF',
          ),
          HealthRecord(
            id: 'mother-prescription-1',
            title: 'Follow-up Prescription',
            hospital: 'City Clinic',
            familyMember: FamilyMember.mother,
            category: RecordCategory.prescriptions,
            reportDate: DateTime(2026, 11, 6),
            fileType: 'Image',
          ),
          HealthRecord(
            id: 'myself-other-1',
            title: 'Annual Health Summary',
            hospital: 'Family Health Centre',
            familyMember: FamilyMember.myself,
            category: RecordCategory.other,
            reportDate: DateTime(2026, 11, 15),
            fileType: 'PDF',
          ),
        ]
        .where((record) => !_deletedIds.contains(record.id))
        .map((record) => _metadataOverrides[record.id] ?? record)
        .toList();
  }

  @override
  Future<void> saveRecord(RecordReviewSave review) async {
    if (!review.originalOnly &&
        (review.patientName.trim().isEmpty || review.reportDate == null)) {
      throw StateError('Reviewed information is incomplete');
    }

    await Future<void>.delayed(const Duration(milliseconds: 500));

    final summary = HealthRecord(
      id: 'demo-upload-${_savedRecords.length + 1}',
      title: review.upload.title,
      hospital: review.hospital.trim(),
      familyMember: review.upload.familyMember,
      category: review.category,
      reportDate: review.reportDate,
      fileType: review.upload.document.fileType,
    );

    _savedRecords.add((summary: summary, review: review));
    _uploadTimes[summary.id] = DateTime.now();
  }

  @override
  Future<HealthRecordDetails?> fetchRecordDetails(String recordId) async {
    final records = await fetchRecords();
    HealthRecord? summary;
    for (final record in records) {
      if (record.id == recordId) {
        summary = record;
        break;
      }
    }
    if (summary == null) return null;

    RecordReviewSave? savedReview;
    for (final saved in _savedRecords) {
      if (saved.summary.id == recordId) {
        savedReview = saved.review;
        break;
      }
    }

    if (savedReview != null) {
      return HealthRecordDetails(
        summary: summary,
        document: savedReview.upload.document,
        patientName: savedReview.patientName,
        notes: savedReview.upload.notes,
        uploadedAt: _uploadTimes[recordId]!,
        results: List.unmodifiable(savedReview.results),
        isReviewed: !savedReview.originalOnly,
        isSampleRecord: false,
      );
    }

    final isPdf = summary.fileType == 'PDF';
    final fileName =
        '${summary.title.replaceAll(' ', '_')}.${isPdf ? 'pdf' : 'jpg'}';
    return HealthRecordDetails(
      summary: summary,
      document: RecordDocument(
        id: 'sample-$recordId',
        name: fileName,
        fileType: summary.fileType,
        sizeLabel: 'Demo document',
      ),
      patientName: summary.familyMember.label,
      notes: '',
      uploadedAt: DateTime(2026, 11, 16),
      results: summary.category == RecordCategory.labReports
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
      isReviewed: false,
      isSampleRecord: true,
    );
  }

  @override
  Future<void> updateRecordMetadata(
    String recordId, {
    required String title,
    required String hospital,
    required DateTime? reportDate,
  }) async {
    if (title.trim().isEmpty) throw ArgumentError('Document title is required');
    final details = await fetchRecordDetails(recordId);
    if (details == null) throw StateError('Record not found');
    final current = details.summary;
    _metadataOverrides[recordId] = HealthRecord(
      id: current.id,
      title: title.trim(),
      hospital: hospital.trim(),
      familyMember: current.familyMember,
      category: current.category,
      reportDate: reportDate,
      fileType: current.fileType,
    );
  }

  @override
  Future<void> deleteRecord(String recordId) async {
    final details = await fetchRecordDetails(recordId);
    if (details == null) throw StateError('Record not found');
    _deletedIds.add(recordId);
    _metadataOverrides.remove(recordId);
  }
}
