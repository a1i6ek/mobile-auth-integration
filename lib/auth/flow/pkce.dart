import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';

/// RFC 7636, S256 only.
class Pkce {
  const Pkce._(this.verifier, this.challenge);

  /// 32 random bytes: a 43-character verifier.
  factory Pkce.generate([Random? random]) =>
      Pkce.fromVerifier(randomToken(32, random));

  factory Pkce.fromVerifier(String verifier) =>
      Pkce._(verifier, challengeFor(verifier));

  final String verifier;
  final String challenge;

  static String challengeFor(String verifier) =>
      base64UrlNoPad(sha256.convert(ascii.encode(verifier)).bytes);

  @override
  String toString() => 'Pkce(…)';
}

/// What binds one sign-in: the PKCE pair, `state` for its answer and `nonce` for its ID token.
/// In memory only, for that sign-in; [clear] drops them when it ends.
class SignInSecrets {
  SignInSecrets({Random? random})
    : _pkce = Pkce.generate(random),
      _state = randomToken(16, random),
      _nonce = randomToken(16, random);

  Pkce? _pkce;
  String? _state;
  String? _nonce;

  String get verifier =>
      _pkce?.verifier ?? (throw StateError('sign-in secrets cleared'));
  String get challenge =>
      _pkce?.challenge ?? (throw StateError('sign-in secrets cleared'));
  String get state => _state ?? (throw StateError('sign-in secrets cleared'));
  String get nonce => _nonce ?? (throw StateError('sign-in secrets cleared'));

  bool get cleared => _pkce == null;

  void clear() {
    _pkce = null;
    _state = null;
    _nonce = null;
  }

  @override
  String toString() => 'SignInSecrets(…)';
}

final _secure = Random.secure();

String randomToken(int bytes, [Random? random]) {
  final source = random ?? _secure;
  return base64UrlNoPad(List<int>.generate(bytes, (_) => source.nextInt(256)));
}

String base64UrlNoPad(List<int> bytes) =>
    base64Url.encode(bytes).replaceAll('=', '');
