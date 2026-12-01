import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'minutes_client.dart';

/// One encrypted record keeps rotating refresh/access tokens together.
class SecureMinutesTokenStore implements MinutesTokenStore {
  static const _key = 'deepsound.minutes.session.v1';
  static const _storage = FlutterSecureStorage(
    mOptions: MacOsOptions(usesDataProtectionKeychain: false),
  );

  @override
  Future<Map<String, dynamic>?> read() async {
    final value = await _storage.read(key: _key);
    if (value == null) return null;
    try {
      final token = jsonDecode(value);
      if (token is Map<String, dynamic>) return token;
    } on FormatException {
      // A damaged session requires sign-in, never a plain-text fallback.
    }
    await clear();
    return null;
  }

  @override
  Future<void> write(Map<String, dynamic> token) =>
      _storage.write(key: _key, value: jsonEncode(token));

  @override
  Future<void> clear() => _storage.delete(key: _key);
}
