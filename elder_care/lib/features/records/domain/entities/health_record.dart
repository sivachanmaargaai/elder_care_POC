enum FamilyMember {
  father('Father'),
  mother('Mother'),
  myself('Myself');

  final String label;

  const FamilyMember(this.label);
}

enum RecordCategory {
  labReports('Lab Reports'),
  prescriptions('Prescriptions'),
  scans('Scans & X-rays'),
  other('Other Records');

  final String label;

  const RecordCategory(this.label);
}

class HealthRecord {
  final String id;
  final String title;
  final String hospital;
  final FamilyMember familyMember;
  final RecordCategory category;
  final DateTime? reportDate;
  final String fileType;

  const HealthRecord({
    required this.id,
    required this.title,
    required this.hospital,
    required this.familyMember,
    required this.category,
    required this.reportDate,
    required this.fileType,
  });
}
