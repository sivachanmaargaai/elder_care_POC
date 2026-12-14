import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:elder_care/features/auth/data/repositories/auth_api_repository.dart';
import 'package:elder_care/features/records/data/repositories/lab_report_api_repository.dart';
import 'package:elder_care/features/records/domain/entities/lab_report.dart';
import 'package:elder_care/features/records/presentation/screens/live_lab_report_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'support/auth_api_fakes.dart';

const patient = PatientChoice(
  id: 'owned-profile',
  name: 'Test Patient',
  relationship: 'self',
);
LabPdf pdf() => LabPdf(
  name: 'test.pdf',
  bytes: Uint8List.fromList(ascii.encode('%PDF-1.7\nfictional report')),
);
Map<String, dynamic> reportJson() => {
  'report_name': 'Test panel',
  'report_type': 'blood',
  'report_date': null,
  'laboratory_name': 'Test lab',
  'specimen': null,
  'parameters': [
    {
      'test_name': 'Cholesterol',
      'value_numeric': '164',
      'value_text': null,
      'unit': 'mg/dL',
      'reference_ranges': [
        {'text': '<200', 'high': '200', 'unit': 'mg/dL'},
      ],
      'status': 'normal',
      'standard_test_name': null,
      'standardization_status': 'needs_review',
      'components': [
        {
          'name': 'Example component',
          'value_text': 'Negative',
          'status': 'negative',
        },
      ],
      'review_status': 'needs_review',
      'extraction_confidence': 0.85,
    },
  ],
};
Map<String, dynamic> extracted() => {
  'extraction_id': '00000000-0000-4000-8000-000000000001',
  'patient_profile_id': patient.id,
  'report': reportJson(),
};
Map<String, dynamic> receipt() => {
  'patient_profile_id': patient.id,
  'lab_report_id': 'saved-record',
  'report_name': 'Test panel',
  'results_saved': 1,
};

Future<AuthApiRepository> signedIn(
  Future<http.Response> Function(http.Request) handler,
) async {
  final auth = AuthApiRepository(
    baseUri: Uri.parse('https://example.test/api/v1/'),
    tokenStore: MemoryRefreshTokens(),
    client: MockClient((request) async {
      if (request.url.path.endsWith('/login')) return apiResponse(apiLogin());
      if (request.url.path.endsWith('/me')) return apiResponse(apiUser());
      return handler(request);
    }),
  );
  await auth.signInWithPassword(
    mobileNumber: '9000000001',
    password: 'ExamplePassword123',
  );
  return auth;
}

