import 'dart:async';

import 'package:elder_care/app/theme/app_theme.dart';
import 'package:elder_care/features/auth/domain/repositories/auth_repository.dart';
import 'package:elder_care/features/auth/presentation/screens/otp_login_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class ControlledAuthRepository implements AuthRepository {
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

  final requests = <Completer<void>>[];

  @override
  Future<void> requestOtp(String mobileNumber) {
    final request = Completer<void>();
    requests.add(request);
    return request.future;
  }

  @override
  Future<bool> verifyOtp(String mobileNumber, String code) async =>
      code == '123456';
}

Future<void> openScreen(
  WidgetTester tester,
  AuthRepository repository, {
  String mobileNumber = '9000000001',
}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.lightTheme,
      home: OtpLoginScreen(
        authRepository: repository,
        initialMobileNumber: mobileNumber,
      ),
    ),
  );
}

Future<void> sendOtp(WidgetTester tester) async {
  final button = find.byType(ElevatedButton);
  await tester.ensureVisible(button);
  await tester.tap(button);
  await tester.pump();
}

void main() {
  testWidgets('Invalid mobile number does not start a request', (tester) async {
    final repository = ControlledAuthRepository();
    await openScreen(tester, repository, mobileNumber: '123');
    await sendOtp(tester);

    expect(find.text('Enter a valid 10-digit mobile number'), findsOneWidget);
    expect(repository.requests, isEmpty);
  });

  testWidgets('Request disables input and duplicate submits until completion', (
    tester,
  ) async {
    final repository = ControlledAuthRepository();
    await openScreen(tester, repository);
    await sendOtp(tester);

    expect(repository.requests, hasLength(1));
    expect(
      tester.widget<TextFormField>(find.byType(TextFormField)).enabled,
      isFalse,
    );
    expect(
      tester.widget<ElevatedButton>(find.byType(ElevatedButton)).onPressed,
      isNull,
    );

    await tester.tap(find.byType(ElevatedButton));
    await tester.pump();
    expect(repository.requests, hasLength(1));

    repository.requests.single.complete();
    await tester.pumpAndSettle();
    expect(find.text('OTP Verification'), findsOneWidget);
    await tester.tap(find.text('Change Number'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextFormField>(find.byType(TextFormField)).enabled,
      isTrue,
    );
  });

  testWidgets('Failed request offers retry and can recover', (tester) async {
    final repository = ControlledAuthRepository();
    await openScreen(tester, repository);
    await sendOtp(tester);
    repository.requests.single.completeError(Exception('Test failure'));
    await tester.pumpAndSettle();

    expect(
      find.text('Unable to request OTP. Please try again.'),
      findsOneWidget,
    );
    await sendOtp(tester);
    expect(repository.requests, hasLength(2));
    repository.requests.last.complete();
    await tester.pumpAndSettle();

    expect(find.text('OTP Verification'), findsOneWidget);
    expect(find.text('Unable to request OTP. Please try again.'), findsNothing);
    await tester.tap(find.text('Change Number'));
    await tester.pumpAndSettle();
  });

  testWidgets('Completing a request after leaving the screen is safe', (
    tester,
  ) async {
    final repository = ControlledAuthRepository();
    await openScreen(tester, repository);
    await sendOtp(tester);
    await tester.pumpWidget(const SizedBox());
    repository.requests.single.complete();
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
  });
}
