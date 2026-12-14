import '../entities/record_review.dart';
import '../entities/record_upload.dart';

abstract interface class RecordReviewRepository {
  Future<RecordReviewData> extract(RecordUploadDraft draft);
}
