import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';
import '../../../auth/data/repositories/auth_api_repository.dart';
import '../../../auth/domain/repositories/auth_repository.dart';
import '../../domain/entities/hybrid_health_report.dart';
import '../../domain/entities/lab_report.dart';
import '../../domain/entities/report_chat.dart';

class LabRequestException implements Exception {
  final String message;
  final bool saveUncertain;
  const LabRequestException(this.message, {this.saveUncertain = false});
  @override
  String toString() => message;
}

class ReportChatException extends LabRequestException {
  final int? statusCode;

  const ReportChatException(super.message, {this.statusCode});

  bool get isNoReports => statusCode == 404;
  bool get isNotVerified => statusCode == 422;
}

class DuplicateLabReportException extends LabRequestException {
  const DuplicateLabReportException()
    : super('This report has already been uploaded.');
}

class LabReportApiRepository {
  final AuthApiRepository auth;
  final DateTime Function() _now;
  List<PatientChoice>? _patientCache;
  DateTime? _patientsExpireAt;
  Future<List<PatientChoice>>? _patientsLoading;
  (int, int?)? _cacheScope;
  int _cacheGeneration = 0;
  int recordsRevision = 0;
  LabReportApiRepository(this.auth, {DateTime Function()? now})
    : _now = now ?? DateTime.now;

  void clearCache() {
    _cacheGeneration++;
    _patientCache = null;
    _patientsExpireAt = null;
    _patientsLoading = null;
  }

  Future<List<PatientChoice>> fetchPatients({bool forceRefresh = false}) {
    final scope = (auth.sessionGeneration, auth.session?.userId);
    if (_cacheScope != scope) {
      clearCache();
      _cacheScope = scope;
    }
    if (!forceRefresh &&
        _patientCache != null &&
        _now().isBefore(_patientsExpireAt!)) {
      return Future.value(_patientCache!);
    }
    final pending = _patientsLoading;
    if (pending != null) return pending;
    final generation = _cacheGeneration;
    late final Future<List<PatientChoice>> operation;
    operation = _fetchPatients()
        .then((patients) {
          final result = List<PatientChoice>.unmodifiable(patients);
          if (generation == _cacheGeneration &&
              scope == (auth.sessionGeneration, auth.session?.userId)) {
            _patientCache = result;
            _patientsExpireAt = _now().add(const Duration(seconds: 30));
          }
          return result;
        })
        .whenComplete(() {
          if (identical(_patientsLoading, operation)) _patientsLoading = null;
        });
    _patientsLoading = operation;
    return operation;
  }

  Future<List<SavedLabRecord>> fetchRecords() async {
    try {
      final response = await auth.sendAuthenticated(
        (base, token) =>
            http.Request('GET', base.resolve('lab-reports/'))
              ..headers['Authorization'] = 'Bearer $token',
        timeout: const Duration(seconds: 25),
      );
      if (response.statusCode == 404) {
        throw const LabRequestException(
          'Saved reports are unavailable. Please update the backend and retry.',
        );
      }
      final data = _decode(response);
      if (data is! List) throw const FormatException();
      final patients = await fetchPatients();
      final names = {for (final patient in patients) patient.id: patient.name};
      return data.map((row) {
        final report = row as Map<String, dynamic>;
        return SavedLabRecord.fromListJson(
          report,
          patientName: names[report['patient_profile_id']] ?? 'Patient',
        );
      }).toList();
    } on TimeoutException {
      throw const LabRequestException(
        'Loading reports timed out. Please retry.',
      );
    } on http.ClientException {
      throw const LabRequestException(
        'Cannot load reports. Check your connection and retry.',
      );
    } on FormatException {
      throw const LabRequestException(
        'Unable to read saved reports. Please retry.',
      );
    }
  }

