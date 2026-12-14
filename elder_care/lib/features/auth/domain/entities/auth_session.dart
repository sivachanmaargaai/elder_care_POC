class AuthSession {
  final int userId;
  final String fullName;
  final String email;
  final String? phoneNumber;
  final String accessToken;
  final String refreshToken;
  final DateTime accessTokenExpiresAt;

  const AuthSession({
    required this.userId,
    required this.fullName,
    required this.email,
    required this.phoneNumber,
    required this.accessToken,
    required this.refreshToken,
    required this.accessTokenExpiresAt,
  });

  factory AuthSession.fromJson(Map<String, dynamic> json) {
    final user = json['user'];
    final tokens = json['tokens'];

    if (user is! Map<String, dynamic> || tokens is! Map<String, dynamic>) {
      throw const FormatException('Invalid login response.');
    }

    final id = user['id'];
    final name = user['full_name'];
    final email = user['email'];
    final phone = user['phone_number'];
    final access = tokens['access_token'];
    final refresh = tokens['refresh_token'];
    final expiresIn = tokens['expires_in'];
    final tokenType = tokens['token_type'];

    if (id is! int ||
        name is! String ||
        name.trim().isEmpty ||
        email is! String ||
        (phone != null && phone is! String) ||
        user['is_active'] != true ||
        access is! String ||
        access.isEmpty ||
        refresh is! String ||
        refresh.isEmpty ||
        expiresIn is! int ||
        expiresIn <= 0 ||
        tokenType is! String ||
        tokenType.toLowerCase() != 'bearer') {
      throw const FormatException('Invalid login response.');
    }

    return AuthSession(
      userId: id,
      fullName: name.trim(),
      email: email,
      phoneNumber: phone as String?,
      accessToken: access,
      refreshToken: refresh,
      accessTokenExpiresAt: DateTime.now().toUtc().add(
        Duration(seconds: expiresIn),
      ),
    );
  }
}
