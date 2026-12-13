import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Has Apple or Google vouch for a sign-in's start: it comes from this app, as published, on a
/// real device (docs: "Proving it is your app"). Answers the fields for the start's
/// `attestation`, beside the challenge, or null when this device cannot.
abstract interface class Attestor {
  Future<Map<String, String>?> attest(String challenge, {String cloudProject = ''});

  /// Forgets the App Attest key, after the server refused it.
  Future<void> forgetKey();
}

/// Play Integrity (a classic request, the challenge as its nonce) on Android; App Attest on iOS,
/// with a key attested once per install and kept by its ID in the Keychain.
class PlatformAttestor implements Attestor {
  const PlatformAttestor([this._storage = const FlutterSecureStorage()]);

  static const _channel = MethodChannel('com.avtotet.store/attestation');
  static const _keyIdKey = 'store.app_attest_key.v1';
  final FlutterSecureStorage _storage;

  @override
  Future<Map<String, String>?> attest(String challenge, {String cloudProject = ''}) async {
    try {
      if (Platform.isAndroid) {
        final token = await _channel.invokeMethod<String>('playIntegrity', {
          'nonce': challenge,
          if (cloudProject.isNotEmpty) 'cloudProjectNumber': cloudProject,
        });
        return token == null ? null : {'play_integrity_token': token};
      }
      if (Platform.isIOS) {
        final keyId = await _storage.read(key: _keyIdKey);
        final answer = await _channel.invokeMapMethod<String, String>('appAttest', {
          'challenge': challenge,
          'keyId': ?keyId,
        });
        if (answer == null) return null;
        final newKey = answer['keyId']!;
        if (answer['attestation'] case final attestation?) {
          await _storage.write(key: _keyIdKey, value: newKey);
          return {'apple_key_id': newKey, 'apple_attestation': attestation};
        }
        return {'apple_key_id': newKey, 'apple_assertion': answer['assertion']!};
      }
    } on PlatformException {
      // No Play services, a simulator, a build Play does not know: the start goes without.
    } on MissingPluginException {
      // Tests and platforms without the channel.
    }
    return null;
  }

  @override
  Future<void> forgetKey() => _storage.delete(key: _keyIdKey);
}
