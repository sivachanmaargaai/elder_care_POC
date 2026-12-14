class ParameterSummaryPoint {
  final String parameter;
  final String displayName;
  final String? latestReportDate;
  final String latestValue;
  final String? previousValue;
  final String? firstValue;
  final String changeSummary;
  final String? overallChangeSummary;
  final String? referenceRange;
  final String? currentClassification;
  final String point;
  final String? ratioContextNote;

  const ParameterSummaryPoint({
    required this.parameter,
    required this.displayName,
    this.latestReportDate,
    required this.latestValue,
    this.previousValue,
    this.firstValue,
    required this.changeSummary,
    this.overallChangeSummary,
    this.referenceRange,
    this.currentClassification,
    required this.point,
    this.ratioContextNote,
  });

  factory ParameterSummaryPoint.fromJson(Map<String, dynamic> json) {
    final parameter = _asString(json['parameter']);
    final displayName = _asString(json['display_name']);
    final latestValue = _asString(json['latest_value']);
    final changeSummary = _asString(json['change_summary']);
    final point = _asString(json['point']);
    if (parameter == null ||
        displayName == null ||
        latestValue == null ||
        changeSummary == null ||
        point == null) {
      throw const FormatException('Invalid parameter summary item.');
    }
    return ParameterSummaryPoint(
      parameter: parameter,
      displayName: displayName,
      latestReportDate: _asString(json['latest_report_date']),
      latestValue: latestValue,
      previousValue: _asString(json['previous_value']),
      firstValue: _asString(json['first_value']),
      changeSummary: changeSummary,
      overallChangeSummary: _asString(json['overall_change_summary']),
      referenceRange: _asString(json['reference_range']),
      currentClassification: _asString(json['current_classification']),
      point: point,
      ratioContextNote: _asString(json['ratio_context_note']),
    );
  }
}

class CombinedFindingsSummary {
  final List<String> latestReportFindings;
  final List<String> earlierResolvedFindings;
  final List<String> persistentFindings;

  const CombinedFindingsSummary({
    this.latestReportFindings = const [],
    this.earlierResolvedFindings = const [],
    this.persistentFindings = const [],
  });

  bool get isEmpty =>
      latestReportFindings.isEmpty &&
      earlierResolvedFindings.isEmpty &&
      persistentFindings.isEmpty;

  factory CombinedFindingsSummary.fromJson(Map<String, dynamic> json) {
    return CombinedFindingsSummary(
      latestReportFindings: _asStringList(json['latest_report_findings']),
      earlierResolvedFindings: _asStringList(json['earlier_resolved_findings']),
      persistentFindings: _asStringList(json['persistent_findings']),
    );
  }
}

class HybridSummaryContent {
  final String? latestReportDate;
  final String headline;
  final String overallOverview;
  final List<ParameterSummaryPoint> normal;
  final List<ParameterSummaryPoint> needFocus;
  final CombinedFindingsSummary combinedFindings;
  final List<String> dataGapsAndLimitations;
  final List<String> questionsForDoctor;
  final List<String> referenceSources;
  final String disclaimer;

  const HybridSummaryContent({
    this.latestReportDate,
    required this.headline,
    required this.overallOverview,
    this.normal = const [],
    this.needFocus = const [],
    this.combinedFindings = const CombinedFindingsSummary(),
    this.dataGapsAndLimitations = const [],
    this.questionsForDoctor = const [],
    this.referenceSources = const [],
    required this.disclaimer,
  });

  factory HybridSummaryContent.fromJson(Map<String, dynamic> json) {
    final headline = _asString(json['headline']);
    final overview = _asString(json['overall_overview']);
    final disclaimer = _asString(json['disclaimer']);
    final combinedRaw = json['combined_findings'];
    if (headline == null ||
        overview == null ||
        disclaimer == null ||
        combinedRaw is! Map<String, dynamic>) {
      throw const FormatException('Invalid summary content.');
    }
    return HybridSummaryContent(
      latestReportDate: _asString(json['latest_report_date']),
      headline: headline,
      overallOverview: overview,
      normal: _parsePointList(json['normal']),
      needFocus: _parsePointList(json['need_focus']),
      combinedFindings: CombinedFindingsSummary.fromJson(combinedRaw),
      dataGapsAndLimitations: _asStringList(json['data_gaps_and_limitations']),
      questionsForDoctor: _asStringList(json['questions_for_doctor']),
      referenceSources: _asStringList(json['reference_sources']),
      disclaimer: disclaimer,
    );
  }

  static List<ParameterSummaryPoint> _parsePointList(Object? raw) {
    if (raw is! List) return const [];
    return List<ParameterSummaryPoint>.unmodifiable(
      raw.whereType<Map<String, dynamic>>().map(ParameterSummaryPoint.fromJson),
    );
  }
}

class HybridSummaryReport {
  final String schemaVersion;
  final String summaryStatus;
  final String analysisStatus;
  final String? analysisMode;
  final bool? isSynthetic;
  final bool readyForSyntheticLlmTest;
  final bool readyForPatientFacingLlm;
  final String? modelUsed;
  final List<String> warnings;
  final List<String> limitations;
  final String? blockedReason;
  final HybridSummaryContent? summary;
  final HybridAnalysisReport? analysis;

