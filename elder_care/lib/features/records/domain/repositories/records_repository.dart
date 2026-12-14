import '../entities/health_record.dart';
import '../entities/health_record_details.dart';
import '../entities/record_review.dart';

abstract interface class RecordsRepository {
  Future<List<HealthRecord>> fetchRecords();

  Future<void> saveRecord(RecordReviewSave review);

  Future<HealthRecordDetails?> fetchRecordDetails(String recordId);

  Future<void> updateRecordMetadata(
    String recordId, {
    required String title,
    required String hospital,
    required DateTime? reportDate,
  });

  Future<void> deleteRecord(String recordId);
}
