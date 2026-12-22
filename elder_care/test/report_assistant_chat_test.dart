import 'dart:convert';

import 'package:elder_care/app/theme/app_theme.dart';
import 'package:elder_care/features/dashboard/data/repositories/dashboard_mock_repository.dart';
import 'package:elder_care/features/dashboard/presentation/screens/family_dashboard_screen.dart';
import 'package:elder_care/features/records/data/repositories/lab_report_api_repository.dart';
import 'package:elder_care/features/records/domain/entities/report_chat.dart';
import 'package:elder_care/features/records/presentation/screens/live_health_insights_screen.dart';
import 'package:elder_care/features/records/presentation/screens/live_health_records_screen.dart';
import 'package:elder_care/features/records/presentation/screens/report_assistant_screen.dart';
import 'package:elder_care/shared/widgets/app_bottom_navigation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'live_lab_report_test.dart' as fixtures;
import 'support/auth_api_fakes.dart';

Map<String, dynamic> _readySummaryResponse() => {
  'summary_status': 'completed',
  'analysis_status': 'completed',
  'analysis_mode': 'synthetic_poc',
  'is_synthetic': true,
  'ready_for_synthetic_llm_test': true,
  'ready_for_patient_facing_llm': false,
  'summary': {
    'latest_report_date': '2026-12-11',
    'headline': 'LDL Cholesterol stays above desirable.',
    'overall_overview': 'Three reports from 2026-12-10 and 2026-12-11 reviewed.',
    'normal': [],
    'need_focus': [],
    'combined_findings': {},
    'data_gaps_and_limitations': [],
    'questions_for_doctor': ['Should my 103 mg/dL LDL be rechecked soon?'],
    'reference_sources': [],
    'disclaimer': 'Educational summary only.',
  },
};

