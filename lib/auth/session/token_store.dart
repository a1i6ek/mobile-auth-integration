import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../flow/ports.dart';

/// What is kept on the device to stay signed in: the refresh token and the ID token. The
/// access token never is: it lives in memory, and a restored session starts by refreshing.
class StoredTokens {
  const StoredTokens({
    required this.refreshToken,
    this.idToken,
    this.signedInWith = SignedInWith.other,
  });

  final String refreshToken;
  final String? idToken;
  final SignedInWith signedInWith;

  @override
  String toString() => 'StoredTokens(…)'; // never a token
}

abstract interface class TokenStore {
  Future<StoredTokens?> read();
  Future<void> write(StoredTokens tokens);
  Future<void> clear();
}

/// The iOS Keychain (this device only, after first unlock: never in backups or on another
/// device) and the Android Keystore (AES-GCM, its key wrapped by a Keystore RSA key).
class SecureTokenStore implements TokenStore {
  SecureTokenStore([FlutterSecureStorage? storage])
    : _storage =
          storage ??
          const FlutterSecureStorage(
            iOptions: IOSOptions(
              accessibility: KeychainAccessibility.first_unlock_this_device,
            ),
            aOptions: AndroidOptions(),
          );

  static const _key = 'auth.session.v3';

  /// What earlier versions of the app kept (with the access token): removed on sight.
  static const _oldKeys = ['store.session.v2', 'store.tokens.v1'];
  final FlutterSecureStorage _storage;

  @override
  Future<StoredTokens?> read() async {
    try {
      final raw = await _storage.read(key: _key);
      if (raw == null) return null;
      final json = jsonDecode(raw);
      if (json is! Map<String, Object?>) return null;
      final refresh = json['refresh_token'];
      if (refresh is! String || refresh.isEmpty) return null;
      return StoredTokens(
        refreshToken: refresh,
        idToken: json['id_token'] as String?,
        signedInWith: SignedInWith.named(json['signed_in_with']),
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
      'refresh_token': tokens.refreshToken,
      'id_token': tokens.idToken,
      'signed_in_with': tokens.signedInWith.name,
    }),
  );

  @override
  Future<void> clear() async {
    await _storage.delete(key: _key);
    for (final key in _oldKeys) {
      await _storage.delete(key: key);
    }
  }
}
