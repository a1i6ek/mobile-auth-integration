import 'package:flutter/services.dart';
import 'package:passkeys/authenticator.dart';
import 'package:passkeys/types.dart';

import '../api/auth_failure.dart';
import '../api/json.dart';
import '../flow/ports.dart';

/// The platform's passkeys (Credential Manager, ASAuthorization). The server's WebAuthn request
/// options go in as they came (`rpId`, `challenge`, `allowCredentials`, `userVerification`,
/// `timeout`); the credential comes back as standard WebAuthn JSON.
///
/// Needs the issuer's domain associated with the app: `webcredentials:` on iOS, and
/// assetlinks.json at the issuer, which the server publishes for the application's builds.
class PlatformPasskeys implements PasskeyPlatform {
  PlatformPasskeys([PasskeyAuthenticator? authenticator])
    : _authenticator = authenticator ?? PasskeyAuthenticator();

  final PasskeyAuthenticator _authenticator;

  @override
  Future<JsonObject> get(JsonObject options) async {
    try {
      final request = AuthenticateRequestType.fromJson(
        Map<String, dynamic>.of(options),
        preferImmediatelyAvailableCredentials: false,
      );
      final response = await _authenticator.authenticate(request);
      return response.toJson();
    } on PasskeyAuthCancelledException {
      throw const Cancelled();
    } on NoCredentialsAvailableException {
      throw const PasskeyFailed('passkey_none');
    } on PlatformException {
      throw const PasskeyFailed('passkey_unavailable');
    } on Exception {
      throw const PasskeyFailed('passkey_unavailable');
    }
  }
}
