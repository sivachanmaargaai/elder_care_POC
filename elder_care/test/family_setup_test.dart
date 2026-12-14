import 'dart:io';
import 'dart:ui' as ui;

import 'package:elder_care/app/routes/app_routes.dart';
import 'package:elder_care/app/theme/app_theme.dart';
import 'package:elder_care/features/onboarding/domain/family_setup.dart';
import 'package:elder_care/features/onboarding/presentation/screens/family_setup_screen.dart';
import 'package:elder_care/features/records/data/repositories/records_mock_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> tap(WidgetTester tester, String text) async {
  final finder = find.text(text);
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> openSetup(
  WidgetTester tester,
  FamilySetupStore store, {
  bool dark = false,
}) async {
  if (const bool.fromEnvironment('CAPTURE_SETUP')) {
    await tester.runAsync(() async {
      final fontFile = const String.fromEnvironment('SETUP_FONT');
      if (fontFile.isNotEmpty) {
        final font = FontLoader('Roboto')
          ..addFont(
            File(
              fontFile,
            ).readAsBytes().then((bytes) => ByteData.sublistView(bytes)),
          );
        await font.load();
        final icons = FontLoader('MaterialIcons')
          ..addFont(
            File(
              fontFile.replaceFirst(
                'roboto-regular.ttf',
                'materialicons-regular.otf',
              ),
            ).readAsBytes().then((bytes) => ByteData.sublistView(bytes)),
          );
        await icons.load();
      }
    });
  }
  await tester.pumpWidget(
    MaterialApp(
      theme: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
      routes: AppRoutes.routesFor(
        RecordsMockRepository(),
        familySetupStore: store,
      ),
      home: RepaintBoundary(
        key: const ValueKey('setup-capture'),
        child: FamilySetupScreen(store: store, fullName: 'Demo User'),
      ),
    ),
  );
  await tester.pumpAndSettle();
  if (const bool.fromEnvironment('CAPTURE_SETUP')) {
    await tester.runAsync(
      () => precacheImage(
        const AssetImage('assets/images/app_logo.png'),
        tester.element(find.byType(FamilySetupScreen)),
      ),
    );
    await tester.pumpAndSettle();
  }
}

Future<void> fillProfile(WidgetTester tester, String name) async {
  await tester.enterText(find.byType(TextFormField).at(0), name);
  await tester.enterText(find.byType(TextFormField).at(1), '10/11/1965');
  await tap(tester, 'Male');
  await tester.enterText(find.byType(TextFormField).at(2), 'Asthma');
  await tester.enterText(find.byType(TextFormField).at(3), 'Pollen');
}

// Optional local renders for visual review; never used as golden baselines.
Future<void> capture(WidgetTester tester, String name) async {
  if (!const bool.fromEnvironment('CAPTURE_SETUP')) return;
  await tester.pumpAndSettle();
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(const ValueKey('setup-capture')),
  );
  await tester.runAsync(() async {
    final image = await boundary.toImage();
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    final directory = Directory('build/onboarding-preview');
    await directory.create(recursive: true);
    await File(
      '${directory.path}/$name.png',
    ).writeAsBytes(bytes!.buffer.asUint8List());
  });
}