Future<void> tap(WidgetTester tester, String text) async {
  final finder = find.text(text).last;
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  test('PDF signature and size are validated', () {
    expect(
      () =>
          LabPdf(name: 'fake.pdf', bytes: Uint8List.fromList([1, 2, 3, 4, 5])),
      throwsFormatException,
    );
    expect(
      () => LabPdf(name: 'fake.txt', bytes: pdf().bytes),
      throwsFormatException,
    );
    final large = Uint8List(LabPdf.maxBytes + 1)
      ..setAll(0, ascii.encode('%PDF-'));
    expect(
      () => LabPdf(name: 'large.pdf', bytes: large),
      throwsFormatException,
    );
  });

  test(
    'Collapsed result values and unknown dates are validated without inventing data',
    () {
      final report = ExtractedLabReport.fromJson(reportJson());
      report.validateForSave();
      expect(report.data['report_date'], isNull);
      report.parameters.first['value_numeric'] = 'not a number';
      expect(report.validateForSave, throwsFormatException);
      report.parameters.first['value_numeric'] = null;
      report.data['report_date'] = '2026-02-31';
      expect(report.validateForSave, throwsFormatException);
    },
  );

  test('Report corrections are tracked', () {
    final extracted = ExtractedLabReport.fromJson(reportJson());
    expect(extracted.hasEdits, isFalse);
    extracted.parameters.first['review_status'] = 'reviewed';
    expect(extracted.hasEdits, isTrue);
    extracted.parameters.first['review_status'] = 'needs_review';
    expect(extracted.hasEdits, isFalse);
  });

  test(
    'Extraction and confirmation send original PDF and preserve complete report',
    () async {
      var confirmations = 0;
      final auth = await signedIn((request) async {
        expect(request.headers['Authorization'], 'Bearer access-1');
        expect(
          request.headers['content-type'],
          startsWith('multipart/form-data; boundary='),
        );
        expect(request.body, contains('name="patient_profile_id"'));
        expect(request.body, contains(patient.id));
        expect(request.body, contains('filename="test.pdf"'));
        expect(request.body, contains('%PDF-1.7'));
        if (request.url.path.endsWith('/extract')) {
          return apiResponse(extracted());
        }
        confirmations++;
        expect(request.body, contains('name="extraction_id"'));
        expect(request.body, contains(extracted()['extraction_id'] as String));
        expect(request.body, contains('"value_numeric":"164"'));
        expect(request.body, contains('"review_status":"needs_review"'));
        expect(request.body, contains('"reference_ranges":[{"text":"<200"'));
        expect(
          request.body,
          contains('"components":[{"name":"Example component"'),
        );
        expect(request.body, contains('"report_date":null'));
        return apiResponse(receipt());
      });
      addTearDown(auth.dispose);
      final repository = LabReportApiRepository(auth);
      final report = await repository.extract(patient, pdf());
      expect(report.hasEdits, isFalse);
      expect(
        (await repository.confirm(patient, pdf(), report)).id,
        'saved-record',
      );
      expect(confirmations, 1);
    },
  );

  for (final evicted in [false, true]) {
    test('Reuse upload and recover only on explicit cache miss ($evicted)', () async {
      var confirmations = 0;
      final auth = await signedIn((request) async {
        if (request.url.path.endsWith('/extract')) {
          expect(request.body, contains('%PDF-1.7'));
          return apiResponse({...extracted(), 'can_confirm_without_file': true});
        }
        confirmations++;
        expect(request.body, contains('"value_numeric":"165"'));
        if (confirmations == 1) {
          expect(request.body, isNot(contains('filename="test.pdf"')));
          if (evicted) return apiResponse({'detail': 'Original required'}, 428);
        } else {
          expect(request.body, contains('%PDF-1.7'));
        }
        return apiResponse(receipt());
      });
      addTearDown(auth.dispose);
      final repository = LabReportApiRepository(auth);
      final report = await repository.extract(patient, pdf());
      report.parameters.first['value_numeric'] = '165';
      await repository.confirm(patient, pdf(), report);
      expect(confirmations, evicted ? 2 : 1);
    });
  }

  test('Edited report is submitted for confirmation', () async {
    var confirmations = 0;
    final auth = await signedIn((request) async {
      if (request.url.path.endsWith('/extract')) {
        return apiResponse(extracted());
      }
      confirmations++;
      expect(request.body, contains('"value_numeric":"165"'));
      return apiResponse(receipt());
    });
    addTearDown(auth.dispose);
    final repository = LabReportApiRepository(auth);
    final report = await repository.extract(patient, pdf());
    report.parameters.first['value_numeric'] = '165';
    expect(
      (await repository.confirm(patient, pdf(), report)).id,
      'saved-record',
    );
    expect(confirmations, 1);
  });

  test(
    'AWS report list loads metadata and fetches results on demand',
    () async {
      var testReads = 0;
      final auth = await signedIn((request) async {
        if (request.url.path.endsWith('/patient-profiles/')) {
          return apiResponse([
            {
              'id': patient.id,
              'full_name': patient.name,
              'relationship_type': 'self',
            },
          ]);
        }
        if (request.url.path.endsWith('/lab-reports/')) {
          return apiResponse([
            {
              'id': 'saved-record',
              'patient_profile_id': patient.id,
              'report_name': 'Test panel',
              'report_type': 'blood',
              'laboratory_name': 'Test lab',
              'report_date': '2026-12-02',
              'original_filename': 'test.pdf',
              'mime_type': 'application/pdf',
              'created_at': '2026-12-03T08:00:00Z',
            },
          ]);
        }
        if (request.url.path.endsWith('/lab-reports/saved-record/tests')) {
          testReads++;
          return apiResponse([
            {
              'test_name': 'Cholesterol',
              'value_numeric': '164',
              'unit': 'mg/dL',
            },
          ]);
        }
        throw StateError('Unexpected request: ${request.url}');
      });
      addTearDown(auth.dispose);
      final repository = LabReportApiRepository(auth);
      final records = await repository.fetchRecords();
      expect(records.single.patientName, patient.name);
      expect(records.single.title, 'Test panel');
      expect(records.single.reportDate, DateTime(2026, 12, 2));
      expect(testReads, 0);
      expect(
        (await repository.fetchReportTests(
          records.single.id,
        )).single['test_name'],
        'Cholesterol',
      );
      expect(testReads, 1);
    },
  );

  test(
    '401 rebuilds multipart with rotated token, server failures are not retried',
    () async {
      var uploads = 0;
      final auth = await signedIn((request) async {
        if (request.url.path.endsWith('/refresh')) {
          return apiResponse(apiTokens(2));
        }
        uploads++;
        if (uploads == 1) return apiResponse({'detail': 'Expired'}, 401);
        expect(request.headers['Authorization'], 'Bearer access-2');
        expect(request.body, contains('%PDF-1.7'));
        return apiResponse({'detail': 'Provider failed'}, 502);
      });
      addTearDown(auth.dispose);
      await expectLater(
        LabReportApiRepository(auth).extract(patient, pdf()),
        throwsA(isA<LabRequestException>()),
      );
      expect(uploads, 2);
    },
  );

  test('Unknown confirmation outcome is not automatically retried', () async {
    var calls = 0;
    final auth = await signedIn((request) async {
      calls++;
      throw TimeoutException('Simulated lost confirmation');
    });
    addTearDown(auth.dispose);
    await expectLater(
      LabReportApiRepository(auth).confirm(
        patient,
        pdf(),
        ExtractedLabReport.fromJson(
          reportJson(),
          extractionId: extracted()['extraction_id'] as String,
        ),
      ),
      throwsA(
        isA<LabRequestException>().having(
          (e) => e.saveUncertain,
          'save uncertain',
          true,
        ),
      ),
    );
    expect(calls, 1);
  });

  testWidgets('Real patient, PDF, extraction, review and single save receipt', (
    tester,
  ) async {
    var confirmations = 0;
    final auth = await signedIn((request) async {
      if (request.url.path.endsWith('/patient-profiles/')) {
        return apiResponse([
          {'id': patient.id, 'full_name': patient.name, 'relationship': 'self'},
        ]);
      }
      if (request.url.path.endsWith('/extract')) {
        return apiResponse(extracted());
      }
      confirmations++;
      expect(request.body, contains('"value_numeric":"165"'));
      expect(request.body, contains('"review_status":"needs_review"'));
      return apiResponse(receipt());
    });
    addTearDown(auth.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: LiveLabReportScreen(
          repository: LabReportApiRepository(auth),
          pickPdf: () async => pdf(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Test Patient (self)'), findsOneWidget);
    await tap(tester, 'Browse Files');
    expect(find.text('test.pdf'), findsOneWidget);
    await tap(tester, 'Upload & Continue');
    expect(find.text('Report ready for review'), findsOneWidget);
    expect(find.text('Cholesterol'), findsOneWidget);
    await tap(tester, 'Cholesterol');
    await tester.enterText(
      find.byKey(const ValueKey('result/value_numeric')),
      '165',
    );
    await tap(tester, 'Save changes');
    final confirm = find.widgetWithText(FilledButton, 'Confirm & Save Record');
    expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
    await tap(
      tester,
      'I checked the extraction and my corrections against the original document.',
    );
    await tap(tester, 'Confirm & Save Record');
    expect(find.text('Report saved successfully'), findsOneWidget);
    expect(find.text('saved-record'), findsOneWidget);
    expect(confirmations, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Missing profile endpoint gives retry, no sample patients', (
    tester,
  ) async {
    final auth = await signedIn(
      (request) async => apiResponse({'detail': 'Not Found'}, 404),
    );
    addTearDown(auth.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: LiveLabReportScreen(repository: LabReportApiRepository(auth)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('latest backend profile API'), findsOneWidget);
    expect(find.text('Reload profiles'), findsOneWidget);
    expect(find.text('Father'), findsNothing);
  });
}
