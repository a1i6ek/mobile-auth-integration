import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../api/models.dart';
import '../flow/ports.dart';

/// App Attest on iOS (`DCAppAttestService`, AppDelegate.swift) and Play Integrity's classic
/// request on Android (`IntegrityManager`, MainActivity.kt), over the server's challenge.
///
/// iOS: the first time, a key is made and attested over SHA-256(challenge), and its ID kept in
/// the Keychain; after that each start sends an assertion with it.
class PlatformAttestor implements Attestor {
  PlatformAttestor({
    this.cloudProjectNumber = '',
    FlutterSecureStorage? storage,
  }) : _storage =
           storage ??
           const FlutterSecureStorage(
             iOptions: IOSOptions(
               accessibility: KeychainAccessibility.first_unlock_this_device,
             ),
           );

  static const _channel = MethodChannel('com.avtotet.store/attestation');
  static const _keyIdKey = 'auth.app_attest_key.v1';

  /// Play Integrity for a build not installed from Play: its Google Cloud project.
  final String cloudProjectNumber;
  final FlutterSecureStorage _storage;

  @override
  Future<AttestationProof?> attest(String challenge) async {
    try {
      switch (defaultTargetPlatform) {
        case TargetPlatform.android:
          final token = await _channel.invokeMethod<String>('playIntegrity', {
            'nonce': challenge,
            if (cloudProjectNumber.isNotEmpty)
              'cloudProjectNumber': cloudProjectNumber,
          });
          return token == null
              ? null
              : AttestationProof(
                  challenge: challenge,
                  playIntegrityToken: token,
                );
        case TargetPlatform.iOS:
          final keyId = await _storage.read(key: _keyIdKey);
          final answer = await _channel.invokeMapMethod<String, String>(
            'appAttest',
            {'challenge': challenge, 'keyId': ?keyId},
          );
          final newKey = answer?['keyId'];
          if (answer == null || newKey == null) return null;
          if (answer['attestation'] case final attestation?) {
            await _storage.write(key: _keyIdKey, value: newKey);
            return AttestationProof(
              challenge: challenge,
              appleKeyId: newKey,
              appleAttestation: attestation,
            );
          }
          return AttestationProof(
            challenge: challenge,
            appleKeyId: newKey,
            appleAssertion: answer['assertion'] ?? '',
          );
        default:
          return null;
      }
    } on PlatformException {
      // A simulator, no Play services, a build Play doesn't know: the start goes without.
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  @override
  Future<void> forgetKey() => _storage.delete(key: _keyIdKey);
}
