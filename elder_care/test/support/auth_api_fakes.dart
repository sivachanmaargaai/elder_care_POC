import 'dart:convert';
import 'package:elder_care/features/auth/data/datasources/refresh_token_store.dart';
import 'package:http/http.dart' as http;

class MemoryRefreshTokens implements RefreshTokenStore {
  String? value;
  final writes = <String>[];
  bool failWrite = false;
  MemoryRefreshTokens([this.value]);
  @override
  Future<String?> read() async => value;
  @override
  Future<void> write(String token) async {
    if (failWrite) throw StateError('Storage unavailable');
    value = token;
    writes.add(token);
  }

  @override
  Future<void> delete() async {
    value = null;
  }
}

Map<String, dynamic> apiUser({String name = 'Backend User'}) => {
  'id': 7,
  'full_name': name,
  'email': 'demo@example.com',
  'phone_number': '+919000000001',
  'is_active': true,
  'created_at': '2026-12-01T00:00:00Z',
};
Map<String, dynamic> apiTokens([int version = 1]) => {
  'access_token': 'access-$version',
  'refresh_token': 'refresh-$version',
  'expires_in': 900,
  'token_type': 'bearer',
};
Map<String, dynamic> apiLogin([int version = 1]) => {
  'user': apiUser(),
  'tokens': apiTokens(version),
};
http.Response apiResponse(Object body, [int status = 200]) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json'},
);
