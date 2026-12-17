class ApiConfig {
  ApiConfig._();

  static const showConnectionCheck = bool.fromEnvironment('API_CHECK');
  static const useRealAuth = bool.fromEnvironment('USE_REAL_AUTH');
  static const showDebugOtp = bool.fromEnvironment('SHOW_DEBUG_OTP');
  static const serverUrl = String.fromEnvironment('API_BASE_URL');

  static Uri get serverUri {
    final value = serverUrl.trim();

    if (value.isEmpty) {
      throw StateError('API_BASE_URL is missing. Restart with --dart-define.');
    }

    final uri = Uri.tryParse(value);

    if (uri == null ||
        !['http', 'https'].contains(uri.scheme) ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment ||
        (uri.path.isNotEmpty && uri.path != '/')) {
      throw const FormatException(
        'Use a server URL such as http://192.168.1.10:8000 '
        'without /api/v1.',
      );
    }

    return uri;
  }

  static Uri get healthUri => serverUri.resolve('/health');

  static Uri get apiBaseUri => serverUri.resolve('/api/v1/');
}