  Future<List<Map<String, dynamic>>> fetchReportTests(String reportId) async {
    try {
      final response = await auth.sendAuthenticated(
        (base, token) => http.Request(
          'GET',
          base.resolve('lab-reports/${Uri.encodeComponent(reportId)}/tests'),
        )..headers['Authorization'] = 'Bearer $token',
        timeout: const Duration(seconds: 25),
      );
      final data = _decode(response);
      if (data is! List) throw const FormatException();
      return data.cast<Map<String, dynamic>>();
    } on TimeoutException {
      throw const LabRequestException(
        'Loading report results timed out. Please retry.',
      );
    } on http.ClientException {
      throw const LabRequestException(
        'Cannot load report results. Check your connection and retry.',
      );
    } on FormatException {
      throw const LabRequestException(
        'Unable to read report results. Please retry.',
      );
    }
  }

  Object? _decode(http.Response response, {bool saving = false}) {
    Object? data;
    try {
      data = jsonDecode(utf8.decode(response.bodyBytes));
    } on FormatException {
      /* May be an Nginx HTML error. */
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final detail = data is Map ? data['detail'] : null;
      final detailMessage = detail is Map ? detail['message'] : detail;
      if (response.statusCode == 409 &&
          ((detail is Map && detail['lab_report_id'] is String) ||
              (detailMessage is String &&
                  RegExp(
                    r'\balready (?:been )?(?:saved|uploaded)\b',
                    caseSensitive: false,
                  ).hasMatch(detailMessage)))) {
        throw const DuplicateLabReportException();
      }
      final message = switch (response.statusCode) {
        413 =>
          'The upload exceeds the server size limit. Choose a smaller document.',
        404 =>
          'Patient profiles are unavailable. The latest backend profile API must be deployed.',
        502 =>
          'Report processing failed. Please try again later or contact support.',
        504 => 'Report processing timed out. Please try again later.',
        _ =>
          detailMessage is String
              ? detailMessage
              : 'Request failed (HTTP ${response.statusCode}). Please check the report and retry.',
      };
      throw LabRequestException(
        message,
        saveUncertain: saving && response.statusCode >= 500,
      );
    }
    if (data == null) {
      throw LabRequestException(
        'The server returned an unreadable response.',
        saveUncertain: saving,
      );
    }
    return data;
  }

  Future<List<PatientChoice>> _fetchPatients() async {
    try {
      final response = await auth.sendAuthenticated(
        (base, token) =>
            http.Request('GET', base.resolve('auth/patient-profiles/'))
              ..headers['Authorization'] = 'Bearer $token',
        timeout: const Duration(seconds: 20),
      );
      final data = _decode(response);
      if (data is! List) throw const FormatException();
      return data
          .map((entry) => PatientChoice.fromJson(entry as Map<String, dynamic>))
          .toList();
    } on TimeoutException {
      throw const LabRequestException(
        'Patient loading timed out. Check your connection and retry.',
      );
    } on http.ClientException {
      throw const LabRequestException(
        'Cannot connect to the server. Check your connection and retry.',
      );
    } on FormatException {
      throw const LabRequestException(
        'Unable to read patient profiles. Please retry.',
      );
    }
  }

