import 'health_record.dart';
import 'record_upload.dart';

class ExtractedTestResult {
  final String name;
  final String value;
  final String unit;

  const ExtractedTestResult({
    required this.name,
    required this.value,
    required this.unit,
  });
}

class RecordReviewData {
  final String patientName;
  final DateTime reportDate;
  final String hospital;
  final List<ExtractedTestResult> results;

  const RecordReviewData({
    required this.patientName,
    required this.reportDate,
    required this.hospital,
    required this.results,
  });
}

class RecordReviewSave {
  final RecordUploadDraft upload;
  final String patientName;
  final DateTime? reportDate;
  final String hospital;
  final RecordCategory category;
  final List<ExtractedTestResult> results;
  final bool originalOnly;

  const RecordReviewSave({
    required this.upload,
    required this.patientName,
    required this.reportDate,
    required this.hospital,
    required this.category,
    required this.results,
    required this.originalOnly,
  });
}
