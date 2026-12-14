import 'dart:convert';

import 'package:elder_care/app/theme/app_theme.dart';
import 'package:elder_care/features/records/data/repositories/lab_report_api_repository.dart';
import 'package:elder_care/features/records/presentation/screens/live_health_insights_screen.dart';
import 'package:elder_care/features/records/presentation/screens/live_health_records_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'live_lab_report_test.dart' as fixtures;
import 'support/auth_api_fakes.dart';

Map<String, dynamic> _sampleAnalysisJson() => {
  'schema_version': '1.0',
  'analysis_status': 'completed',
  'analysis_mode': 'synthetic_poc',
  'is_synthetic': true,
  'analysis_context': {
    'analysis_type': 'lipid_profile',
    'start_date': '2026-10-05',
    'end_date': '2026-12-02',
    'latest_report_date': '2026-12-02',
    'duration_days': 58,
    'total_reports': 6,
    'reports_analyzed': 6,
  },
  'overall_summary': {
    'total_parameters': 7,
    'available_parameters': 7,
    'within_desired_reference_count': 5,
    'outside_desired_reference_count': 2,
    'missing_parameter_count': 0,
  },
  'parameter_analysis': [
    {
      'parameter': 'ldl_cholesterol',
      'display_name': 'LDL Cholesterol',
      'unit': 'mg/dL',
      'availability_status': 'available',
      'total_readings': 2,
      'first_reading': 177,
      'previous_reading': 143,
      'latest_reading': 112,
      'latest_reading_date': '2026-12-02',
      'overall_change_percent': -36.72,
      'recent_change_percent': -21.68,
      'overall_direction': 'Decreasing',
      'trend_pattern': 'Fluctuating',
      'current_classification': 'Above Desirable',
      'configured_reference_range': '<100 mg/dL',
      'requires_attention': true,
      'historical_readings': [
        {
          'date': '2026-10-05',
          'value': 177,
          'unit': 'mg/dL',
          'classification': 'High',
          'laboratory_name': 'Sample Lab A',
          'requires_attention': true,
        },
        {
          'date': '2026-12-02',
          'value': 112,
          'unit': 'mg/dL',
          'classification': 'Above Desirable',
          'laboratory_name': 'Sample Lab B',
          'requires_attention': true,
        },
      ],
    },
    {
      'parameter': 'total_cholesterol_hdl_ratio',
      'display_name': 'TC/HDL Ratio',
      'unit': 'Ratio',
      'availability_status': 'available',
      'total_readings': 2,
      'first_reading': 7.0,
      'previous_reading': 4.5,
      'latest_reading': 3.5,
      'latest_reading_date': '2026-12-02',
      'overall_change_percent': -50.0,
      'recent_change_percent': -22.22,
      'overall_direction': 'Decreasing',
      'trend_pattern': 'Fluctuating',
      'current_classification': 'Within Reference Range',
      'configured_reference_range': '<5 Ratio',
      'requires_attention': false,
      'historical_readings': [
        {
          'date': '2026-10-05',
          'value': 7.0,
          'unit': 'Ratio',
          'classification': 'Above Reference Range',
          'laboratory_name': 'Sample Lab A',
          'requires_attention': true,
        },
        {
          'date': '2026-12-02',
          'value': 3.5,
          'unit': 'Ratio',
          'classification': 'Within Reference Range',
          'laboratory_name': 'Sample Lab B',
          'requires_attention': false,
        },
      ],
    },
  ],
  'data_quality': {
    'upstream_analysis_status': 'ready',
    'clinical_analysis_allowed': false,
    'warnings': ['Synthetic testing sample.'],
    'limitations': ['Configured reference categories are general references.'],
  },
};