  const HybridSummaryReport({
    required this.schemaVersion,
    required this.summaryStatus,
    required this.analysisStatus,
    this.analysisMode,
    this.isSynthetic,
    this.readyForSyntheticLlmTest = false,
    this.readyForPatientFacingLlm = false,
    this.modelUsed,
    this.warnings = const [],
    this.limitations = const [],
    this.blockedReason,
    this.summary,
    this.analysis,
  });

  bool get isBlocked =>
      summary == null ||
      summaryStatus == 'blocked' ||
      summaryStatus == 'not_configured';

  factory HybridSummaryReport.fromJson(Map<String, dynamic> json) {
    final summaryStatus = _asString(json['summary_status']);
    final analysisStatus = _asString(json['analysis_status']);
    if (summaryStatus == null || analysisStatus == null) {
      throw const FormatException('Invalid hybrid summary response.');
    }
    final summaryRaw = json['summary'];
    return HybridSummaryReport(
      schemaVersion: _asString(json['schema_version']) ?? '1.0',
      summaryStatus: summaryStatus,
      analysisStatus: analysisStatus,
      analysisMode: _asString(json['analysis_mode']),
      isSynthetic: json['is_synthetic'] is bool
          ? json['is_synthetic'] as bool
          : null,
      readyForSyntheticLlmTest: json['ready_for_synthetic_llm_test'] == true,
      readyForPatientFacingLlm: json['ready_for_patient_facing_llm'] == true,
      modelUsed: _asString(json['model_used']),
      warnings: _asStringList(json['warnings']),
      limitations: _asStringList(json['limitations']),
      blockedReason: _asString(json['blocked_reason']),
      analysis: json['analysis'] is Map<String, dynamic>
          ? HybridAnalysisReport.fromJson(json['analysis'])
          : null,
      summary: summaryRaw is Map<String, dynamic>
          ? HybridSummaryContent.fromJson(summaryRaw)
          : null,
    );
  }
}

class HistoricalReading {
  final String? date;
  final double? value;
  final String? unit;
  final String? classification;
  final String? laboratoryName;
  final bool? requiresAttention;

  const HistoricalReading({
    this.date,
    this.value,
    this.unit,
    this.classification,
    this.laboratoryName,
    this.requiresAttention,
  });

  factory HistoricalReading.fromJson(Map<String, dynamic> json) {
    return HistoricalReading(
      date: _asString(json['date']),
      value: _asDouble(json['value']),
      unit: _asString(json['unit']),
      classification: _asString(json['classification']),
      laboratoryName: _asString(json['laboratory_name']),
      requiresAttention: json['requires_attention'] is bool
          ? json['requires_attention'] as bool
          : null,
    );
  }
}

class HybridParameterTrend {
  final String parameter;
  final String displayName;
  final String? unit;
  final String? availabilityStatus;
  final int totalReadings;
  final double? firstReading;
  final double? previousReading;
  final double? latestReading;
  final String? latestReadingDate;
  final double? absoluteChange;
  final double? recentAbsoluteChange;
  final double? overallChangePercent;
  final double? recentChangePercent;
  final String? overallDirection;
  final String? trendPattern;
  final String? currentClassification;
  final String? configuredReferenceRange;
  final String? configuredDesirableRange;
  final bool? requiresAttention;
  final String? trendInterpretation;
  final List<HistoricalReading> historicalReadings;

  const HybridParameterTrend({
    required this.parameter,
    required this.displayName,
    this.unit,
    this.availabilityStatus,
    this.totalReadings = 0,
    this.firstReading,
    this.previousReading,
    this.latestReading,
    this.latestReadingDate,
    this.absoluteChange,
    this.recentAbsoluteChange,
    this.overallChangePercent,
    this.recentChangePercent,
    this.overallDirection,
    this.trendPattern,
    this.currentClassification,
    this.configuredReferenceRange,
    this.configuredDesirableRange,
    this.requiresAttention,
    this.trendInterpretation,
    this.historicalReadings = const [],
  });

  factory HybridParameterTrend.fromJson(Map<String, dynamic> json) {
    final parameter = _asString(json['parameter']);
    final displayName = _asString(json['display_name']);
    if (parameter == null || displayName == null) {
      throw const FormatException('Invalid analytical parameter entry.');
    }
    final rawHistory = json['historical_readings'];
    final history = rawHistory is List
        ? List<HistoricalReading>.unmodifiable(
            rawHistory.whereType<Map<String, dynamic>>().map(
              HistoricalReading.fromJson,
            ),
          )
        : const <HistoricalReading>[];
    return HybridParameterTrend(
      parameter: parameter,
      displayName: displayName,
      unit: _asString(json['unit']),
      availabilityStatus: _asString(json['availability_status']),
      totalReadings: (json['total_readings'] as num?)?.toInt() ?? 0,
      firstReading: _asDouble(json['first_reading']),
      previousReading: _asDouble(json['previous_reading']),
      latestReading: _asDouble(json['latest_reading']),
      latestReadingDate: _asString(json['latest_reading_date']),
      absoluteChange: _asDouble(json['absolute_change']),
      recentAbsoluteChange: _asDouble(json['recent_absolute_change']),
      overallChangePercent: _asDouble(json['overall_change_percent']),
      recentChangePercent: _asDouble(json['recent_change_percent']),
      overallDirection: _asString(json['overall_direction']),
      trendPattern: _asString(json['trend_pattern']),
      currentClassification: _asString(json['current_classification']),
      configuredReferenceRange: _asString(json['configured_reference_range']),
      configuredDesirableRange: _asString(json['configured_desirable_range']),
      requiresAttention: json['requires_attention'] is bool
          ? json['requires_attention'] as bool
          : null,
      trendInterpretation: _asString(json['trend_interpretation']),
      historicalReadings: history,
    );
  }
}

