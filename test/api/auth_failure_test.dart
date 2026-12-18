import 'package:flutter_test/flutter_test.dart';
import 'package:store/auth/api/auth_failure.dart';

void main() {
  AuthFailure from(
    int status,
    String code, {
    bool oauth = false,
    int? retryAfter,
  }) => AuthFailure.fromAnswer(
    status,
    oauth ? {'error': code} : {'code': code},
    retryAfter: retryAfter,
  );

  test('maps the server\'s problems and OAuth errors to failures', () {
    final cases = <(int, String, bool, Type)>[
      (401, 'invalid_credentials', false, InvalidCredentials),
      (400, 'code_invalid', false, CodeInvalid),
      (400, 'second_factor_invalid', false, CodeInvalid),
      (410, 'code_expired', false, CodeExpired),
      (410, 'code_attempts_used', false, CodeExpired),
      (410, 'request_expired', false, RequestExpired),
      (410, 'second_factor_expired', false, RequestExpired),
      (403, 'password_not_offered', false, PasswordNotOffered),
      (403, 'native_sign_in_off', false, NativeSignInOff),
      (400, 'unauthorized_client', true, NativeSignInOff),
      (400, 'attestation_failed', true, AttestationFailed),
      (400, 'invalid_grant', true, InvalidGrant),
      (400, 'password_too_short', false, PasswordRejected),
      (403, 'registration_closed', false, RegistrationClosed),
      (409, 'email_taken', false, EmailTaken),
      (403, 'account_blocked', false, AccountBlocked),
      (403, 'phone_country_not_allowed', false, PhoneRefused),
      (400, 'something_new', false, UnknownFailure),
      (502, '', false, ServerFailure),
    ];
    for (final (status, code, oauth, type) in cases) {
      expect(from(status, code, oauth: oauth).runtimeType, type, reason: code);
    }
  });

  test('a 429 is throttled, with Retry-After when the server sent it', () {
    expect(
      from(429, 'rate_limited', retryAfter: 12),
      isA<Throttled>().having((t) => t.retryAfter, 'after', 12),
    );
    expect(
      from(429, 'phone_throttled'),
      isA<Throttled>().having((t) => t.code, 'code', 'phone_throttled'),
    );
    expect(
      from(429, 'code_too_soon'),
      isA<Throttled>().having((t) => t.retryAfter, 'after', isNull),
    );
  });

  test('keeps the minimum length the server named', () {
    final failure = AuthFailure.fromAnswer(400, {
      'code': 'password_too_short',
      'params': {'min': 12},
    });
    expect(
      failure,
      isA<PasswordRejected>().having((p) => p.minLength, 'min', 12),
    );
  });
}
