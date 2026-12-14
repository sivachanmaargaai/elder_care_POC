import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:elder_care/features/records/data/repositories/lab_report_api_repository.dart';
import 'package:elder_care/features/records/domain/entities/lab_report.dart';
import 'package:elder_care/features/records/presentation/screens/live_lab_report_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'live_lab_report_test.dart' as fixtures;
import 'support/auth_api_fakes.dart';

void main() {
  for (final duplicateOnSave in [false, true]) {
    testWidgets(
      'Duplicate at ${duplicateOnSave ? 'confirmation' : 'extraction'} shows one footer notice',
      (tester) async {
        final auth = await fixtures.signedIn((request) async {
          if (request.url.path.endsWith('/patient-profiles/')) {
            return apiResponse([
              {
                'id': fixtures.patient.id,
                'full_name': fixtures.patient.name,
                'relationship_type': 'self',
              },
            ]);
          }
          if (duplicateOnSave && request.url.path.endsWith('/extract')) {
            return apiResponse(fixtures.extracted());
          }
          return apiResponse({
            'detail': duplicateOnSave
                ? 'This PDF has already been saved.'
                : {
                    'message': 'This PDF has already been saved.',
                    'lab_report_id': 'saved-record',
                  },
          }, 409);
        });
        addTearDown(auth.dispose);
        final repository = LabReportApiRepository(auth);
        await tester.pumpWidget(
          MaterialApp(
            home: LiveLabReportScreen(
              repository: repository,
              pickPdf: () async => fixtures.pdf(),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await fixtures.tap(tester, 'Browse Files');
        await fixtures.tap(tester, 'Upload & Continue');
        if (duplicateOnSave) {
          await fixtures.tap(
            tester,
            'I checked the extraction and my corrections against the original document.',
          );
          await fixtures.tap(tester, 'Confirm & Save Record');
        }
        final notice = find.text('This report has already been uploaded.');
        final footer = tester
            .widget<Scaffold>(find.byType(Scaffold))
            .bottomNavigationBar!;
        expect(notice, findsOneWidget);
        expect(
          find.descendant(of: find.byWidget(footer), matching: notice),
          findsOneWidget,
        );
        expect(find.text('Retry extraction'), findsNothing);
        expect(find.text('Confirm & Save Record'), findsNothing);
        expect(find.textContaining('HTTP 409'), findsNothing);
        expect(repository.recordsRevision, 1);
        if (duplicateOnSave) {
          await fixtures.tap(tester, 'Back to document selection');
        }
        await fixtures.tap(tester, 'Browse Files');
        expect(notice, findsNothing);
        expect(find.text('Upload & Continue'), findsOneWidget);
      },
    );
  }

  for (final replaceFile in [false, true]) {
    testWidgets(
      replaceFile
          ? 'Replacing failed document clears error; cancel keeps draft'
          : 'Retry is manual, retains document, and blocks double requests',
      (tester) async {
        var requests = 0;
        var selections = 0;
        final pending = Completer<http.Response>();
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
          requests++;
          if (requests == 1) return pending.future;
          return apiResponse(fixtures.extracted());
        });
        addTearDown(auth.dispose);
        await tester.pumpWidget(
          MaterialApp(
            home: LiveLabReportScreen(
              repository: LabReportApiRepository(auth),
              pickPdf: () async {
                selections++;
                if (replaceFile && selections == 2) return null;
                return LabDocument(
                  name: selections == 1 ? 'first.pdf' : 'second.pdf',
                  bytes: Uint8List.fromList(ascii.encode('%PDF-1.7 fictional')),
                );
              },
            ),
          ),
        );
        await tester.pumpAndSettle();
        await fixtures.tap(tester, 'Browse Files');
        await tester.tap(find.text('Upload & Continue'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.text('Processing your document…'), findsOneWidget);
        final upload = tester.widget<FilledButton>(
          find.widgetWithText(FilledButton, 'Upload & Continue'),
        );
        expect(upload.onPressed, isNull);
        expect(requests, 1);
        pending.complete(apiResponse({'detail': 'timeout'}, 504));
        await tester.pumpAndSettle();
        expect(find.text('Retry extraction'), findsOneWidget);
        expect(
          find.textContaining('Your document is still selected.'),
          findsOneWidget,
        );
        expect(requests, 1);
        if (replaceFile) {
          await fixtures.tap(tester, 'Browse Files');
          expect(find.text('Retry extraction'), findsOneWidget);
          expect(find.text('first.pdf'), findsOneWidget);
          await fixtures.tap(tester, 'Browse Files');
          expect(find.text('second.pdf'), findsOneWidget);
          expect(find.text('Retry extraction'), findsNothing);
          await fixtures.tap(tester, 'Upload & Continue');
          expect(find.text('Test panel'), findsOneWidget);
        } else {
          await fixtures.tap(tester, 'Retry extraction');
          expect(find.text('first.pdf'), findsOneWidget);
        }
        expect(requests, 2);
        expect(find.text('Report ready for review'), findsOneWidget);
        expect(find.text('Retry extraction'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