class HybridAnalysisReport {
  final String analysisStatus;
  final String? analysisMode;
  final bool? isSynthetic;
  final String? startDate;
  final String? endDate;
  final String? latestReportDate;
  final int? durationDays;
  final int totalReports;
  final int reportsAnalyzed;
  final int totalParameters;
  final int availableParameters;
  final int withinDesiredCount;
  final int outsideDesiredCount;
  final int missingParameterCount;
  final List<HybridParameterTrend> parameters;
  final List<String> warnings;
  final List<String> limitations;
  final String? upstreamAnalysisStatus;
  final bool clinicalAnalysisAllowed;

  const HybridAnalysisReport({
    required this.analysisStatus,
    this.analysisMode,
    this.isSynthetic,
    this.startDate,
    this.endDate,
    this.latestReportDate,
    this.durationDays,
    this.totalReports = 0,
    this.reportsAnalyzed = 0,
    this.totalParameters = 0,
    this.availableParameters = 0,
    this.withinDesiredCount = 0,
    this.outsideDesiredCount = 0,
    this.missingParameterCount = 0,
    this.parameters = const [],
    this.warnings = const [],
    this.limitations = const [],
    this.upstreamAnalysisStatus,
    this.clinicalAnalysisAllowed = false,
  });

  factory HybridAnalysisReport.fromJson(Map<String, dynamic> json) {
    final analysisStatus = _asString(json['analysis_status']);
    if (analysisStatus == null) {
      throw const FormatException('Invalid hybrid analysis response.');
    }
    final ctx = (json['analysis_context'] as Map<String, dynamic>?) ?? const {};
    final overall =
        (json['overall_summary'] as Map<String, dynamic>?) ?? const {};
    final quality = (json['data_quality'] as Map<String, dynamic>?) ?? const {};
    final rawParams = json['parameter_analysis'];
    final params = rawParams is List
        ? List<HybridParameterTrend>.unmodifiable(
            rawParams.whereType<Map<String, dynamic>>().map(
              HybridParameterTrend.fromJson,
            ),
          )
        : const <HybridParameterTrend>[];
    return HybridAnalysisReport(
      analysisStatus: analysisStatus,
      analysisMode: _asString(json['analysis_mode']),
      isSynthetic: json['is_synthetic'] is bool
          ? json['is_synthetic'] as bool
          : null,
      startDate: _asString(ctx['start_date']),
      endDate: _asString(ctx['end_date']),
      latestReportDate: _asString(ctx['latest_report_date']),
      durationDays: (ctx['duration_days'] as num?)?.toInt(),
      totalReports: (ctx['total_reports'] as num?)?.toInt() ?? 0,
      reportsAnalyzed: (ctx['reports_analyzed'] as num?)?.toInt() ?? 0,
      totalParameters: (overall['total_parameters'] as num?)?.toInt() ?? 0,
      availableParameters:
          (overall['available_parameters'] as num?)?.toInt() ?? 0,
      withinDesiredCount:
          (overall['within_desired_reference_count'] as num?)?.toInt() ?? 0,
      outsideDesiredCount:
          (overall['outside_desired_reference_count'] as num?)?.toInt() ?? 0,
      missingParameterCount:
          (overall['missing_parameter_count'] as num?)?.toInt() ?? 0,
      parameters: params,
      warnings: _asStringList(quality['warnings']),
      limitations: _asStringList(quality['limitations']),
      upstreamAnalysisStatus: _asString(quality['upstream_analysis_status']),
      clinicalAnalysisAllowed: quality['clinical_analysis_allowed'] == true,
    );
  }

  HybridParameterTrend? findParameter(String parameterId) {
    for (final item in parameters) {
      if (item.parameter == parameterId) return item;
    }
    return null;
  }
}

String? _asString(Object? value) {
  if (value is! String) return null;
  final trimmed = value.trim();
  return trimmed.isEmpty ? null : trimmed;
}

double? _asDouble(Object? value) {
  if (value is num) {
    final d = value.toDouble();
    return d.isFinite ? d : null;
  }
  if (value is String) return double.tryParse(value.trim());
  return null;
}

List<String> _asStringList(Object? value) {
  if (value is! List) return const [];
  return List<String>.unmodifiable(
    value.whereType<String>().map((s) => s.trim()).where((s) => s.isNotEmpty),
  );
}