void main() {
  testWidgets(
    'Step changes reset scroll and primary actions stay above the keyboard',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetViewInsets);
      await openSetup(tester, FamilySetupStore(), dark: true);
      final continueButton = find.widgetWithText(ElevatedButton, 'Continue');
      final footerTop = tester.getTopLeft(continueButton).dy;
      expect(footerTop, greaterThan(700));
      await tap(tester, 'My Parents / Dependents');
      await tap(tester, 'Continue');
      await tap(tester, 'Father');
      await tap(tester, 'Mother');
      await tap(tester, 'Continue');
      final scroll = tester
          .widget<SingleChildScrollView>(
            find.byKey(const ValueKey('setup-scroll-2-0-0')),
          )
          .controller!;
      expect(scroll.offset, 0);
      await fillProfile(tester, 'Demo Father');
      await tester.drag(
        find.byType(SingleChildScrollView),
        const Offset(0, -700),
      );
      await tester.pumpAndSettle();
      expect(scroll.offset, greaterThan(0));
      final button = find.widgetWithText(ElevatedButton, 'Save & Continue');
      expect(tester.getBottomLeft(button).dy, lessThan(844));
      await tap(tester, 'Save & Continue');
      final nextScroll = tester
          .widget<SingleChildScrollView>(
            find.byKey(const ValueKey('setup-scroll-2-1-0')),
          )
          .controller!;
      expect(nextScroll.offset, 0);
      expect(
        tester.getTopLeft(find.text('Personal & health details')).dy,
        greaterThan(0),
      );
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      await tester.pumpAndSettle();
      expect(tester.getBottomLeft(button).dy, lessThanOrEqualTo(544));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Multiple profiles, review edits, optional ABHA and dashboard retain demo data',
    (tester) async {
      tester.view.physicalSize = const Size(390, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final store = FamilySetupStore();
      await openSetup(tester, store);
      await capture(tester, '01-care-mode');
      await tap(tester, 'Continue');
      expect(
        find.text('Choose who you are managing health for.'),
        findsOneWidget,
      );
      await tap(tester, 'My Parents / Dependents');
      await tap(tester, 'Continue');
      await tap(tester, 'Continue');
      expect(find.text('Select at least one family member.'), findsOneWidget);
      await tap(tester, 'Father');
      await tap(tester, 'Mother');
      await capture(tester, '02-family-members');
      await tap(tester, 'Continue');
      await tap(tester, 'Save & Continue');
      expect(find.text('Select a gender.'), findsOneWidget);
      await fillProfile(tester, 'Demo Father');
      await tester.enterText(find.byType(TextFormField).at(1), '31/02/1965');
      await tap(tester, 'Save & Continue');
      expect(
        find.text('Enter a valid birth date (DD/MM/YYYY).'),
        findsOneWidget,
      );
      await tester.enterText(find.byType(TextFormField).at(1), '10/11/1965');
      await tester.ensureVisible(find.text('Personal & health details'));
      await capture(tester, '03-health-details');
      await tap(tester, 'Save & Continue');
      expect(find.text('Family member 2 of 2 · Mother'), findsOneWidget);
      await fillProfile(tester, 'Demo Mother');
      await tap(tester, 'Save & Continue');
      expect(find.text('Demo Father'), findsOneWidget);
      expect(find.text('Demo Mother'), findsOneWidget);
      await capture(tester, '04-review');
      await tester.tap(find.byTooltip('Edit Father'));
      await tester.pumpAndSettle();
      expect(find.text('Pollen'), findsOneWidget);
      await tester.enterText(find.byType(TextFormField).first, 'Edited Father');
      await tap(tester, 'Save & Continue');
      expect(find.text('Edited Father'), findsOneWidget);
      await tap(tester, 'Continue to Medical History Setup');
      await capture(tester, '05-abha');
      await tap(tester, 'Save & Continue');
      expect(
        find.text('Enter a 14-digit number or an address ending @abdm.'),
        findsOneWidget,
      );
      await tester.enterText(find.byType(TextFormField), 'demo.father@abdm');
      await tap(tester, 'Save & Continue');
      expect(find.text('Profile 2 of 2 · Mother'), findsOneWidget);
      await tap(tester, 'Skip for now');
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(store.profiles.map((profile) => profile.name), [
        'Edited Father',
        'Demo Mother',
      ]);
      expect(store.profiles.first.allergies, 'Pollen');
      expect(store.abhaDetails, {'Father': 'demo.father@abdm'});
      expect(find.text('Good morning, Demo User'), findsOneWidget);
      expect(find.text('Father’s profile'), findsOneWidget);
      expect(
        Navigator.of(
          tester.element(find.text('Good morning, Demo User')),
        ).canPop(),
        isFalse,
      );
      await tap(tester, 'Records');
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      await tap(tester, 'Home');
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(find.text('Good morning, Demo User'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Myself and family includes self; custom dependent and Back preserve selection',
    (tester) async {
      final store = FamilySetupStore();
      await openSetup(tester, store, dark: true);
      await tap(tester, 'Myself and My Family');
      await tap(tester, 'Continue');
      expect(find.text('Myself'), findsOneWidget);
      await tap(tester, 'Other dependent');
      await tester.enterText(find.byType(TextFormField), 'Grandfather');
      await tap(tester, 'Add');
      expect(find.text('Grandfather'), findsOneWidget);
      await tap(tester, 'Continue');
      expect(find.text('Family member 1 of 2 · Myself'), findsOneWidget);
      await tap(tester, 'Back');
      expect(find.text('Grandfather'), findsOneWidget);
      expect(find.text('Myself'), findsOneWidget);
      await tap(tester, 'Back');
      expect(find.text('Who are you managing health for?'), findsOneWidget);
      expect(store.profiles, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Setup screens fit narrow phone in both themes with larger text',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 640);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      for (final dark in [false, true]) {
        final store = FamilySetupStore();
        await tester.pumpWidget(const SizedBox());
        await tester.pumpWidget(
          MaterialApp(
            theme: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
            routes: AppRoutes.routesFor(
              RecordsMockRepository(),
              familySetupStore: store,
            ),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: const TextScaler.linear(1.6)),
              child: child!,
            ),
            home: FamilySetupScreen(store: store, fullName: 'Demo User'),
          ),
        );
        await tester.pumpAndSettle();
        await tap(tester, 'My Parents / Dependents');
        await tap(tester, 'Continue');
        await tap(tester, 'Father');
        await tap(tester, 'Continue');
        await fillProfile(tester, 'Demo Father');
        await tap(tester, 'Save & Continue');
        await tap(tester, 'Continue to Medical History Setup');
        await tap(tester, 'Skip for now');
        await tester.pump(const Duration(seconds: 1));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }
    },
  );
}
