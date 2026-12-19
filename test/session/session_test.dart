import 'package:flutter_test/flutter_test.dart';
import 'package:store/auth/flow/ports.dart';
import 'package:store/auth/session/session.dart';

void main() {
  test('shows the number or the address the person signed in with', () {
    const both = {'email': 'ada@example.com', 'phone_number': '+996555123456'};
    final cases = <(Map<String, Object?>, SignedInWith, String?)>[
      (both, SignedInWith.phone, '+996555123456'),
      (both, SignedInWith.email, 'ada@example.com'),
      (both, SignedInWith.other, '+996555123456'),
      ({'email': 'ada@example.com'}, SignedInWith.phone, 'ada@example.com'),
      ({'phone_number': '+996555123456'}, SignedInWith.email, '+996555123456'),
      ({'email': ''}, SignedInWith.email, null),
      (<String, Object?>{}, SignedInWith.other, null),
    ];
    for (final (claims, via, want) in cases) {
      expect(contactOf(claims, via), want, reason: '$claims by $via');
    }
  });

  test('an unknown stored value reads as other', () {
    expect(SignedInWith.named('phone'), SignedInWith.phone);
    expect(SignedInWith.named('fax'), SignedInWith.other);
    expect(SignedInWith.named(null), SignedInWith.other);
  });
}
