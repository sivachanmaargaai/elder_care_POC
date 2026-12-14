import 'dart:async';
import 'dart:convert';
import 'package:elder_care/app/theme/app_theme.dart';
import 'package:elder_care/features/records/domain/entities/lab_report.dart';
import 'package:elder_care/features/records/data/repositories/lab_report_api_repository.dart';
import 'package:elder_care/features/records/presentation/screens/live_lab_report_screen.dart';
import 'package:elder_care/features/records/presentation/widgets/lab_document_preview.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'live_lab_report_test.dart' as fixtures;
import 'support/auth_api_fakes.dart';

void main() {
  for (final image in [false, true]) {
    testWidgets(
      'Scanning and review tabs preserve edits for ${image ? "image" : "PDF"}',
      (tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final document = image
            ? LabDocument(
                name: 'photo.png',
                bytes: base64Decode(
                  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
                ),
              )
            : fixtures.pdf();
        final response = Completer<http.Response>();
        var extractions = 0;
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
          extractions++;
          return response.future;
        });
        addTearDown(auth.dispose);
        await tester.pumpWidget(
          MaterialApp(
            theme: image ? AppTheme.darkTheme : AppTheme.lightTheme,
            home: LiveLabReportScreen(
              repository: LabReportApiRepository(auth),
              pickPdf: () async => document,
              previewBuilder: (_, selected) {
                expect(identical(selected, document), isTrue);
                return Text('Local ${selected.fileType} preview');
              },
            ),
          ),
        );
        await tester.pumpAndSettle();
        await fixtures.tap(tester, 'Browse Files');
        await tester.tap(find.text('Upload & Continue'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        expect(
          find.text(image ? 'Analysing your image' : 'Analysing your PDF'),
          findsOneWidget,
        );
        expect(find.byType(LabDocumentScan), findsOneWidget);
        expect(find.text('Local ${document.fileType} preview'), findsOneWidget);
        expect(extractions, 1);
        response.complete(apiResponse(fixtures.extracted()));
        await tester.pumpAndSettle();
        expect(find.byType(LabDocumentScan), findsNothing);
        await fixtures.tap(tester, 'Cholesterol');
        final field = find
            .widgetWithText(TextFormField, 'Numeric result')
            .first;
        await tester.ensureVisible(field);
        await tester.enterText(field, '165');
        await fixtures.tap(tester, 'Save changes');
        await fixtures.tap(tester, 'Original Document');
        expect(find.text('Local ${document.fileType} preview'), findsOneWidget);
        await fixtures.tap(tester, 'Open full screen');
        expect(
          find.text(image ? 'Original image' : 'Original PDF'),
          findsOneWidget,
        );
        await tester.tap(find.byTooltip('Close preview'));
        await tester.pumpAndSettle();
        await fixtures.tap(tester, 'Extracted Results');
        expect(find.text('165 mg/dL'), findsOneWidget);
        final confirm = find.widgetWithText(
          FilledButton,
          'Confirm & Save Record',
        );
        expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
        await fixtures.tap(
          tester,
          'I checked the extraction and my corrections against the original document.',
        );
        await fixtures.tap(tester, 'Original Document');
        expect(tester.widget<FilledButton>(confirm).onPressed, isNotNull);
        expect(extractions, 1);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
