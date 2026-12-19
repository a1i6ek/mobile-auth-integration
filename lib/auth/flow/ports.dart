// What the sign-in engine needs from the platform, as interfaces: the engine stays testable
// without a device, and each has its platform implementation beside the code that owns it
// (attestation/, social/, session/).

import '../api/json.dart';
import '../api/models.dart';

/// How the person proved who they are at sign-in: a code to their phone number, their email
/// address (a code or the password), or something else (a provider, a passkey). The server's
/// `amr` says `otp` for both codes, so the app records it.
enum SignedInWith {
  phone,
  email,
  other;

  static SignedInWith named(Object? name) =>
      values.where((one) => one.name == name).firstOrNull ?? other;
}

/// App Attest or Play Integrity over a challenge. Answers null when this device cannot attest
/// (a simulator, no Play services); throws nothing.
abstract interface class Attestor {
  Future<AttestationProof?> attest(String challenge);

  /// Forgets the App Attest key, after the server refused it: the next [attest] makes and
  /// attests a new one.
  Future<void> forgetKey();
}

/// The system's authentication browser (ASWebAuthenticationSession, a Custom Tab). Answers the
/// URL it came back to; throws `Cancelled` when the person closed it.
abstract interface class BrowserAuth {
  Future<Uri> open(Uri url, {required String callbackScheme});
}

/// An ID token from a provider's own SDK.
class ProviderToken {
  const ProviderToken({
    required this.idToken,
    this.firstName = '',
    this.lastName = '',
  });
  final String idToken;

  /// Apple gives the name to the app only, the first time.
  final String firstName;
  final String lastName;

  @override
  String toString() => 'ProviderToken(…)';
}

/// The SDK could not be used here (not installed, not configured, not this platform): the
/// sign-in goes on in the browser.
class ProviderUnavailable implements Exception {
  const ProviderUnavailable(this.reason);
  final String reason;

  @override
  String toString() => 'ProviderUnavailable($reason)';
}

/// A provider's own SDK, for the kinds it can sign in with.
abstract interface class ProviderSdk {
  /// It can sign in with [provider] on this platform, with this app's configuration.
  bool supports(ProviderOption provider);

  /// Whether a [ProviderUnavailable] sends the person to the browser. False for a provider
  /// that signs in only on the device: its failure is shown instead.
  bool get fallsBackToBrowser;

  /// An ID token carrying [nonce] as it is. Throws `Cancelled` when the person backed out and
  /// [ProviderUnavailable] when the browser should be used instead.
  Future<ProviderToken> signIn(
    ProviderOption provider, {
    required String nonce,
  });
}

/// The platform's passkeys: the server's WebAuthn request options in, the credential JSON out.
/// Throws `Cancelled` or `PasskeyFailed`.
abstract interface class PasskeyPlatform {
  Future<JsonObject> get(JsonObject options);
}

/// Where a finished sign-in's tokens go (the session).
abstract interface class TokenSink {
  /// [via]: what the person proved, for the app to show the number or address they used.
  Future<void> signedIn(
    TokenResponse tokens, {
    SignedInWith via = SignedInWith.other,
  });
}
