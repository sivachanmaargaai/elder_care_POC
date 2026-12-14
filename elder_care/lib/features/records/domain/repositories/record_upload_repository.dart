import '../entities/record_upload.dart';

abstract interface class RecordUploadRepository {
  List<RecordDocument> get demoDocuments;

  Future<void> prepareUpload(RecordUploadDraft draft);
}
