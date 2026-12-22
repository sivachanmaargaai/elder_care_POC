import 'dart:convert';
import 'dart:typed_data';

class PatientChoice {
  final String id;
  final String name;
  final String relationship;
  final DateTime? dateOfBirth;
  final String? gender;
  final String? bloodGroup;
  final String? abhaNumber;
  final bool abhaVerified;
  final List<String> conditions;
  final List<String> allergies;
  const PatientChoice({
    required this.id,
    required this.name,
    required this.relationship,
    this.dateOfBirth,
    this.gender,
    this.bloodGroup,
    this.abhaNumber,
    this.abhaVerified = false,
    this.conditions = const [],
    this.allergies = const [],
  });

  factory PatientChoice.fromJson(Map<String, dynamic> json) {
    final relationship = json['relationship_type'] ?? json['relationship'];
    if (json['id'] is! String ||
        json['full_name'] is! String ||
        relationship is! String) {
      throw const FormatException('Invalid patient profile.');
    }
    return PatientChoice(
      id: json['id'],
      name: json['full_name'],
      relationship: relationship,
      dateOfBirth: DateTime.tryParse(json['date_of_birth']?.toString() ?? ''),
      gender: json['gender'] is String ? json['gender'] as String : null,
      bloodGroup: json['blood_group'] is String
          ? json['blood_group'] as String
          : null,
      abhaNumber: json['abha_number'] is String
          ? json['abha_number'] as String
          : null,
      abhaVerified: json['abha_verified'] == true,
      conditions: _profileValues(json['medical_conditions']),
      allergies: _profileValues(json['allergies']),
    );
  }

  static List<String> _profileValues(Object? value) => value is List
      ? List<String>.unmodifiable(value.whereType<String>())
      : const [];

  String get label => '$name (${relationship.replaceAll('_', ' ')})';
}

class LabDocument {
  static const maxBytes = 10 * 1024 * 1024;
  final String name;
  final Uint8List bytes;
  late final String mimeType;
  bool get isImage => mimeType.startsWith('image/');
  String get fileType => mimeType == 'application/pdf'
      ? 'PDF'
      : mimeType == 'image/png'
      ? 'PNG'
      : 'JPG';
  LabDocument({required this.name, required this.bytes}) {
    if (bytes.length > maxBytes) {
      throw const FormatException('The document must be 10 MB or smaller.');
    }
    mimeType = _detectMimeType();
  }
  String _detectMimeType() {
    final extension = name.split('.').last.toLowerCase();
    bool starts(List<int> signature) =>
        bytes.length >= signature.length &&
        List.generate(
          signature.length,
          (i) => bytes[i] == signature[i],
        ).every((v) => v);
    if (extension == 'pdf' && starts(ascii.encode('%PDF-'))) {
      return 'application/pdf';
    }
    if (['jpg', 'jpeg'].contains(extension) && starts([255, 216, 255])) {
      return 'image/jpeg';
    }
    if (extension == 'png' && starts([137, 80, 78, 71, 13, 10, 26, 10])) {
      return 'image/png';
    }
    throw const FormatException(
      'Choose a valid PDF, JPG, JPEG or PNG document.',
    );
  }
}

// Compatibility for the initial PDF demo callers.
typedef LabPdf = LabDocument;