  Future<Map<String, dynamic>> _upload(
    String path,
    PatientChoice patient,
    LabPdf pdf, {
    Map<String, dynamic>? report,
    String? extractionId,
    bool omitFile = false,
  }) async {
    final saving = report != null;
    try {
      final response = await auth.sendAuthenticated(
        (base, token) {
          final request = http.MultipartRequest('POST', base.resolve(path))
            ..headers['Authorization'] = 'Bearer $token'
            ..fields['patient_profile_id'] = patient.id;
          if (saving) {
            request.fields['extraction_id'] = extractionId!;
            request.fields['report'] = jsonEncode(report);
          } else {
            request.fields['report_type'] = 'unknown';
          }
          if (!omitFile) {
            request.files.add(
              http.MultipartFile.fromBytes(
                'file',
                pdf.bytes,
                filename: pdf.name,
                contentType: MediaType.parse(pdf.mimeType),
              ),
            );
          }
          return request;
        },
        timeout: saving
            ? const Duration(seconds: 120)
            : const Duration(minutes: 4),
      );
      // Only retry on an explicit pre-save request for the original file.
      if (saving && omitFile && response.statusCode == 428) {
        return _upload(path, patient, pdf, report: report, extractionId: extractionId);
      }
      final data = _decode(response, saving: saving);
      if (data is! Map<String, dynamic>) throw const FormatException();
      return data;
    } on DuplicateLabReportException {
      recordsRevision++;
      rethrow;
    } on TimeoutException {
      throw LabRequestException(
        saving
            ? 'Save confirmation timed out. The report may have been saved. Do not submit it again until its status is checked.'
            : 'Extraction timed out. Your document is still selected; please retry later.',
        saveUncertain: saving,
      );
    } on http.ClientException {
      throw LabRequestException(
        saving
            ? 'Connection lost while saving. The report may have been saved. Check its status before uploading again.'
            : 'Connection lost. Check your connection and retry.',
        saveUncertain: saving,
      );
    } on FormatException {
      throw LabRequestException(
        'The server returned an invalid response.',
        saveUncertain: saving,
      );
    }
  }

  Future<ExtractedLabReport> extract(PatientChoice patient, LabPdf pdf) async {
    final data = await _upload('lab-reports/extract', patient, pdf);
    if (data['patient_profile_id'] != patient.id ||
        data['extraction_id'] is! String ||
        data['report'] is! Map<String, dynamic>) {
      throw const LabRequestException(
        'The server returned a report for an unexpected patient.',
      );
    }
    try {
      return ExtractedLabReport.fromJson(
        data['report'],
        extractionId: data['extraction_id'] as String,
        canConfirmWithoutFile: data['can_confirm_without_file'] == true,
      );
    } on FormatException {
      throw const LabRequestException(
        'Unable to read the extracted results. Please retry.',
      );
    }
  }

  Future<LabSaveReceipt> confirm(
    PatientChoice patient,
    LabPdf pdf,
    ExtractedLabReport report,
  ) async {
    report.validateForSave();
    if (report.extractionId == null || report.extractionId!.isEmpty) {
      throw const LabRequestException(
        'The extraction has expired. Reprocess the document before saving.',
      );
    }
    late final Map<String, dynamic> data;
    try {
      data = await _upload(
        'lab-reports/confirm',
        patient,
        pdf,
        report: report.data,
        extractionId: report.extractionId,
        omitFile: report.canConfirmWithoutFile,
      );
      recordsRevision++;
    } on LabRequestException catch (error) {
      if (error.saveUncertain) recordsRevision++;
      rethrow;
    }
    try {
      if (data['patient_profile_id'] != patient.id) {
        throw const FormatException();
      }
      return LabSaveReceipt.fromJson(data);
    } on FormatException {
      throw const LabRequestException(
        'Save response could not be verified. Do not submit again until the record status is checked.',
        saveUncertain: true,
      );
    }
  }

  Uri _historyEndpointUri(
    Uri base,
    String path, {
    String? patientProfileId,
    String? startDate,
    String? endDate,
    String? analysisType,
    bool poc = false,
    bool includeAnalysis = false,
  }) {
    final query = <String, String>{};
    if (patientProfileId != null && patientProfileId.isNotEmpty) {
      query['patient_profile_id'] = patientProfileId;
    }
    if (startDate != null && startDate.isNotEmpty) {
      query['start_date'] = startDate;
    }
    if (endDate != null && endDate.isNotEmpty) {
      query['end_date'] = endDate;
    }
    if (analysisType != null && analysisType.isNotEmpty) {
      query['analysis_type'] = analysisType;
    }
    if (includeAnalysis) query['include_analysis'] = 'true';
    if (poc) {
      query['poc'] = 'true';
    }
    final resolved = base.resolve(path);
    return query.isEmpty ? resolved : resolved.replace(queryParameters: query);
  }