Map<String, dynamic> _sampleSummaryJson() => {
  'schema_version': '1.0',
  'summary_status': 'synthetic_test_only',
  'analysis_status': 'completed',
  'analysis_mode': 'synthetic_poc',
  'is_synthetic': true,
  'ready_for_synthetic_llm_test': true,
  'ready_for_patient_facing_llm': false,
  'model_used': 'gpt-6-luna',
  'warnings': ['Laboratory reference-range units are missing for some readings.'],
  'limitations': ['Synthetic data intended for software testing only.'],
  'blocked_reason': null,
  'summary': {
    'latest_report_date': '2026-12-02',
    'headline':
        'Most cholesterol results improved, while LDL cholesterol remains above its limit.',
    'overall_overview':
        'Across six reports from October 5 to December 2, 2026, overall cholesterol balance moved in a positive direction.',
    'need_focus': [
      {
        'parameter': 'ldl_cholesterol',
        'display_name': 'LDL Cholesterol',
        'latest_report_date': '2026-12-02',
        'latest_value': '112 mg/dL',
        'previous_value': '143 mg/dL',
        'first_value': '177 mg/dL',
        'change_summary': '-31 mg/dL (-21.68%) since the previous report',
        'overall_change_summary': '-65 mg/dL (-36.72%) from the first reading',
        'reference_range': '<100 mg/dL',
        'current_classification': 'Above Desirable',
        'point':
            'LDL cholesterol fell from 177 mg/dL on October 5, 2026 to 112 mg/dL on December 2. It decreased 21.68% since your previous test and 36.72% overall, though it stays above 100 mg/dL.',
        'ratio_context_note': null,
      },
    ],
    'normal': [
      {
        'parameter': 'total_cholesterol_hdl_ratio',
        'display_name': 'TC/HDL Ratio',
        'latest_report_date': '2026-12-02',
        'latest_value': '3.5',
        'previous_value': '4.5',
        'first_value': '7.0',
        'change_summary': '-1.0 (-22.22%) since the previous report',
        'overall_change_summary': '-3.5 (-50%) from the first reading',
        'reference_range': '<5 Ratio',
        'current_classification': 'Within Reference Range',
        'point':
            'The total-cholesterol-to-HDL ratio fell from 7.0 to 3.5 overall, decreasing 22.22% since the previous test and 50.0% since the first reading.',
        'ratio_context_note':
            'This category applies only to the ratio and does not determine overall heart health.',
      },
    ],
    'combined_findings': {
      'latest_report_findings': [
        'On December 2, 2026, LDL cholesterol remained above its general reference limit.',
      ],
      'earlier_resolved_findings': [
        'Total cholesterol and LDL were both elevated on October 5, 2026; total cholesterol is now back within range.',
      ],
      'persistent_findings': [
        'LDL remained above its listed reference limit on October 5 and December 2, 2026.',
      ],
    },
    'data_gaps_and_limitations': [
      'All configured parameters had readings available; none were missing.',
    ],
    'questions_for_doctor': [
      'What target range for LDL cholesterol fits my overall health history?',
    ],
    'reference_sources': [
      'Mayo Clinic Laboratories: https://www.mayocliniclabs.com/api/sitecore/testcatalog/TestCatalogSetupPDF?testid=616696',
    ],
    'disclaimer':
        'Informational summary only; not approved for patient-facing clinical diagnosis.',
  },
};

Map<String, dynamic> _blockedSummaryJson() => {
  'schema_version': '1.0',
  'summary_status': 'blocked',
  'analysis_status': 'blocked',
  'analysis_mode': 'standard',
  'is_synthetic': true,
  'ready_for_synthetic_llm_test': false,
  'ready_for_patient_facing_llm': false,
  'model_used': null,
  'warnings': ['Upstream report dates and standardization require review.'],
  'limitations': [],
  'blocked_reason':
      'Analytical findings are not verified/ready for LLM summarization.',
  'summary': null,
};

