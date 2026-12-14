import 'health_record.dart';
import 'record_review.dart';
import 'record_upload.dart';

class HealthRecordDetails {
  final HealthRecord summary;
  final RecordDocument document;
  final String patientName;
  final String notes;
  final DateTime uploadedAt;
  final List<ExtractedTestResult> results;
  final bool isReviewed;
  final bool isSampleRecord;

  const HealthRecordDetails({
    required this.summary,
    required this.document,
    required this.patientName,
    required this.notes,
    required this.uploadedAt,
    required this.results,
    required this.isReviewed,
    required this.isSampleRecord,
  });
}

class RecordMetadataEdit {
  final String title;
  final String hospital;
  final DateTime? reportDate;

  const RecordMetadataEdit({
    required this.title,
    required this.hospital,
    required this.reportDate,
  });
}
