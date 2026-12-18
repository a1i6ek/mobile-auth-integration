import 'package:flutter_test/flutter_test.dart';
import 'package:store/auth/ui/identifier.dart';

void main() {
  test('an address has something on each side of an @', () {
    for (final (typed, want) in [
      ('a@example.com', true),
      ('  a@b  ', true),
      ('bob', false),
      ('@example.com', false),
      ('a@', false),
      ('', false),
    ]) {
      expect(looksLikeEmail(typed), want, reason: typed);
    }
  });

  test('a number is digits with the usual separators', () {
    for (final (typed, want) in [
      ('+996 555 123-456', true),
      ('(555) 123.456', true),
      ('0555123456', true),
      ('+', false),
      ('12a', false),
      ('a@example.com', false),
      ('', false),
    ]) {
      expect(looksLikePhone(typed), want, reason: typed);
    }
  });

  test('a leading + carries its own country code', () {
    expect(hasCountryCode(' +996 555'), isTrue);
    expect(hasCountryCode('555'), isFalse);
  });
}
