import 'package:flutter_secure_storage/flutter_secure_storage.dart';

abstract interface class RefreshTokenStore {
  Future<String?> read();
  Future<void> write(String token);
  Future<void> delete();
}

class SecureRefreshTokenStore implements RefreshTokenStore {
  final FlutterSecureStorage storage;
  final String key;

  SecureRefreshTokenStore({
    required Uri server,
    this.storage = const FlutterSecureStorage(),
  }) : key = 'eldercare.refresh.${Uri.encodeComponent(server.toString())}';

  @override
  Future<String?> read() => storage.read(key: key);
  @override
  Future<void> write(String token) => storage.write(key: key, value: token);
  @override
  Future<void> delete() => storage.delete(key: key);
}