void main() {
  test('askReportAssistant sends capped history, poc flag, and parses reply', () async {
    late http.Request captured;
    final auth = await fixtures.signedIn((request) async {
      captured = request;
      return apiResponse({
        'reply': 'Your latest LDL on 2026-12-11 was 103 mg/dL.',
        'suggested_questions': [
          'Why is my LDL 103 mg/dL marked Above Desirable?',
          'How did my HDL change?',
        ],
        'is_out_of_scope': false,
      });
    });
    final repo = LabReportApiRepository(auth);

    final history = [
      for (var i = 0; i < 8; i++)
        ChatHistoryTurn(
          role: i.isEven ? ReportChatRole.user : ReportChatRole.assistant,
          content: 'turn-$i',
        ),
    ];

    final reply = await repo.askReportAssistant(
      patientProfileId: fixtures.patient.id,
      message: '  What is my latest LDL?  ',
      history: history,
      poc: true,
    );

    expect(captured.method, 'POST');
    expect(captured.url.path, '/api/v1/chat/report-assistant');
    final body = jsonDecode(captured.body) as Map<String, dynamic>;
    expect(body['patient_profile_id'], fixtures.patient.id);
    expect(body['message'], 'What is my latest LDL?');
    expect(body['poc'], isTrue);
    final sentHistory = body['history'] as List<dynamic>;
    expect(sentHistory.length, 6);
    expect(sentHistory.first['content'], 'turn-2');
    expect(sentHistory.last['content'], 'turn-7');

    expect(reply.isOutOfScope, isFalse);
    expect(reply.reply, 'Your latest LDL on 2026-12-11 was 103 mg/dL.');
    expect(reply.suggestedQuestions.length, 2);
  });

  test('askReportAssistant preserves 404 and 422 backend details', () async {
    final noReportAuth = await fixtures.signedIn(
      (_) async => apiResponse({
        'detail': 'No analyzed laboratory reports found for this patient profile.',
      }, 404),
    );
    final noReportRepo = LabReportApiRepository(noReportAuth);

    await expectLater(
      noReportRepo.askReportAssistant(
        patientProfileId: fixtures.patient.id,
        message: 'What is my HDL?',
      ),
      throwsA(
        isA<ReportChatException>()
            .having((e) => e.isNoReports, 'isNoReports', isTrue)
            .having(
              (e) => e.message,
              'message',
              'No analyzed laboratory reports found for this patient profile.',
            ),
      ),
    );

    final unverifiedAuth = await fixtures.signedIn(
      (_) async => apiResponse({
        'detail':
            'Analyzed laboratory reports are not verified/ready for chat yet.',
      }, 422),
    );
    final unverifiedRepo = LabReportApiRepository(unverifiedAuth);

    await expectLater(
      unverifiedRepo.askReportAssistant(
        patientProfileId: fixtures.patient.id,
        message: 'What is my HDL?',
      ),
      throwsA(
        isA<ReportChatException>()
            .having((e) => e.isNotVerified, 'isNotVerified', isTrue),
      ),
    );
  });

  testWidgets(
    'Center AI dock button floats above bottom bar and drives interactive chat sheet',
    (tester) async {
      tester.view.physicalSize = const Size(375, 667);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      var chatTurn = 0;
      final recordedPayloads = <Map<String, dynamic>>[];

      final auth = await fixtures.signedIn((request) async {
        if (request.url.path.endsWith('/hybrid-summary')) {
          return apiResponse(_readySummaryResponse());
        }
        if (request.url.path.endsWith('/hybrid-analysis')) {
          return apiResponse({'analysis_status': 'completed'});
        }
        if (request.url.path.endsWith('/chat/report-assistant')) {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          recordedPayloads.add(body);
          chatTurn++;
          if (chatTurn == 1) {
            return apiResponse({
              'reply': 'Your latest LDL is 103 mg/dL on 2026-12-11.',
              'suggested_questions': ['How did HDL change across reports?'],
              'is_out_of_scope': false,
            });
          }
          return apiResponse({
            'reply':
                'I can only answer questions related to your uploaded lab reports and health summary.',
            'suggested_questions': ['How did HDL change across reports?'],
            'is_out_of_scope': true,
          });
        }
        return apiResponse([]);
      });
      final repo = LabReportApiRepository(auth);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: LiveHealthInsightsScreen(
            repository: repo,
            patient: fixtures.patient,
            initialPocMode: true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final dockFinder = find.byKey(
        const ValueKey('report_assistant_dock_button'),
      );
      expect(dockFinder, findsOneWidget);

      final dockRect = tester.getRect(dockFinder);
      final navRect = tester.getRect(find.byType(BottomAppBar));
      // Compact pop-up orb is docked centered inside the BottomAppBar notch
      expect((dockRect.center.dx - navRect.center.dx).abs(), lessThan(2.0));
      expect(dockRect.top, lessThan(navRect.top));
      expect(tester.takeException(), isNull);

      await tester.tap(dockFinder);
      await tester.pumpAndSettle();

      expect(find.byType(ReportAssistantScreen), findsOneWidget);
      expect(
        find.text('Should my 103 mg/dL LDL be rechecked soon?'),
        findsOneWidget,
      );

      // Tap suggested starter chip
      await tester.tap(find.text('Should my 103 mg/dL LDL be rechecked soon?'));
      await tester.pumpAndSettle();

      expect(
        find.text('Your latest LDL is 103 mg/dL on 2026-12-11.'),
        findsOneWidget,
      );
      expect(find.text('How did HDL change across reports?'), findsOneWidget);

      // Send an out-of-scope follow-up question
      await tester.enterText(
        find.byType(TextField),
        'What is the weather in Chennai?',
      );
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pumpAndSettle();

      expect(find.text('Report-only boundary'), findsOneWidget);
      expect(recordedPayloads.length, 2);
      expect(recordedPayloads[1]['poc'], isTrue);
      expect((recordedPayloads[1]['history'] as List).length, 2);
    },
  );

  testWidgets(
    'Chat sheet offers Retry in POC Mode when backend returns 422 unverified',
    (tester) async {
      final recordedPocs = <bool>[];
      final auth = await fixtures.signedIn((request) async {
        if (request.url.path.endsWith('/chat/report-assistant')) {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          final poc = body['poc'] as bool;
          recordedPocs.add(poc);
          if (!poc) {
            return apiResponse({
              'detail':
                  'Analyzed laboratory reports are not verified/ready for chat yet.',
            }, 422);
          }
          return apiResponse({
            'reply': 'Verified synthetic preview answer.',
            'suggested_questions': ['Check HDL trend'],
            'is_out_of_scope': false,
          });
        }
        return apiResponse([]);
      });
      final repo = LabReportApiRepository(auth);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: ReportAssistantScreen(
            repository: repo,
            initialPatient: fixtures.patient,
          ),
        ),
      );

      await tester.enterText(find.byType(TextField), 'Check my latest LDL');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pumpAndSettle();

      expect(find.text('Retry in POC Mode'), findsOneWidget);
      await tester.tap(find.text('Retry in POC Mode'));
      await tester.pumpAndSettle();

      expect(find.text('Verified synthetic preview answer.'), findsOneWidget);
      expect(recordedPocs, [false, true]);
    },
  );

  testWidgets(
    'Center dock button renders on LiveHealthRecordsScreen and live FamilyDashboardScreen',
    (tester) async {
      final auth = await fixtures.signedIn((request) async {
        if (request.url.path.endsWith('/patient-profiles/')) {
          return apiResponse([
            {
              'id': fixtures.patient.id,
              'full_name': fixtures.patient.name,
              'relationship_type': fixtures.patient.relationship,
            },
          ]);
        }
        return apiResponse([]);
      });
      final repo = LabReportApiRepository(auth);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: LiveHealthRecordsScreen(repository: repo),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(ReportAssistantDockButton), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: FamilyDashboardScreen(
            repository: const DashboardMockRepository(),
            labReportsRepository: repo,
          ),
        ),
      );
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(find.byType(ReportAssistantDockButton), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
