import 'dart:async';

import 'package:elder_care/app/theme/app_theme.dart';
import 'package:elder_care/features/auth/data/datasources/auth_mock_datasource.dart';
import 'package:elder_care/features/auth/domain/repositories/auth_repository.dart';
import 'package:elder_care/features/auth/presentation/screens/otp_verification_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class VerificationRepository implements AuthRepository {
  @override
  Future<void> createAccount({
    required String fullName,
    required String mobileNumber,
    required String email,
    required String password,
    required bool acceptedTerms,
  }) async {
    throw UnimplementedError('Not used by this OTP test double.');
  }

  @override
  Future<void> requestEmailOtp(String email) async {
    throw UnimplementedError('Not used by this mobile OTP test double.');
  }

  @override
  Future<bool> verifyEmailOtp(String email, String code) async {
    throw UnimplementedError('Not used by this mobile OTP test double.');
  }

  @override
  Future<bool> signInWithPassword({
    required String mobileNumber,
    required String password,
  }) async {
    throw UnimplementedError('Not used by this OTP test double.');
  }

  int resendCount = 0;
  int verifyCount = 0;
  bool failResend = false;
  Completer<bool>? pendingVerification;

  @override
  Future<void> requestOtp(String mobileNumber) async {
    resendCount++;
    if (failResend) throw Exception('Test failure');
  }

  @override
  Future<bool> verifyOtp(String mobileNumber, String code) async {
    verifyCount++;
    return pendingVerification == null
        ? code == '123456'
        : pendingVerification!.future;
  }
}

Future<void> openVerification(
  WidgetTester tester,
  AuthRepository repository,
) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.lightTheme,
      home: OtpVerificationScreen(
        authRepository: repository,
        mobileNumber: '9000000001',
      ),
    ),
  );
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox());
  });
}

Future<void> verify(WidgetTester tester) async {
  final button = find.widgetWithText(ElevatedButton, 'Verify & Continue');
  await tester.ensureVisible(button);
  await tester.tap(button);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'Verification layout supports narrow and wide screens in both themes',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      for (final size in [
        const Size(320, 640),
        const Size(390, 844),
        const Size(1280, 800),
      ]) {
        tester.view.physicalSize = size;
        for (final dark in [false, true]) {
          await tester.pumpWidget(
            MaterialApp(
              theme: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(textScaler: const TextScaler.linear(1.3)),
                child: child!,
              ),
              home: OtpVerificationScreen(
                authRepository: VerificationRepository(),
                mobileNumber: '9000000001',
              ),
            ),
          );
          await tester.pump();
          await tester.ensureVisible(find.text('Verify & Continue'));
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox());
        }
      }
    },
  );

  test('Mock datasource accepts only the confirmed code', () async {
    final datasource = AuthMockDatasource();
    await datasource.requestOtp('9000000001');
    final code = datasource.mobileDemoCode('9000000001')!;
    expect(code, matches(RegExp(r'^\d{6}$')));
    expect(await datasource.verifyOtp('9000000001', code), isTrue);
    await datasource.requestOtp('9000000001');
    expect(datasource.mobileDemoCode('9000000001'), isNot(code));
    expect(await datasource.verifyOtp('9000000001', code), isFalse);
  });

  testWidgets('Incomplete code is rejected without calling the repository', (
    tester,
  ) async {
    final repository = VerificationRepository();
    await openVerification(tester, repository);
    await tester.enterText(find.byKey(const ValueKey('otp-digit-0')), '12');
    await verify(tester);
    expect(find.text('Enter a valid 6-digit OTP'), findsOneWidget);
    expect(repository.verifyCount, 0);
  });

  testWidgets(
    'Wrong code shows inline error and editing allows successful retry',
    (tester) async {
      final repository = VerificationRepository();
      await openVerification(tester, repository);
      await tester.enterText(
        find.byKey(const ValueKey('otp-digit-0')),
        '654321',
      );
      await verify(tester);
      expect(find.text('Incorrect OTP. Please try again.'), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('otp-digit-0')),
        '123456',
      );
      await verify(tester);
      expect(find.text('Verification successful'), findsOneWidget);
      expect(repository.verifyCount, 2);
      expect(
        tester.widget<ElevatedButton>(find.byType(ElevatedButton)).onPressed,
        isNull,
      );
    },
  );

  testWidgets(
    'Resend unlocks after 60 seconds and resets input and countdown',
    (tester) async {
      final repository = VerificationRepository();
      await openVerification(tester, repository);
      final resend = find.widgetWithText(TextButton, 'Resend OTP');
      expect(find.text('Resend code in 01:00'), findsOneWidget);
      expect(tester.widget<TextButton>(resend).onPressed, isNull);
      await tester.pump(const Duration(seconds: 59));
      expect(tester.widget<TextButton>(resend).onPressed, isNull);
      await tester.pump(const Duration(seconds: 1));
      await tester.enterText(
        find.byKey(const ValueKey('otp-digit-0')),
        '654321',
      );
      await tester.ensureVisible(resend);
      await tester.tap(resend);
      await tester.pumpAndSettle();
      expect(repository.resendCount, 1);
      expect(find.text('Resend code in 01:00'), findsOneWidget);
      expect(
        find.text('Demo code reset. No SMS has been sent.'),
        findsOneWidget,
      );
      for (final field in tester.widgetList<TextField>(
        find.byType(TextField),
      )) {
        expect(field.controller!.text, isEmpty);
      }
    },
  );

  testWidgets('Resend failure leaves retry enabled', (tester) async {
    final repository = VerificationRepository()..failResend = true;
    await openVerification(tester, repository);
    await tester.pump(const Duration(seconds: 60));
    final resend = find.widgetWithText(TextButton, 'Resend OTP');
    await tester.ensureVisible(resend);
    await tester.tap(resend);
    await tester.pumpAndSettle();
    expect(
      find.text('Unable to resend OTP. Please try again.'),
      findsOneWidget,
    );
    expect(tester.widget<TextButton>(resend).onPressed, isNotNull);
    repository.failResend = false;
    await tester.tap(resend);
    await tester.pumpAndSettle();
    expect(repository.resendCount, 2);
    expect(find.text('Demo code reset. No SMS has been sent.'), findsOneWidget);
  });

  testWidgets('Leaving during verification safely ignores late completion', (
    tester,
  ) async {
    final repository = VerificationRepository()
      ..pendingVerification = Completer<bool>();
    await openVerification(tester, repository);
    await tester.enterText(find.byKey(const ValueKey('otp-digit-0')), '123456');
    final button = find.byType(ElevatedButton);
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pump();
    expect(repository.verifyCount, 1);
    expect(tester.widget<ElevatedButton>(button).onPressed, isNull);
    await tester.pumpWidget(const SizedBox());
    repository.pendingVerification!.complete(true);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