class SavedLabRecord {
  final String? notes;
  final String id;
  final String patientId;
  final String patientName;
  final String filename;
  final String mimeType;
  final DateTime createdAt;
  final ExtractedLabReport report;
  SavedLabRecord.fromJson(Map<String, dynamic> json)
    : notes = json['notes'] as String?,
      id = json['id'] as String,
      patientId = json['patient_profile_id'] as String,
      patientName = json['patient_name'] as String,
      filename = json['original_filename'] as String,
      mimeType = json['mime_type'] as String,
      createdAt = DateTime.parse(json['created_at'] as String),
      report = ExtractedLabReport.fromJson(
        json['report'] as Map<String, dynamic>,
      );
  SavedLabRecord.fromListJson(
    Map<String, dynamic> json, {
    required this.patientName,
  }) : notes = null,
       id = json['id'] as String,
       patientId = json['patient_profile_id'] as String,
       filename = json['original_filename'] as String,
       mimeType = json['mime_type'] as String,
       createdAt = DateTime.parse(json['created_at'] as String),
       report = ExtractedLabReport.fromJson({
         'report_name': json['report_name'],
         'report_type': json['report_type'],
         'laboratory_name': json['laboratory_name'],
         'report_date': json['report_date'],
         'parameters': <Map<String, dynamic>>[],
       });
  String get title => report.data['report_name'] as String;
  String get hospital => report.data['laboratory_name'] as String? ?? '';
  DateTime? get reportDate =>
      DateTime.tryParse(report.data['report_date']?.toString() ?? '');
}

class ExtractedLabReport {
  final Map<String, dynamic> data;
  final Map<String, dynamic> _originalData;
  final String? extractionId;
  final bool canConfirmWithoutFile;
  ExtractedLabReport.fromJson(Map<String, dynamic> json, {
    this.extractionId,
    this.canConfirmWithoutFile = false,
  })
    : data = jsonDecode(jsonEncode(json)) as Map<String, dynamic>,
      _originalData = jsonDecode(jsonEncode(json)) as Map<String, dynamic> {
    if (data['report_name'] is! String ||
        data['report_type'] is! String ||
        data['parameters'] is! List) {
      throw const FormatException('The server returned an invalid report.');
    }
    for (final result in data['parameters'] as List) {
      if (result is! Map<String, dynamic> || result['test_name'] is! String) {
        throw const FormatException(
          'The server returned invalid report results.',
        );
      }
    }
  }
  List<Map<String, dynamic>> get parameters =>
      (data['parameters'] as List).cast<Map<String, dynamic>>();

  /// Tracks whether the user has corrected the extracted report.
  bool get hasEdits => jsonEncode(data) != jsonEncode(_originalData);

  /// Validate edited values even when their result card is collapsed.
  void validateForSave() {
    final name = data['report_name']?.toString().trim() ?? '';
    if (name.isEmpty || name.length > 200) {
      throw const FormatException('Enter a report name of 1–200 characters.');
    }
    final date = data['report_date'];
    if (date != null) {
      final text = date.toString();
      final parsed = DateTime.tryParse(text);
      if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(text) ||
          parsed == null ||
          parsed.toIso8601String().split('T').first != text) {
        throw const FormatException(
          'Enter a valid report date as YYYY-MM-DD or leave it blank.',
        );
      }
    }
    void validateResult(Map<String, dynamic> result, String key) {
      final testName = result[key]?.toString().trim() ?? '';
      if (testName.isEmpty || testName.length > 200) {
        throw const FormatException(
          'Every test must have a name of 1–200 characters.',
        );
      }
      final value = result['value_numeric'];
      if (value != null) {
        final number = double.tryParse(value.toString());
        if (number == null || !number.isFinite) {
          throw FormatException(
            'Check the numeric result for $testName. Use text result for non-numeric values.',
          );
        }
      }
      for (final child in (result['components'] as List? ?? const [])) {
        validateResult(child as Map<String, dynamic>, 'name');
      }
    }

    for (final result in parameters) {
      validateResult(result, 'test_name');
    }
  }
}

class LabSaveReceipt {
  final String id;
  final int resultsSaved;
  final String reportName;
  const LabSaveReceipt({
    required this.id,
    required this.resultsSaved,
    required this.reportName,
  });
  factory LabSaveReceipt.fromJson(Map<String, dynamic> json) {
    if (json['lab_report_id'] is! String ||
        json['results_saved'] is! int ||
        json['report_name'] is! String) {
      throw const FormatException('Invalid save confirmation.');
    }
    return LabSaveReceipt(
      id: json['lab_report_id'],
      resultsSaved: json['results_saved'],
      reportName: json['report_name'],
    );
  }
}
