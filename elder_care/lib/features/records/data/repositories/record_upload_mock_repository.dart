import '../../domain/entities/record_upload.dart';
import '../../domain/repositories/record_upload_repository.dart';

class RecordUploadMockRepository implements RecordUploadRepository {
  const RecordUploadMockRepository();

  @override
  List<RecordDocument> get demoDocuments => const [
    RecordDocument(
      id: 'demo-pdf',
      name: 'Demo_Blood_Test_Report.pdf',
      fileType: 'PDF',
      sizeLabel: '240 KB',
    ),
    RecordDocument(
      id: 'demo-photo',
      name: 'Demo_Prescription.jpg',
      fileType: 'JPG',
      sizeLabel: '180 KB',
    ),
    RecordDocument(
      id: 'demo-scan',
      name: 'Demo_Scan.png',
      fileType: 'PNG',
      sizeLabel: '320 KB',
    ),
  ];

  @override
  Future<void> prepareUpload(RecordUploadDraft draft) async {
    final supportedDocument = demoDocuments.any(
      (document) => document.id == draft.document.id,
    );

    if (!supportedDocument) {
      throw StateError('Unsupported demo document');
    }

    await Future<void>.delayed(const Duration(milliseconds: 700));

    // Simulated preparation only.
    // No file is uploaded, extracted, or saved.
  }
}
