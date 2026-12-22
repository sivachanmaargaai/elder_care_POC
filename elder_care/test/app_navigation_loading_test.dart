import 'dart:async';
import 'package:elder_care/app/app.dart';
import 'package:elder_care/features/records/domain/entities/lab_report.dart';
import 'package:elder_care/features/records/presentation/screens/live_lab_report_screen.dart';
import 'package:elder_care/features/auth/data/repositories/auth_api_repository.dart';
import 'package:elder_care/features/records/presentation/screens/live_health_records_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'live_lab_report_test.dart' as fixtures;
import 'support/auth_api_fakes.dart';

List<Map<String, dynamic>> profiles() => [
  {
    'id': fixtures.patient.id,
    'full_name': fixtures.patient.name,
    'relationship': 'self',
  },
];
List<Map<String, dynamic>> reports() => [
  {
    'id': 'record-1',
    'patient_profile_id': fixtures.patient.id,
    'original_filename': 'test.pdf',
    'mime_type': 'application/pdf',
    'created_at': '2026-12-04T05:00:00Z',
    'report_name': 'Latest panel',
    'report_type': 'blood',
    'report_date': '2026-12-04',
    'laboratory_name': 'Test lab',
  },
];

Future<void> tab(WidgetTester tester, String label) async {
  await tester.tap(find.descendant(of: find.byType(BottomAppBar), matching: find.text(label)));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'Tabs load lazily, start independent reads together and retain search; cancelling upload avoids reload',
    (tester) async {
      var patientCalls = 0;
      var recordCalls = 0;
      final patients = Completer<http.Response>();
      final refresh = Completer<http.Response>();
      final auth = await fixtures.signedIn((request) async {
        if (request.url.path.endsWith('/auth/patient-profiles/')) {
          patientCalls++;
          return patientCalls == 1 ? patients.future : apiResponse(profiles());
        }
        recordCalls++;
        return recordCalls == 1 ? apiResponse(reports()) : refresh.future;
      });
      await tester.pumpWidget(
        ElderCareApp(useRealAuth: true, authApiRepository: auth),
      );
      await tester.pumpAndSettle();
      expect(find.text('Good morning, Backend User'), findsOneWidget);
      expect(patientCalls, 0);
      await tester.tap(find.descendant(of: find.byType(BottomAppBar), matching: find.text('Records')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(patientCalls, 1);
      expect(
        recordCalls,
        1,
        reason: 'Reports must start before the patient response arrives',
      );
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.textContaining('No records found.'), findsNothing);
      patients.complete(apiResponse(profiles()));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Latest');
      await tester.pumpAndSettle();
      final state = tester.state(find.byType(LiveHealthRecordsScreen));
      await tab(tester, 'Home');
      await tab(tester, 'Records');
      expect(
        identical(tester.state(find.byType(LiveHealthRecordsScreen)), state),
        isTrue,
      );
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller?.text ??
            tester
                .widget<EditableText>(find.byType(EditableText))
                .controller
                .text,
        'Latest',
      );
      expect(patientCalls, 1);
      expect(recordCalls, 1);
      await tester.scrollUntilVisible(
        find.text('Add New Health record'),
        250,
        scrollable: find
            .descendant(
              of: find.byType(ListView),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.drag(find.byType(ListView), const Offset(0, -120));
      await tester.pumpAndSettle();
      await fixtures.tap(tester, 'Add New Health record');
      expect(find.text('Upload Record'), findsOneWidget);
      expect(patientCalls, 1, reason: 'Upload reuses recent owned profiles');
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(recordCalls, 1, reason: 'Cancel must not reload the reports');
      final indicator = tester.state<RefreshIndicatorState>(
        find.byType(RefreshIndicator),
      );
      unawaited(indicator.show());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 100));
      expect(recordCalls, 2);
      expect(
        patientCalls,
        2,
        reason: 'Pull to refresh bypasses the profile cache',
      );
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      refresh.complete(apiResponse({'detail': 'Unavailable'}, 503));
      await tester.pumpAndSettle();
      expect(
        find.text('Unable to refresh. Showing previously loaded records.'),
        findsOneWidget,
      );
      expect(find.text('Latest panel'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('A full page of reports builds only visible rows', (
    tester,
  ) async {
    final auth = await fixtures.signedIn((request) async {
      if (request.url.path.endsWith('/auth/patient-profiles/')) {
        return apiResponse(profiles());
      }
      return apiResponse(
        List.generate(
          100,
          (index) => {
            ...reports().single,
            'id': 'record-$index',
            'report_name': 'Panel $index',
            'created_at': DateTime.utc(2026, 12, 4)
                .subtract(Duration(minutes: index))
                .toIso8601String(),
          },
        ),
      );
    });
    await tester.pumpWidget(
      ElderCareApp(useRealAuth: true, authApiRepository: auth),
    );
    await tester.pumpAndSettle();
    await tab(tester, 'Records');
    expect(find.byType(ListTile).evaluate().length, lessThan(15));
    expect(find.text('Panel 99'), findsNothing);
    await tester.scrollUntilVisible(
      find.text('Panel 99'),
      400,
      maxScrolls: 50,
      scrollable: find
          .descendant(
            of: find.byType(ListView),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    expect(find.text('Panel 99'), findsOneWidget);
    expect(find.byType(ListTile).evaluate().length, lessThan(15));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'A confirmed save refreshes retained Records when the upload route closes',
    (tester) async {
      var reads = 0;
      final auth = await fixtures.signedIn((request) async {
        if (request.url.path.endsWith('/auth/patient-profiles/')) {
          return apiResponse(profiles());
        }
        if (request.url.path.endsWith('/confirm')) {
          return apiResponse(fixtures.receipt());
        }
        reads++;
        return apiResponse(reads == 1 ? [] : reports());
      });
      await tester.pumpWidget(
        ElderCareApp(useRealAuth: true, authApiRepository: auth),
      );
      await tester.pumpAndSettle();
      await tab(tester, 'Records');
      await tester.scrollUntilVisible(
        find.text('Add New Health record'),
        250,
        scrollable: find
            .descendant(
              of: find.byType(ListView),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.drag(find.byType(ListView), const Offset(0, -120));
      await tester.pumpAndSettle();
      await fixtures.tap(tester, 'Add New Health record');
      final repository = tester
          .widget<LiveLabReportScreen>(find.byType(LiveLabReportScreen))
          .repository;
      await repository.confirm(
        fixtures.patient,
        fixtures.pdf(),
        ExtractedLabReport.fromJson(
          fixtures.reportJson(),
          extractionId: fixtures.extracted()['extraction_id'] as String,
        ),
      );
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(reads, 2);
      expect(find.text('Latest panel'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Logout disposes retained tabs and cached profiles; next login loads fresh data',
    (tester) async {
      var patientCalls = 0;
      var recordCalls = 0;
      final AuthApiRepository auth = await fixtures.signedIn((request) async {
        if (request.url.path.endsWith('/logout')) {
          return apiResponse({'message': 'Logged out'});
        }
        if (request.url.path.endsWith('/auth/patient-profiles/')) {
          patientCalls++;
          return apiResponse(profiles());
        }
        recordCalls++;
        return apiResponse(reports());
      });
      await tester.pumpWidget(
        ElderCareApp(useRealAuth: true, authApiRepository: auth),
      );
      await tester.pumpAndSettle();
      await tab(tester, 'Records');
      expect(patientCalls, 1);
      await auth.logout();
      await tester.pumpAndSettle();
      expect(find.text('Welcome back'), findsOneWidget);
      expect(
        find.byType(LiveHealthRecordsScreen, skipOffstage: false),
        findsNothing,
      );
      expect(
        Navigator.of(tester.element(find.text('Welcome back'))).canPop(),
        isFalse,
      );
      await tester.enterText(find.byType(TextFormField).first, '9000000001');
      await tester.enterText(
        find.byType(TextFormField).last,
        'DemoPassword123',
      );
      await fixtures.tap(tester, 'Sign in');
      await tab(tester, 'Records');
      expect(patientCalls, 2);
      expect(recordCalls, 2);
      expect(tester.takeException(), isNull);
    },
  );
}
