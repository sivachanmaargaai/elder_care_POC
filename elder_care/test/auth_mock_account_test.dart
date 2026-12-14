import 'package:elder_care/app/app.dart';
import 'package:elder_care/features/auth/data/datasources/auth_mock_datasource.dart';
import 'package:elder_care/features/auth/domain/repositories/auth_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

final _demoCodeLabel = RegExp(r'^Demo OTP: (\d{6})$');

String visibleDemoCode(WidgetTester tester) {
  final label = tester.widget<Text>(find.textContaining(_demoCodeLabel));
  return _demoCodeLabel.firstMatch(label.data!)!.group(1)!;
}

String incorrectCode(String code) => code == '654321' ? '123456' : '654321';

Future<void> tapVisible(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  test(
    'Registration requires verification and consent and rejects duplicates',
    () async {
      final datasource = AuthMockDatasource();
      Future<void> register({bool consent = true}) => datasource.createAccount(
        fullName: 'Demo User',
        email: 'demo@example.com',
        mobileNumber: '9000000001',
        password: 'DemoPass123',
        acceptedTerms: consent,
      );

      expect(await datasource.verifyOtp('9000000001', '123456'), isFalse);
      await expectLater(register(), throwsA(isA<AuthException>()));
      await datasource.requestOtp('9000000001');
      final mobileCode = datasource.mobileDemoCode('9000000001')!;
      expect(
        await datasource.verifyOtp('9000000001', incorrectCode(mobileCode)),
        isFalse,
      );
      await expectLater(register(), throwsA(isA<AuthException>()));
      expect(await datasource.verifyOtp('9000000001', mobileCode), isTrue);
      await expectLater(
        register(consent: false),
        throwsA(isA<AuthException>()),
      );
      // Mobile verification alone cannot create an account.
      await expectLater(register(), throwsA(isA<AuthException>()));
      expect(
        await datasource.verifyEmailOtp('demo@example.com', '123456'),
        isFalse,
      );
      await datasource.requestEmailOtp(' Demo@Example.com ');
      final emailCode = datasource.emailDemoCode('demo@example.com')!;
      expect(
        await datasource.verifyEmailOtp(
          'demo@example.com',
          incorrectCode(emailCode),
        ),
        isFalse,
      );
      await expectLater(register(), throwsA(isA<AuthException>()));
      expect(
        await datasource.verifyEmailOtp('demo@example.com', emailCode),
        isTrue,
      );
      await register();
      await expectLater(register(), throwsA(isA<AuthException>()));
      expect(
        await datasource.signInWithPassword(
          mobileNumber: '9000000001',
          password: 'WrongPass123',
        ),
        isFalse,
      );
      expect(
        await datasource.signInWithPassword(
          mobileNumber: '9000000001',
          password: 'DemoPass123',
        ),
        isTrue,
      );
      expect(
        await AuthMockDatasource().signInWithPassword(
          mobileNumber: '9000000001',
          password: 'DemoPass123',
        ),
        isFalse,
      );
    },
  );

  testWidgets(
    'Create account, verify mobile and email, complete setup and open dashboard',
    (tester) async {
      await tester.pumpWidget(const ElderCareApp());
      await tapVisible(
        tester,
        find.widgetWithText(TextButton, 'Create account'),
      );
      final fields = find.byType(TextFormField);
      await tester.enterText(fields.at(0), 'Demo User');
      await tester.enterText(fields.at(1), '9000000001');
      await tester.enterText(fields.at(2), 'DemoPass123');
      await tester.enterText(fields.at(3), 'DemoPass123');
      await tapVisible(tester, find.byType(CheckboxListTile));
      await tapVisible(
        tester,
        find.widgetWithText(ElevatedButton, 'Create account'),
      );
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(find.text('OTP Verification'), findsOneWidget);
      final mobileCode = visibleDemoCode(tester);

      await tester.enterText(
        find.byKey(const ValueKey('otp-digit-0')),
        incorrectCode(mobileCode),
      );
      await tapVisible(
        tester,
        find.widgetWithText(ElevatedButton, 'Verify & Continue'),
      );
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(find.text('Incorrect OTP. Please try again.'), findsOneWidget);
      expect(find.text('Back to Sign in'), findsNothing);

      await tester.enterText(
        find.byKey(const ValueKey('otp-digit-0')),
        mobileCode,
      );
      await tapVisible(
        tester,
        find.widgetWithText(ElevatedButton, 'Verify & Continue'),
      );
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(find.text('Verify Your Email'), findsOneWidget);
      await tester.enterText(find.byType(TextFormField), 'demo@example.com');
      await tapVisible(tester, find.widgetWithText(ElevatedButton, 'Send OTP'));
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(find.text('Change Email'), findsOneWidget);
      expect(find.text('d***@example.com'), findsOneWidget);

      // Changing the address returns to the populated email form.
      await tapVisible(tester, find.text('Change Email'));
      expect(find.text('Verify Your Email'), findsOneWidget);
      await tapVisible(tester, find.widgetWithText(ElevatedButton, 'Send OTP'));
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();

      final emailCode = visibleDemoCode(tester);
      await tester.enterText(
        find.byKey(const ValueKey('otp-digit-0')),
        incorrectCode(emailCode),
      );
      await tapVisible(
        tester,
        find.widgetWithText(ElevatedButton, 'Verify & Continue'),
      );
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(find.text('Incorrect OTP. Please try again.'), findsOneWidget);
      expect(find.text('Back to Sign in'), findsNothing);

      // Resending is unavailable until the full cooldown has passed.
      expect(
        tester
            .widget<TextButton>(find.widgetWithText(TextButton, 'Resend OTP'))
            .onPressed,
        isNull,
      );
      await tester.pump(const Duration(seconds: 60));
      await tapVisible(tester, find.text('Resend OTP'));
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(
        find.text('Demo code reset. No email has been sent.'),
        findsOneWidget,
      );
      expect(
        tester
            .widget<TextButton>(find.widgetWithText(TextButton, 'Resend OTP'))
            .onPressed,
        isNull,
      );

      final resentCode = visibleDemoCode(tester);
      expect(resentCode, isNot(emailCode));
      await tester.enterText(
        find.byKey(const ValueKey('otp-digit-0')),
        resentCode,
      );
      await tapVisible(
        tester,
        find.widgetWithText(ElevatedButton, 'Verify & Continue'),
      );
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(find.text('Who are you managing health for?'), findsOneWidget);
      expect(find.text('Back to Sign in'), findsNothing);
      expect(find.text('OTP Verification'), findsNothing);
      await tapVisible(tester, find.text('Myself'));
      await tapVisible(tester, find.widgetWithText(ElevatedButton, 'Continue'));
      expect(find.text('Personal & health details'), findsOneWidget);
      expect(find.text('Demo User'), findsOneWidget);
      await tester.enterText(find.byType(TextFormField).at(1), '01/01/1990');
      await tapVisible(tester, find.text('Male'));
      await tapVisible(
        tester,
        find.widgetWithText(ElevatedButton, 'Save & Continue'),
      );
      expect(find.text('Review family profiles'), findsOneWidget);
      await tapVisible(tester, find.text('Continue to Medical History Setup'));
      expect(find.text('ABHA details'), findsOneWidget);
      await tapVisible(tester, find.text('Skip for now'));
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(find.text('Good morning, Demo User'), findsOneWidget);
      expect(find.text('My profile'), findsOneWidget);
      expect(
        Navigator.of(
          tester.element(find.text('Good morning, Demo User')),
        ).canPop(),
        isFalse,
      );
      await tapVisible(tester, find.text('Profile'));
      expect(find.text('demo@example.com'), findsOneWidget);
      expect(find.text('9000000001'), findsOneWidget);
      expect(find.text('Family profiles'), findsOneWidget);
      await tapVisible(tester, find.text('Logout'));
      expect(find.text('Welcome back'), findsOneWidget);
      expect(find.text('Good morning, Demo User'), findsNothing);
      expect(
        Navigator.of(tester.element(find.text('Welcome back'))).canPop(),
        isFalse,
      );
    },
  );

  testWidgets(
    'OTP login opens the dashboard and removes authentication routes',
    (tester) async {
      await tester.pumpWidget(const ElderCareApp());
      await tester.enterText(find.byType(TextFormField).first, '9000000001');
      await tapVisible(
        tester,
        find.widgetWithText(FilledButton, 'Continue with OTP'),
      );
      await tapVisible(tester, find.widgetWithText(ElevatedButton, 'Send OTP'));
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('otp-digit-0')),
        visibleDemoCode(tester),
      );
      await tapVisible(
        tester,
        find.widgetWithText(ElevatedButton, 'Verify & Continue'),
      );
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(find.text('Good morning, Chan'), findsOneWidget);
      expect(find.text('OTP Verification'), findsNothing);
      expect(
        Navigator.of(tester.element(find.text('Good morning, Chan'))).canPop(),
        isFalse,
      );
    },
  );
}
