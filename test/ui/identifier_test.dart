import 'package:flutter_test/flutter_test.dart';
import 'package:store/auth/ui/identifier.dart';

void main() {
  test('reads an address, a number, or neither', () {
    const both = (email: true, phone: true);
    final cases = <(String, ({bool email, bool phone}), IdentifierKind)>[
      ('', both, IdentifierKind.none),
      ('  ', both, IdentifierKind.none),
      ('a@example.com', both, IdentifierKind.email),
      ('+996 555 123-456', both, IdentifierKind.phone),
      ('(555) 123.456', both, IdentifierKind.phone),
      ('0555123456', both, IdentifierKind.phone),
      ('bob', both, IdentifierKind.none),
      ('+', both, IdentifierKind.none),
      ('12a', both, IdentifierKind.none),
      // One way offered: what is typed is that, and the server judges it.
      ('bob', (email: true, phone: false), IdentifierKind.email),
      ('555', (email: true, phone: false), IdentifierKind.email),
      ('bob', (email: false, phone: true), IdentifierKind.phone),
      ('a@example.com', (email: false, phone: true), IdentifierKind.phone),
    ];
    for (final (typed, offered, want) in cases) {
      expect(
        identifierKind(typed, email: offered.email, phone: offered.phone),
        want,
        reason: '"$typed" with $offered',
      );
    }
  });
}
