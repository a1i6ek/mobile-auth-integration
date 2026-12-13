import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';

/// What one sign-in is bound by: a PKCE verifier (RFC 7636, S256), `state` to recognise its
/// answer, and `nonce` to recognise its ID token. Kept in memory only, for that sign-in.
class SignInSecrets {
  SignInSecrets() : verifier = _random(32), state = _random(16), nonce = _random(16);

  final String verifier;
  final String state;
  final String nonce;

  String get challenge =>
      base64Url.encode(sha256.convert(ascii.encode(verifier)).bytes).replaceAll('=', '');

  static final _secure = Random.secure();

  static String _random(int bytes) =>
      base64Url.encode(List<int>.generate(bytes, (_) => _secure.nextInt(256))).replaceAll('=', '');
}