void main() {
  test(
    'Repository builds history query params and decodes analysis and summary',
    () async {
      Uri? capturedAnalysisUri;
      Uri? capturedSummaryUri;
      Map<String, dynamic>? postedAnalysisBody;
      Map<String, dynamic>? postedBody;

      final auth = await fixtures.signedIn((request) async {
        if (request.url.path.endsWith('/hybrid-analysis')) {
          if (request.method == 'POST') {
            postedAnalysisBody =
                jsonDecode(request.body) as Map<String, dynamic>;
          } else {
            capturedAnalysisUri = request.url;
          }
          return apiResponse(_sampleAnalysisJson());
        }
        if (request.url.path.endsWith('/hybrid-summary')) {
          if (request.method == 'POST') {
            postedBody = jsonDecode(request.body) as Map<String, dynamic>;
          } else {
            capturedSummaryUri = request.url;
          }
          return apiResponse(_sampleSummaryJson());
        }
        return apiResponse({'detail': 'Not found'}, 404);
      });
      addTearDown(auth.dispose);

      final repo = LabReportApiRepository(auth);
      final analysis = await repo.fetchHybridAnalysis(
        fixtures.patient.id,
        startDate: '2026-10-01',
        endDate: '2026-12-09',
        poc: true,
      );
      expect(analysis.reportsAnalyzed, 6);
      expect(analysis.parameters.length, 2);
      expect(capturedAnalysisUri?.queryParameters['poc'], 'true');
      expect(
        capturedAnalysisUri?.queryParameters['patient_profile_id'],
        fixtures.patient.id,
      );

      final summary = await repo.fetchHybridSummary(
        fixtures.patient.id,
        poc: true,
      );
      expect(summary.isBlocked, isFalse);
      expect(summary.summary?.needFocus.length, 1);
      expect(summary.summary?.normal.length, 1);
      expect(capturedSummaryUri?.queryParameters['poc'], 'true');

      final postedSummary = await repo.generateHybridSummaryFromPayload({
        'patient_profile_id': fixtures.patient.id,
      }, poc: true);
      expect(postedSummary.modelUsed, 'gpt-6-luna');
      expect(postedBody?['patient_profile_id'], fixtures.patient.id);

      final postedAnalysis = await repo.generateHybridAnalysisFromPayload({
        'patient_profile_id': fixtures.patient.id,
      }, poc: true);
      expect(postedAnalysis.reportsAnalyzed, 6);
      expect(postedAnalysisBody?['patient_profile_id'], fixtures.patient.id);
    },
  );

  for (final dark in [false, true]) {
    testWidgets(
      'Health Insights screen renders Need Focus, Normal, Combined Findings, and History in ${dark ? 'dark' : 'light'} narrow layout',
      (tester) async {
        tester.view.physicalSize = const Size(320, 760);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        var requests = 0;
        final auth = await fixtures.signedIn((request) async {
          requests++;
          expect(request.url.path, endsWith('/hybrid-summary'));
          expect(request.url.queryParameters['include_analysis'], 'true');
          return apiResponse({
            ..._sampleSummaryJson(),
            'analysis': _sampleAnalysisJson(),
          });
        });
        addTearDown(auth.dispose);

        await tester.pumpWidget(
          MaterialApp(
            theme: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
            home: LiveHealthInsightsScreen(
              repository: LabReportApiRepository(auth),
              patient: fixtures.patient,
              initialPocMode: true,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(requests, 1);
        expect(find.textContaining('Most cholesterol results improved'), findsOneWidget);
        expect(find.text('1 within range'), findsOneWidget);
        expect(find.text('1 need focus'), findsOneWidget);

        await tester.scrollUntilVisible(
          find.text('LDL Cholesterol'),
          250,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('Needs Focus (1)'), findsOneWidget);
        expect(find.text('LDL Cholesterol'), findsOneWidget);
        expect(find.text('112 mg/dL'), findsOneWidget);

        await tester.scrollUntilVisible(
          find.text('View 2-report history & trend').first,
          120,
          scrollable: find.byType(Scrollable).first,
        );
        final historyToggle = find.text('View 2-report history & trend').first;
        await tester.ensureVisible(historyToggle);
        await tester.pumpAndSettle();
        await tester.tap(historyToggle);
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.text('Sample Lab A'),
          120,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('Sample Lab A'), findsOneWidget);

        await tester.scrollUntilVisible(
          find.text('TC/HDL Ratio'),
          250,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('Within Normal Range (1)'), findsOneWidget);
        expect(find.text('TC/HDL Ratio'), findsOneWidget);

        await tester.scrollUntilVisible(
          find.text('What target range for LDL cholesterol fits my overall health history?'),
          250,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('Questions for Your Doctor'), findsOneWidget);
        expect(
          find.text('What target range for LDL cholesterol fits my overall health history?'),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'Blocked summary allows retrying in POC mode and Records opens Health Summary',
    (tester) async {
      var summaryCalls = 0;
      final auth = await fixtures.signedIn((request) async {
        if (request.url.path.endsWith('/patient-profiles/')) {
          return apiResponse([
            {
              'id': fixtures.patient.id,
              'full_name': fixtures.patient.name,
              'relationship': 'self',
            },
          ]);
        }
        if (request.url.path.endsWith('/lab-reports/')) {
          return apiResponse([]);
        }
        if (request.url.path.endsWith('/hybrid-summary')) {
          summaryCalls++;
          final isPoc = request.url.queryParameters['poc'] == 'true';
          return apiResponse(
            isPoc ? _sampleSummaryJson() : _blockedSummaryJson(),
          );
        }
        if (request.url.path.endsWith('/hybrid-analysis')) {
          return apiResponse(_sampleAnalysisJson());
        }
        return apiResponse({'detail': 'Unexpected'}, 404);
      });
      addTearDown(auth.dispose);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: LiveHealthRecordsScreen(
            repository: LabReportApiRepository(auth),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('View Health Summary'), findsOneWidget);
      await fixtures.tap(tester, 'View Health Summary');

      expect(summaryCalls, 1);
      expect(find.text('Summary Waiting for Verified Data'), findsOneWidget);
      expect(find.text('Retry in POC Mode'), findsOneWidget);

      await fixtures.tap(tester, 'Retry in POC Mode');
      expect(summaryCalls, 2);
      await tester.scrollUntilVisible(
        find.text('Needs Focus (1)'),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Needs Focus (1)'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
