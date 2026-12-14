import 'dart:async';
import 'package:elder_care/features/records/data/repositories/lab_report_api_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'live_lab_report_test.dart' as fixtures;
import 'support/auth_api_fakes.dart';

void main() {
  test(
    'Patient reads share an in-flight request; cache expires and refresh bypasses it',
    () async {
      var now = DateTime.utc(2026, 12, 4);
      var calls = 0;
      final first = Completer<http.Response>();
      final body = [
        {
          'id': fixtures.patient.id,
          'full_name': 'First patient',
          'relationship_type': 'self',
        },
      ];
      final auth = await fixtures.signedIn((request) async {
        calls++;
        return calls == 1 ? first.future : apiResponse(body);
      });
      addTearDown(auth.dispose);
      final repository = LabReportApiRepository(auth, now: () => now);
      final a = repository.fetchPatients();
      final b = repository.fetchPatients();
      await Future<void>.delayed(Duration.zero);
      expect(calls, 1);
      first.complete(apiResponse(body));
      expect(await a, await b);
      expect((await a).single.relationship, 'self');
      await repository.fetchPatients();
      expect(calls, 1);
      await repository.fetchPatients(forceRefresh: true);
      expect(calls, 2);
      now = now.add(const Duration(seconds: 31));
      await repository.fetchPatients();
      expect(calls, 3);
    },
  );

  test(
    'Failed patient reads are retryable and logout/login cannot reuse previous profiles',
    () async {
      var calls = 0;
      final auth = await fixtures.signedIn((request) async {
        if (request.url.path.endsWith('/logout')) {
          return apiResponse({'message': 'Logged out'});
        }
        calls++;
        if (calls == 1) return apiResponse({'detail': 'Unavailable'}, 503);
        return apiResponse([
          {
            'id': 'profile-$calls',
            'full_name': 'Patient $calls',
            'relationship': 'self',
          },
        ]);
      });
      addTearDown(auth.dispose);
      final repository = LabReportApiRepository(auth);
      await expectLater(
        repository.fetchPatients(),
        throwsA(isA<LabRequestException>()),
      );
      expect((await repository.fetchPatients()).single.id, 'profile-2');
      await auth.logout();
      await auth.signInWithPassword(
        mobileNumber: '9000000001',
        password: 'test-password',
      );
      expect((await repository.fetchPatients()).single.id, 'profile-3');
      expect(calls, 3);
    },
  );
}