  Future<HybridAnalysisReport> fetchHybridAnalysis(
    String patientProfileId, {
    String? startDate,
    String? endDate,
    String? analysisType,
    bool poc = false,
  }) async {
    try {
      final response = await auth.sendAuthenticated(
        (base, token) => http.Request(
          'GET',
          _historyEndpointUri(
            base,
            'patient-report-history/hybrid-analysis',
            patientProfileId: patientProfileId,
            startDate: startDate,
            endDate: endDate,
            analysisType: analysisType,
            poc: poc,
          ),
        )..headers['Authorization'] = 'Bearer $token',
        timeout: const Duration(seconds: 30),
      );
      final data = _decode(response);
      if (data is! Map<String, dynamic>) throw const FormatException();
      return HybridAnalysisReport.fromJson(data);
    } on TimeoutException {
      throw const LabRequestException(
        'Trend analysis timed out. Please retry.',
      );
    } on http.ClientException {
      throw const LabRequestException(
        'Cannot connect for trend analysis. Check your connection and retry.',
      );
    } on FormatException {
      throw const LabRequestException(
        'Unable to read trend analysis results. Please retry.',
      );
    }
  }

  Future<HybridSummaryReport> fetchHybridSummary(
    String patientProfileId, {
    String? startDate,
    String? endDate,
    String? analysisType,
    bool poc = false,
    bool includeAnalysis = false,
  }) async {
    try {
      final response = await auth.sendAuthenticated(
        (base, token) => http.Request(
          'GET',
          _historyEndpointUri(
            base,
            'patient-report-history/hybrid-summary',
            patientProfileId: patientProfileId,
            startDate: startDate,
            endDate: endDate,
            analysisType: analysisType,
            poc: poc,
            includeAnalysis: includeAnalysis,
          ),
        )..headers['Authorization'] = 'Bearer $token',
        timeout: const Duration(seconds: 180),
      );
      final data = _decode(response);
      if (data is! Map<String, dynamic>) throw const FormatException();
      return HybridSummaryReport.fromJson(data);
    } on TimeoutException {
      throw const LabRequestException(
        'Generating the plain-English summary timed out. Please try again.',
      );
    } on http.ClientException {
      throw const LabRequestException(
        'Cannot reach the summary service. Check your connection and retry.',
      );
    } on FormatException {
      throw const LabRequestException(
        'Unable to read the generated summary. Please retry.',
      );
    }
  }

  Future<Map<String, dynamic>> _postHistoryPayload(
    String path,
    Map<String, dynamic> payload, {
    String? analysisType,
    bool poc = false,
    required Duration timeout,
    required String timeoutMessage,
    required String connectionMessage,
    required String formatMessage,
  }) async {
    try {
      final response = await auth.sendAuthenticated(
        (base, token) =>
            http.Request(
                'POST',
                _historyEndpointUri(
                  base,
                  path,
                  analysisType: analysisType,
                  poc: poc,
                ),
              )
              ..headers['Authorization'] = 'Bearer $token'
              ..headers['Content-Type'] = 'application/json'
              ..body = jsonEncode(payload),
        timeout: timeout,
      );
      final data = _decode(response);
      if (data is! Map<String, dynamic>) throw const FormatException();
      return data;
    } on TimeoutException {
      throw LabRequestException(timeoutMessage);
    } on http.ClientException {
      throw LabRequestException(connectionMessage);
    } on FormatException {
      throw LabRequestException(formatMessage);
    }
  }

  Future<HybridAnalysisReport> generateHybridAnalysisFromPayload(
    Map<String, dynamic> payload, {
    String? analysisType,
    bool poc = false,
  }) async {
    final data = await _postHistoryPayload(
      'patient-report-history/hybrid-analysis',
      payload,
      analysisType: analysisType,
      poc: poc,
      timeout: const Duration(seconds: 30),
      timeoutMessage: 'Trend analysis timed out. Please retry.',
      connectionMessage:
          'Cannot connect for trend analysis. Check your connection and retry.',
      formatMessage: 'Unable to read trend analysis results. Please retry.',
    );
    return HybridAnalysisReport.fromJson(data);
  }

