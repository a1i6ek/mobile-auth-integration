import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// A sign-in as kept on the device, so the app opens signed in, even offline.
class StoredTokens {
  const StoredTokens({
    required this.accessToken,
    required this.accessExpiresAt,
    this.refreshToken,
    this.idToken,
  });

  final String accessToken;
  final DateTime accessExpiresAt;

  /// Only with the `offline_access` scope: renews the access token without the browser.
  final String? refreshToken;

  /// Who signed in (name, email, roles), and the hint that ends the session at sign-out.
  final String? idToken;
}

abstract interface class TokenStore {
  Future<StoredTokens?> read();
  Future<void> write(StoredTokens tokens);
  Future<void> clear();
}

/// Android Keystore and the iOS Keychain: on this device only, never in backups or iCloud.
class SecureTokenStore implements TokenStore {
  SecureTokenStore([FlutterSecureStorage? storage])
    : _storage =
          storage ??
          const FlutterSecureStorage(
            iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock_this_device),
          );

  static const _key = 'store.session.v2';
  static const _oldKey = 'store.tokens.v1';
  final FlutterSecureStorage _storage;

  @override
  Future<StoredTokens?> read() async {
    try {
      final raw = await _storage.read(key: _key);
      if (raw == null) return null;
      final json = jsonDecode(raw);
      if (json is! Map<String, Object?> ||
          json['access_token'] is! String ||
          json['expires_at'] is! int) {
        return null;
      }
      return StoredTokens(
        accessToken: json['access_token']! as String,
        accessExpiresAt: DateTime.fromMillisecondsSinceEpoch(json['expires_at']! as int),
        refreshToken: json['refresh_token'] as String?,
        idToken: json['id_token'] as String?,
      );
    } on Exception {
      // Unreadable (a restored backup, a changed key): start signed out.
      await clear();
      return null;
    }
  }

  @override
  Future<void> write(StoredTokens tokens) => _storage.write(
    key: _key,
    value: jsonEncode({
      'access_token': tokens.accessToken,
      'expires_at': tokens.accessExpiresAt.millisecondsSinceEpoch,
      'refresh_token': tokens.refreshToken,
      'id_token': tokens.idToken,
    }),
  );

  @override
  Future<void> clear() async {
    await _storage.delete(key: _key);
    await _storage.delete(key: _oldKey);
  }
}
