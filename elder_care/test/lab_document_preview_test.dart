import 'dart:convert';
import 'dart:io';
import 'package:pdfrx/pdfrx.dart';
import 'dart:typed_data';
import 'package:elder_care/app/theme/app_theme.dart';
import 'package:elder_care/features/records/domain/entities/lab_report.dart';
import 'package:elder_care/features/records/presentation/widgets/lab_document_preview.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

LabDocument twoPagePdf() {
  final objects = [
    '<< /Type /Catalog /Pages 2 0 R >>',
    '<< /Type /Pages /Kids [3 0 R 5 0 R] /Count 2 >>',
    '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 200 240] /Contents 4 0 R >>',
    '<< /Length 0 >>\nstream\n\nendstream',
    '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 200 240] /Contents 6 0 R >>',
    '<< /Length 0 >>\nstream\n\nendstream',
  ];
  var content = '%PDF-1.4\n';
  final offsets = <int>[];
  for (var i = 0; i < objects.length; i++) {
    offsets.add(content.length);
    content += '${i + 1} 0 obj\n${objects[i]}\nendobj\n';
  }
  final start = content.length;
  content += 'xref\n0 7\n0000000000 65535 f \n';
  for (final offset in offsets) {
    content += '${offset.toString().padLeft(10, "0")} 00000 n \n';
  }
  content += 'trailer\n<< /Size 7 /Root 1 0 R >>\nstartxref\n$start\n%%EOF';
  return LabDocument(
    name: 'two-pages.pdf',
    bytes: Uint8List.fromList(ascii.encode(content)),
  );
}

void main() {
  setUpAll(() {
    Pdfrx.cacheDirectoryPath = Directory.systemTemp.path;
  });
  testWidgets(
    'Actual local PDF renders with page navigation and zoom controls',
    (tester) async {
      await tester.runAsync(() async {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: Scaffold(body: LabDocumentPreview(document: twoPagePdf())),
          ),
        );
        for (
          var i = 0;
          i < 40 && find.text('Page 1 of 2').evaluate().isEmpty;
          i++
        ) {
          await Future<void>.delayed(const Duration(milliseconds: 100));
          await tester.pump();
        }
      });
      expect(find.text('Page 1 of 2'), findsOneWidget);
      expect(find.byTooltip('Zoom in'), findsOneWidget);
      await tester.tap(find.byTooltip('Next page'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Page 2 of 2'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Scanning supports reduced motion and compact layouts', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        home: MediaQuery(
          data: const MediaQueryData(
            disableAnimations: true,
            textScaler: TextScaler.linear(1.4),
          ),
          child: const Scaffold(
            body: Column(
              children: [
                LabUploadSteps(current: 1),
                Expanded(
                  child: LabDocumentScan(
                    preview: Center(child: Text('Local document preview')),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Local document preview'), findsOneWidget);
    expect(find.text('Analysis'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
