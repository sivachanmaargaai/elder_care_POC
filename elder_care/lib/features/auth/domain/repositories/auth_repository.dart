class AuthException implements Exception {
  final String message;

  const AuthException(this.message);
}

abstract interface class AuthRepository {
  Future<void> requestOtp(String mobileNumber);

  Future<bool> verifyOtp(String mobileNumber, String code);

  Future<void> requestEmailOtp(String email);

  Future<bool> verifyEmailOtp(String email, String code);

  Future<void> createAccount({
    required String fullName,
    required String mobileNumber,
    required String email,
    required String password,
    required bool acceptedTerms,
  });

  Future<bool> signInWithPassword({
    required String mobileNumber,
    required String password,
  });
}
