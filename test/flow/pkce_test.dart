import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:store/auth/flow/pkce.dart';

void main() {
  test('S256 matches RFC 7636 appendix B', () {
    final pkce = Pkce.fromVerifier(
      'dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk',
    );
    expect(pkce.challenge, 'E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM');
  });

  test(
    'a verifier is 32 random bytes, base64url without padding (43 characters)',
    () {
      final pkce = Pkce.generate();
      expect(pkce.verifier, hasLength(43));
      expect(pkce.verifier, matches(RegExp(r'^[A-Za-z0-9_-]+$')));
      expect(Pkce.generate().verifier, isNot(pkce.verifier));
    },
  );

  test('a sign-in\'s secrets are its own, and gone once cleared', () {
    final secrets = SignInSecrets(random: Random(1));
    expect(secrets.state, isNot(secrets.nonce));
    expect(Pkce.challengeFor(secrets.verifier), secrets.challenge);
    secrets.clear();
    expect(secrets.cleared, isTrue);
    expect(() => secrets.verifier, throwsStateError);
    expect(() => secrets.state, throwsStateError);
  });
}
