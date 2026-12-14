import 'health_record.dart';

class RecordDocument {
  final String id;
  final String name;
  final String fileType;
  final String sizeLabel;

  const RecordDocument({
    required this.id,
    required this.name,
    required this.fileType,
    required this.sizeLabel,
  });
}

class RecordUploadDraft {
  final RecordDocument document;
  final FamilyMember familyMember;
  final RecordCategory category;
  final String title;
  final String hospital;
  final String notes;

  const RecordUploadDraft({
    required this.document,
    required this.familyMember,
    required this.category,
    required this.title,
    required this.hospital,
    required this.notes,
  });
}
