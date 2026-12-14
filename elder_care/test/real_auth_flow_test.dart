import 'dart:convert';
import 'package:elder_care/app/app.dart';
import 'package:elder_care/features/auth/data/repositories/auth_api_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'support/auth_api_fakes.dart';

Future<void> tapVisible(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> tapText(WidgetTester tester, String text) =>
    tapVisible(tester, find.text(text));

void main() {
  testWidgets(
    'Real login loads /me; Profile can reload and revoke the session',
    (tester) async {
      final store = MemoryRefreshTokens();
      var logoutCount = 0;
      final repo = AuthApiRepository(
        baseUri: Uri.parse('http://localhost/api/v1/'),
        tokenStore: store,
        client: MockClient((request) async {
          if (request.url.path.endsWith('/login')) {
            return apiResponse(apiLogin());
          }
          if (request.url.path.endsWith('/logout')) {
            logoutCount++;
            return apiResponse({'message': 'Logged out'});
          }
          if (request.url.path.endsWith('/patient-profiles/')) {
            expect(request.headers['Authorization'], 'Bearer access-1');
            return apiResponse([
              {
                'id': 'profile-1',
                'full_name': 'Family Member',
                'relationship_type': 'mother',
                'date_of_birth': '1960-05-21',
                'gender': 'female',
                'blood_group': 'O+',
                'medical_conditions': ['Asthma'],
                'allergies': ['Pollen'],
              },
            ]);
          }
          return apiResponse(apiUser());
        }),
      );
      await tester.pumpWidget(
        ElderCareApp(useRealAuth: true, authApiRepository: repo),
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField).first, '9000000001');
      await tester.enterText(
        find.byType(TextFormField).last,
        'DemoPassword123',
      );
      await tapVisible(tester, find.widgetWithText(ElevatedButton, 'Sign in'));
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(find.text('Good morning, Backend User'), findsOneWidget);
      await tapText(tester, 'Profile');
      expect(find.text('demo@example.com'), findsOneWidget);
      expect(find.text('+919000000001'), findsOneWidget);
      await tapText(tester, 'Family Member');
      expect(find.text('O+'), findsOneWidget);
      expect(find.text('Pollen'), findsOneWidget);
      await tapVisible(tester, find.byTooltip('Reload profile'));
      await tapText(tester, 'Logout');
      expect(logoutCount, 1);
      expect(store.value, isNull);
      expect(find.text('Welcome back'), findsOneWidget);
      expect(find.text('Good morning, Backend User'), findsNothing);
      expect(
        Navigator.of(tester.element(find.text('Welcome back'))).canPop(),
        isFalse,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'App restart restores the stored backend session and revoked sessions return to login',
    (tester) async {
      final store = MemoryRefreshTokens('refresh-1');
      var rejected = false;
      final repo = AuthApiRepository(
        baseUri: Uri.parse('http://localhost/api/v1/'),
        tokenStore: store,
        client: MockClient((request) async {
          if (rejected) return apiResponse({'detail': 'Session expired'}, 401);
          if (request.url.path.endsWith('/refresh')) {
            return apiResponse(apiTokens(2));
          }
          return apiResponse(apiUser());
        }),
      );
      await tester.pumpWidget(
        ElderCareApp(useRealAuth: true, authApiRepository: repo),
      );
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(find.text('Good morning, Backend User'), findsOneWidget);
      rejected = true;
      await tapText(tester, 'Profile');
      expect(find.text('Welcome back'), findsOneWidget);
      expect(store.value, isNull);
      expect(tester.takeException(), isNull);
    },
  );

  for (final expireFirst in [false, true]) {
    testWidgets(
      'Registration submits complete profiles; expired proof retry: $expireFirst',
      (tester) async {
        final store = MemoryRefreshTokens();
        Map<String, dynamic>? registration;
        var registerAttempts = 0;
        final paths = <String>[];
        final repo = AuthApiRepository(
          baseUri: Uri.parse('http://localhost/api/v1/'),
          tokenStore: store,
          client: MockClient((request) async {
            paths.add(request.url.path);
            if (request.url.path.endsWith('/send-otp')) {
              return apiResponse({
                'success': true,
                'retry_after': 60,
                'expires_in': 300,
                'debug_otp': '654321',
              });
            }
            if (request.url.path.endsWith('/verify-otp')) {
              expect(jsonDecode(request.body)['otp'], '654321');
              return apiResponse({
                'verified': true,
                'verification_id': 'verified-phone-proof',
              });
            }
            if (request.url.path.endsWith('/register')) {
              registerAttempts++;
              if (expireFirst && registerAttempts == 1) {
                return apiResponse({
                  'detail':
                      'Phone number verification is missing, expired, or already used. Please verify again.',
                }, 400);
              }
              registration = jsonDecode(request.body) as Map<String, dynamic>;
              return apiResponse({
                ...apiLogin(),
                'onboarding_completed': true,
              }, 201);
            }
            return apiResponse(apiUser());
          }),
        );
        await tester.pumpWidget(
          ElderCareApp(useRealAuth: true, authApiRepository: repo),
        );
        await tester.pumpAndSettle();
        await tapText(tester, 'Create account');
        await tester.enterText(find.byType(TextFormField).at(0), 'Demo User');
        await tester.enterText(find.byType(TextFormField).at(1), '9000000001');
        await tester.enterText(
          find.byType(TextFormField).at(2),
          'demo@example.com',
        );
        await tester.enterText(
          find.byType(TextFormField).at(3),
          'DemoPassword123',
        );
        await tester.enterText(
          find.byType(TextFormField).at(4),
          'DemoPassword123',
        );
        await tapVisible(tester, find.byType(CheckboxListTile));
        await tapVisible(
          tester,
          find.widgetWithText(ElevatedButton, 'Create account'),
        );
        expect(find.text('OTP Verification'), findsOneWidget);
        expect(find.textContaining('Development code: 654321'), findsOneWidget);
        await tester.enterText(
          find.byKey(const ValueKey('otp-digit-0')),
          '654321',
        );
        await tapText(tester, 'Verify & Continue');
        expect(find.text('Who are you managing health for?'), findsOneWidget);
        expect(find.text('Verify Your Email'), findsNothing);
        expect(registration, isNull);
        await tapText(tester, 'Myself');
        await tapText(tester, 'Continue');
        await tester.enterText(find.byType(TextFormField).at(1), '01/01/1990');
        await tapText(tester, 'Male');
        await tapText(tester, 'Save & Continue');
        await tapText(tester, 'Continue to Medical History Setup');
        await tapText(tester, 'Skip for now');
        if (expireFirst) {
          expect(find.text('Verify mobile again'), findsOneWidget);
          expect(find.text('Good morning, Backend User'), findsNothing);
          await tapText(tester, 'Verify mobile again');
          await tester.enterText(
            find.byKey(const ValueKey('otp-digit-0')),
            '654321',
          );
          await tapText(tester, 'Verify & Continue');
          expect(find.text('ABHA details'), findsOneWidget);
          await tapText(tester, 'Skip for now');
        }
        await tester.pump(const Duration(seconds: 1));
        await tester.pumpAndSettle();
        expect(registration!['full_name'], 'Demo User');
        expect(registration!['email'], 'demo@example.com');
        expect(registration!['patient_profiles'], hasLength(1));
        expect(
          paths,
          containsAllInOrder([
            '/api/v1/auth/send-otp',
            '/api/v1/auth/verify-otp',
            '/api/v1/auth/register',
            '/api/v1/auth/me',
          ]),
        );
        expect(find.text('Good morning, Backend User'), findsOneWidget);
        expect(store.value, 'refresh-1');
        expect(tester.takeException(), isNull);
      },
    );
  }
}
