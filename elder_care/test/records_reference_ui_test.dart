import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:elder_care/app/theme/app_theme.dart';
import 'package:elder_care/features/records/data/repositories/lab_report_api_repository.dart';
import 'package:elder_care/features/records/domain/entities/lab_report.dart';
import 'package:elder_care/features/records/presentation/screens/live_health_records_screen.dart';
import 'package:elder_care/features/records/presentation/screens/live_lab_report_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'live_lab_report_test.dart' as fixtures;
import 'support/auth_api_fakes.dart';

Future<void> capture(
  WidgetTester tester,
  GlobalKey boundary,
  String name,
) async {
  if (!const bool.fromEnvironment('CAPTURE_UI')) return;
  await tester.runAsync(() async {
    final image =
        await (boundary.currentContext!.findRenderObject()
                as RenderRepaintBoundary)
            .toImage(pixelRatio: 2);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    final directory = Directory('docs/previews')..createSync(recursive: true);
    File(
      '${directory.path}/$name.png',
    ).writeAsBytesSync(data!.buffer.asUint8List());
    image.dispose();
  });
}

void main() {
  setUpAll(() async {
    const directory = String.fromEnvironment('PREVIEW_FONT_DIR');
    if (directory.isEmpty) return;
    final roboto = FontLoader('Roboto');
    for (final name in [
      'roboto-regular.ttf',
      'roboto-medium.ttf',
      'roboto-bold.ttf',
    ]) {
      roboto.addFont(
        File(
          '$directory/$name',
        ).readAsBytes().then((bytes) => ByteData.sublistView(bytes)),
      );
    }
    await roboto.load();
    final icons = FontLoader('MaterialIcons');
    icons.addFont(
      File(
        '$directory/materialicons-regular.otf',
      ).readAsBytes().then((bytes) => ByteData.sublistView(bytes)),
    );
    await icons.load();
  });
  test('JPEG, JPG and PNG signatures match multipart MIME types', () async {
    for (final extension in ['jpg', 'jpeg', 'png']) {
      final image = LabDocument(
        name: 'report.$extension',
        bytes: Uint8List.fromList(
          extension == 'png'
              ? [137, 80, 78, 71, 13, 10, 26, 10, 0]
              : [255, 216, 255, 0],
        ),
      );
      final auth = await fixtures.signedIn((request) async {
        expect(
          latin1.decode(request.bodyBytes),
          contains('content-type: ${image.mimeType}'),
        );
        expect(
          latin1.decode(request.bodyBytes),
          contains('filename="report.$extension"'),
        );
        return apiResponse(fixtures.extracted());
      });
      await LabReportApiRepository(auth).extract(fixtures.patient, image);
      auth.dispose();
    }
    expect(
      () => LabDocument(name: 'wrong.png', bytes: fixtures.pdf().bytes),
      throwsFormatException,
    );
  });

  for (final dark in [false, true]) {
    testWidgets(
      'Records overview and upload/review fit ${dark ? 'dark' : 'light'} mobile layout',
      (tester) async {
        tester.view.physicalSize = const Size(360, 900);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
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
          if (request.url.path.endsWith('/extract')) {
            return apiResponse(fixtures.extracted());
          }
          return apiResponse([
            {
              'id': 'saved-record',
              'patient_profile_id': fixtures.patient.id,
              'report_name': 'Test panel',
              'report_type': 'blood',
              'laboratory_name': 'Test lab',
              'report_date': null,
              'original_filename': 'Blood_Test_Report.pdf',
              'mime_type': 'application/pdf',
              'created_at': '2026-12-03T08:00:00Z',
            },
          ]);
        });
        addTearDown(auth.dispose);
        final boundary = GlobalKey();
        Widget app(Widget home) => RepaintBoundary(
          key: boundary,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
            home: home,
          ),
        );
        await tester.pumpWidget(
          app(
            LiveHealthRecordsScreen(repository: LabReportApiRepository(auth)),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Health overview'), findsOneWidget);
        expect(find.text('1 record'), findsOneWidget);
        expect(find.text('Test panel'), findsOneWidget);
        await capture(tester, boundary, 'records-${dark ? 'dark' : 'light'}');
        await tester.enterText(find.byType(TextField), 'missing hospital');
        await tester.pumpAndSettle();
        expect(find.text('Test panel'), findsNothing);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
        await tester.pumpWidget(
          app(
            LiveLabReportScreen(
              repository: LabReportApiRepository(auth),
              pickPdf: () async => fixtures.pdf(),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await capture(tester, boundary, 'upload-${dark ? 'dark' : 'light'}');
        await fixtures.tap(tester, 'Browse Files');
        tester.view.viewInsets = const FakeViewPadding(bottom: 220);
        await tester.pumpAndSettle();
        expect(
          tester.getRect(find.text('Upload & Continue')).bottom,
          lessThan(680),
        );
        expect(find.byType(NavigationBar), findsNothing);
        expect(tester.takeException(), isNull);
        tester.view.resetViewInsets();
        await tester.pumpAndSettle();
        await fixtures.tap(tester, 'Upload & Continue');
        final navigationTop = tester.getRect(find.byType(NavigationBar)).top;
        expect(
          tester.getRect(find.text('Confirm & Save Record')).bottom,
          lessThan(navigationTop),
        );
        expect(find.text('Save original document only'), findsNothing);
        expect(find.text('Report ready for review'), findsOneWidget);
        expect(find.text('Cholesterol'), findsOneWidget);
        await capture(tester, boundary, 'review-${dark ? 'dark' : 'light'}');
        expect(
          find.text(
            'Tap a test to correct its values. Check every change against the original document.',
          ),
          findsOneWidget,
        );
        tester.view.physicalSize = const Size(320, 700);
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Back to document selection'));
        await tester.pumpAndSettle();
        final compactNavigation = tester
            .getRect(find.byType(NavigationBar))
            .top;
        expect(
          tester.getRect(find.text('Confirm & Save Record')).bottom,
          lessThan(compactNavigation),
        );
        expect(
          tester.getRect(find.text('Back to document selection')).bottom,
          lessThanOrEqualTo(
            tester
                .getRect(
                  find.widgetWithText(FilledButton, 'Confirm & Save Record'),
                )
                .top,
          ),
        );
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('Hash-bound server does not offer an original-only save', (
    tester,
  ) async {
    var saves = 0;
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
      if (request.url.path.endsWith('/extract')) {
        return apiResponse(fixtures.extracted());
      }
      expect(request.body, contains('"parameters":[]'));
      expect(request.body, contains('"report_date":null'));
      saves++;
      return apiResponse({...fixtures.receipt(), 'results_saved': 0});
    });
    addTearDown(auth.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: LiveLabReportScreen(
          repository: LabReportApiRepository(auth),
          pickPdf: () async => fixtures.pdf(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await fixtures.tap(tester, 'Browse Files');
    await fixtures.tap(tester, 'Upload & Continue');
    expect(find.text('Save original document only'), findsNothing);
    expect(saves, 0);
  });
}
