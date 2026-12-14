import 'dart:async';

import 'package:elder_care/app/routes/app_routes.dart';
import 'package:elder_care/app/theme/app_theme.dart';
import 'package:elder_care/features/auth/presentation/screens/verify_email_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> tapSend(WidgetTester tester) async {
  final button = find.widgetWithText(ElevatedButton, 'Send OTP');
  await tester.ensureVisible(button);
  await tester.tap(button);
  await tester.pump();
}

void main() {
  testWidgets('Empty and malformed emails do not invoke the request callback', (
    tester,
  ) async {
    var requests = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: VerifyEmailScreen(
          onSendOtp: (_) async {
            requests++;
          },
        ),
      ),
    );
    await tapSend(tester);
    expect(find.text('Please enter your email address'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField), 'invalid@');
    await tapSend(tester);
    expect(find.text('Enter a valid email address'), findsOneWidget);
    expect(requests, 0);
  });

  testWidgets(
    'Standalone route validates email and clearly reports that no email was sent',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          routes: AppRoutes.routes,
          initialRoute: AppRoutes.verifyEmail,
          home: const Scaffold(body: Text('Previous screen')),
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField), 'chan@example.com');
      await tapSend(tester);
      await tester.pumpAndSettle();
      expect(find.textContaining('No email has been sent.'), findsOneWidget);
      final back = find.widgetWithText(TextButton, 'Back');
      await tester.ensureVisible(back);
      await tester.tap(back);
      await tester.pumpAndSettle();
      expect(find.text('Previous screen'), findsOneWidget);
    },
  );

  testWidgets(
    'Request trims email, prevents duplicate submits, and permits retry after an error',
    (tester) async {
      final pending = Completer<void>();
      var requests = 0;
      String? submitted;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: VerifyEmailScreen(
            initialEmail: ' chan@example.com ',
            onSendOtp: (email) {
              submitted = email;
              requests++;
              return requests == 1 ? pending.future : Future<void>.value();
            },
          ),
        ),
      );
      await tapSend(tester);
      expect(submitted, 'chan@example.com');
      expect(
        tester.widget<ElevatedButton>(find.byType(ElevatedButton)).onPressed,
        isNull,
      );
      expect(
        tester.widget<TextFormField>(find.byType(TextFormField)).enabled,
        isFalse,
      );
      pending.completeError(Exception('Test failure'));
      await tester.pumpAndSettle();
      expect(
        find.text('Unable to request the verification code. Please try again.'),
        findsOneWidget,
      );
      await tapSend(tester);
      await tester.pumpAndSettle();
      expect(requests, 2);
      expect(
        find.text('Unable to request the verification code. Please try again.'),
        findsNothing,
      );
    },
  );

  testWidgets(
    'Leaving the screen while requesting safely ignores late completion',
    (tester) async {
      final pending = Completer<void>();
      await tester.pumpWidget(
        MaterialApp(
          home: VerifyEmailScreen(
            initialEmail: 'chan@example.com',
            onSendOtp: (_) => pending.future,
          ),
        ),
      );
      await tapSend(tester);
      await tester.pumpWidget(const SizedBox());
      pending.complete();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Email layout supports mobile and web widths in both themes', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    for (final size in [const Size(320, 640), const Size(1024, 768)]) {
      tester.view.physicalSize = size;
      for (final dark in [false, true]) {
        await tester.pumpWidget(
          MaterialApp(
            theme: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
            home: const VerifyEmailScreen(),
          ),
        );
        await tester.ensureVisible(find.text('Send OTP'));
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      }
    }
  });
}
