import '../../domain/repositories/auth_repository.dart';
import '../datasources/auth_mock_datasource.dart';

class AuthRepositoryImpl implements AuthRepository {
  final AuthMockDatasource datasource;

  const AuthRepositoryImpl(this.datasource);

  String? mobileDemoCode(String number) => datasource.mobileDemoCode(number);

  String? emailDemoCode(String email) => datasource.emailDemoCode(email);

  @override
  Future<void> requestOtp(String mobileNumber) {
    return datasource.requestOtp(mobileNumber);
  }

  @override
  Future<bool> verifyOtp(String mobileNumber, String code) {
    return datasource.verifyOtp(mobileNumber, code);
  }

  @override
  Future<void> createAccount({
    required String fullName,
    required String mobileNumber,
    required String email,
    required String password,
    required bool acceptedTerms,
  }) {
    return datasource.createAccount(
      fullName: fullName,
      mobileNumber: mobileNumber,
      email: email,
      password: password,
      acceptedTerms: acceptedTerms,
    );
  }

  @override
  Future<void> requestEmailOtp(String email) =>
      datasource.requestEmailOtp(email);

  @override
  Future<bool> verifyEmailOtp(String email, String code) =>
      datasource.verifyEmailOtp(email, code);

  @override
  Future<bool> signInWithPassword({
    required String mobileNumber,
    required String password,
  }) {
    return datasource.signInWithPassword(
      mobileNumber: mobileNumber,
      password: password,
    );
  }
}