  Future<HybridSummaryReport> generateHybridSummaryFromPayload(
    Map<String, dynamic> payload, {
    String? analysisType,
    bool poc = false,
  }) async {
    final data = await _postHistoryPayload(
      'patient-report-history/hybrid-summary',
      payload,
      analysisType: analysisType,
      poc: poc,
      timeout: const Duration(seconds: 180),
      timeoutMessage: 'Generating the summary timed out. Please try again.',
      connectionMessage:
          'Cannot reach the summary service. Check your connection and retry.',
      formatMessage: 'Unable to read the generated summary. Please retry.',
    );
    return HybridSummaryReport.fromJson(data);
  }

  /// Sends a strictly report-scoped question to POST /api/v1/chat/report-assistant.
  Future<ReportChatReply> askReportAssistant({
    required String patientProfileId,
    required String message,
    List<ChatHistoryTurn> history = const [],
    bool poc = false,
  }) async {
    final trimmed = message.trim();
    if (trimmed.isEmpty) {
      throw const ReportChatException('Please enter a question to ask.');
    }
    final cappedHistory = history.length > 6
        ? history.sublist(history.length - 6)
        : history;
    try {
      final response = await auth.sendAuthenticated(
        (base, token) =>
            http.Request('POST', base.resolve('chat/report-assistant'))
              ..headers['Authorization'] = 'Bearer $token'
              ..headers['Content-Type'] = 'application/json'
              ..body = jsonEncode({
                'patient_profile_id': patientProfileId,
                'message': trimmed,
                'history': [for (final turn in cappedHistory) turn.toJson()],
                'poc': poc,
              }),
        timeout: const Duration(seconds: 70),
      );
      Object? data;
      try {
        data = jsonDecode(utf8.decode(response.bodyBytes));
      } on FormatException {
        /* May be an HTML gateway error. */
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        final detail = data is Map ? data['detail'] : null;
        String? detailMessage;
        if (detail is String && detail.trim().isNotEmpty) {
          detailMessage = detail.trim();
        } else if (detail is Map && detail['message'] is String) {
          detailMessage = (detail['message'] as String).trim();
        } else if (detail is List &&
            detail.isNotEmpty &&
            detail.first is Map &&
            detail.first['msg'] is String) {
          detailMessage = (detail.first['msg'] as String).trim();
        }
        final fallback = switch (response.statusCode) {
          404 => 'No analyzed laboratory reports found for this patient profile.',
          422 =>
            'Analyzed laboratory reports are not verified/ready for chat yet.',
          504 => 'Report assistant timed out. Please try again.',
          502 => 'Unable to generate a response right now. Please try again.',
          _ =>
            'Report assistant failed (HTTP ${response.statusCode}). Please retry.',
        };
        throw ReportChatException(
          detailMessage ?? fallback,
          statusCode: response.statusCode,
        );
      }
      if (data is! Map<String, dynamic>) throw const FormatException();
      return ReportChatReply.fromJson(data);
    } on TimeoutException {
      throw const ReportChatException(
        'Report assistant timed out. Please try again.',
        statusCode: 504,
      );
    } on http.ClientException {
      throw const ReportChatException(
        'Cannot reach the report assistant. Check your connection and retry.',
      );
    } on FormatException {
      throw const ReportChatException(
        'Unable to read the report assistant response. Please retry.',
      );
    }
  }
}

String labErrorMessage(Object error) => switch (error) {
  LabRequestException() => error.message,
  AuthException() => error.message,
  FormatException() => error.message,
  _ => 'Unable to complete this action. Please try again.',
};
