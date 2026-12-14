import 'dart:math';

import '../../../../core/utils/app_validators.dart';
import '../../domain/repositories/auth_repository.dart';

typedef DemoAccount = ({String fullName, String email, String phoneNumber});

class AuthMockDatasource {
  final _random = Random.secure();
  final _requestedNumbers = <String, String>{};
  final _verifiedNumbers = <String>{};
  final _requestedEmails = <String, String>{};
  final _verifiedEmails = <String>{};

  final _accounts =
      <String, ({String fullName, String email, String password})>{};
  DemoAccount? currentAccount;

  String? mobileDemoCode(String mobileNumber) =>
      _requestedNumbers[mobileNumber.trim()];

  String? emailDemoCode(String email) =>
      _requestedEmails[email.trim().toLowerCase()];

  String _newCode(String? previous) {
    String code;
    do {
      code = (100000 + _random.nextInt(900000)).toString();
    } while (code == previous);
    return code;
  }

  Future<void> requestOtp(String mobileNumber) async {
    final number = mobileNumber.trim();

    if (AppValidators.mobileNumber(number) != null) {
      throw const AuthException('Enter a valid 10-digit mobile number.');
    }

    await Future<void>.delayed(const Duration(milliseconds: 800));

    _verifiedNumbers.remove(number);
    _requestedNumbers[number] = _newCode(_requestedNumbers[number]);
  }

  Future<bool> verifyOtp(String mobileNumber, String code) async {
    final number = mobileNumber.trim();

    await Future<void>.delayed(const Duration(milliseconds: 800));

    final accepted = _requestedNumbers[number] == code;

    if (accepted) {
      _verifiedNumbers.add(number);
    }

    return accepted;
  }

  Future<void> requestEmailOtp(String email) async {
    final address = email.trim().toLowerCase();
    if (AppValidators.email(address) != null) {
      throw const AuthException('Enter a valid email address.');
    }
    await Future<void>.delayed(const Duration(milliseconds: 800));
    _verifiedEmails.remove(address);
    _requestedEmails[address] = _newCode(_requestedEmails[address]);
  }

  Future<bool> verifyEmailOtp(String email, String code) async {
    final address = email.trim().toLowerCase();
    await Future<void>.delayed(const Duration(milliseconds: 800));
    final accepted = _requestedEmails[address] == code;
    if (accepted) _verifiedEmails.add(address);
    return accepted;
  }

  Future<void> createAccount({
    required String fullName,
    required String mobileNumber,
    required String email,
    required String password,
    required bool acceptedTerms,
  }) async {
    final number = mobileNumber.trim();
    final name = fullName.trim();
    final address = email.trim().toLowerCase();

    final validationError =
        AppValidators.fullName(name) ??
        AppValidators.mobileNumber(number) ??
        AppValidators.email(address) ??
        AppValidators.password(password);

    if (validationError != null) {
      throw AuthException(validationError);
    }

    if (!acceptedTerms) {
      throw const AuthException(
        'Please accept the Terms of Service and Privacy Policy.',
      );
    }

    if (_accounts.containsKey(number)) {
      throw const AuthException(
        'An account already exists for this mobile number. '
        'Please sign in.',
      );
    }

    if (!_verifiedNumbers.contains(number)) {
      throw const AuthException(
        'Verify your mobile number before creating an account.',
      );
    }

    if (!_verifiedEmails.contains(address)) {
      throw const AuthException(
        'Verify your email address before creating an account.',
      );
    }

    // Local prototype only. Nothing is written to disk.
    _accounts[number] = (fullName: name, email: address, password: password);
    currentAccount = (fullName: name, email: address, phoneNumber: number);

    _verifiedNumbers.remove(number);
    _requestedNumbers.remove(number);
    _verifiedEmails.remove(address);
    _requestedEmails.remove(address);
  }

  Future<bool> signInWithPassword({
    required String mobileNumber,
    required String password,
  }) async {
    final number = mobileNumber.trim();

    await Future<void>.delayed(const Duration(milliseconds: 800));

    final account = _accounts[number];
    if (account == null || account.password != password) return false;
    currentAccount = (
      fullName: account.fullName,
      email: account.email,
      phoneNumber: number,
    );
    return true;
  }

  void logout() {
    currentAccount = null;
    _requestedNumbers.clear();
    _requestedEmails.clear();
    _verifiedNumbers.clear();
    _verifiedEmails.clear();
  }
}
