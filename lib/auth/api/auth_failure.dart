// Every way a call to the identity server can fail, from the problem codes it defines
// (internal/authreq, internal/http/signedin, web/docs conventions.md) and the OAuth errors of
// its provider endpoints. Codes not mapped here stay [UnknownFailure] with their code.

import 'json.dart';

sealed class AuthFailure implements Exception {
  const AuthFailure();

  /// The server's code, or the app's own name for a failure the server never saw.
  String get code;

  /// From a problem (RFC 9457 `code`) or OAuth error (`error`) answer, with its status and
  /// `Retry-After`. The `detail` and `error_description` sentences are never kept: what the
  /// person reads comes from the app's own text.
  static AuthFailure fromAnswer(
    int status,
    JsonObject body, {
    int? retryAfter,
  }) {
    final code = switch (body.string('code')) {
      '' => body.string('error'),
      final code => code,
    };
    if (status == 429) {
      return Throttled(code: code.isEmpty ? 'rate_limited' : code, retryAfter);
    }
    return switch (code) {
      // A wrong password and an unknown account are the same answer (and a throttled
      // attempt is answered the same too).
      'invalid_credentials' || 'wrong_password' => const InvalidCredentials(),
      'code_invalid' || 'second_factor_invalid' => CodeInvalid(code),
      'code_expired' || 'code_attempts_used' => CodeExpired(code),
      'request_expired' || 'second_factor_expired' => RequestExpired(code),
      'password_not_offered' => const PasswordNotOffered(),
      // unauthorized_client is the start's answer for an application without native sign-in.
      'native_sign_in_off' || 'unauthorized_client' => NativeSignInOff(code),
      'attestation_failed' => const AttestationFailed(),
      'invalid_grant' => const InvalidGrant(),
      'password_too_short' => PasswordRejected(
        code,
        minLength: body.object('params').integer('min'),
      ),
      'password_too_long' ||
      'password_breached' ||
      'password_unchanged' => PasswordRejected(code),
      'reset_invalid' => const ResetInvalid(),
      'registration_closed' ||
      'social_registration_closed' => RegistrationClosed(code),
      'email_taken' => const EmailTaken(),
      'terms_required' => const TermsRequired(),
      'account_blocked' || 'social_blocked' => AccountBlocked(code),
      'sign_in_closed' => const SignInClosed(),
      'phone_invalid' ||
      'phone_country_not_allowed' ||
      'phone_undeliverable' ||
      'phone_channel_unavailable' ||
      'phone_send_failed' => PhoneRefused(code),
      'passkey_refused' || 'passkey_sign_in_failed' => PasskeyFailed(code),
      'two_step_not_offered' => const TwoStepNotOffered(),
      '' => ServerFailure(status),
      _ => UnknownFailure(code, status: status),
    };
  }

  @override
  String toString() => 'AuthFailure($code)';
}

final class InvalidCredentials extends AuthFailure {
  const InvalidCredentials();
  @override
  String get code => 'invalid_credentials';
}

final class CodeInvalid extends AuthFailure {
  const CodeInvalid([this.code = 'code_invalid']);
  @override
  final String code;
}

/// The code can no longer be proved: ask for another.
final class CodeExpired extends AuthFailure {
  const CodeExpired([this.code = 'code_expired']);
  @override
  final String code;
}

/// 429: wait [retryAfter] seconds when the server said.
final class Throttled extends AuthFailure {
  const Throttled(this.retryAfter, {this.code = 'rate_limited'});
  final int? retryAfter;
  @override
  final String code;
}

final class PasswordNotOffered extends AuthFailure {
  const PasswordNotOffered();
  @override
  String get code => 'password_not_offered';
}

/// The application may not sign in natively (now, or any more).
final class NativeSignInOff extends AuthFailure {
  const NativeSignInOff([this.code = 'native_sign_in_off']);
  @override
  final String code;
}

final class AttestationFailed extends AuthFailure {
  const AttestationFailed();
  @override
  String get code => 'attestation_failed';
}

/// The sign-in's handle (or its second factor's) ran out: start again.
final class RequestExpired extends AuthFailure {
  const RequestExpired([this.code = 'request_expired']);
  @override
  final String code;
}

/// The token endpoint refused the grant: the sign-in is over.
final class InvalidGrant extends AuthFailure {
  const InvalidGrant();
  @override
  String get code => 'invalid_grant';
}

final class PasswordRejected extends AuthFailure {
  const PasswordRejected(this.code, {this.minLength});
  @override
  final String code;
  final int? minLength;
}

final class ResetInvalid extends AuthFailure {
  const ResetInvalid();
  @override
  String get code => 'reset_invalid';
}

final class RegistrationClosed extends AuthFailure {
  const RegistrationClosed([this.code = 'registration_closed']);
  @override
  final String code;
}

final class EmailTaken extends AuthFailure {
  const EmailTaken();
  @override
  String get code => 'email_taken';
}

final class TermsRequired extends AuthFailure {
  const TermsRequired();
  @override
  String get code => 'terms_required';
}

final class AccountBlocked extends AuthFailure {
  const AccountBlocked([this.code = 'account_blocked']);
  @override
  final String code;
}

final class SignInClosed extends AuthFailure {
  const SignInClosed();
  @override
  String get code => 'sign_in_closed';
}

final class PhoneRefused extends AuthFailure {
  const PhoneRefused(this.code);
  @override
  final String code;
}

final class PasskeyFailed extends AuthFailure {
  const PasskeyFailed([this.code = 'passkey_refused']);
  @override
  final String code;
}

final class TwoStepNotOffered extends AuthFailure {
  const TwoStepNotOffered();
  @override
  String get code => 'two_step_not_offered';
}

/// The server could not be reached, or did not answer in time.
final class NetworkFailure extends AuthFailure {
  const NetworkFailure();
  @override
  String get code => 'network';
}

/// An answer without a code: a 5xx, a proxy's page.
final class ServerFailure extends AuthFailure {
  const ServerFailure(this.status);
  final int status;
  @override
  String get code => 'http_$status';
}

/// An answer that is not for this sign-in: a wrong `state`, `iss` or ID token, or a body that
/// is not what the endpoint answers.
final class UnexpectedAnswer extends AuthFailure {
  const UnexpectedAnswer(this.code);
  @override
  final String code;
}

/// A provider's own sign-in on the device failed: not set up for this app (the client ID, the
/// signing certificate), or no account on the device. [provider] is its slug, [reason] is the
/// SDK's, for logs only.
final class ProviderAppFailed extends AuthFailure {
  const ProviderAppFailed(this.provider, this.reason);
  final String provider;
  final String reason;
  @override
  String get code => 'provider_app_failed';
}

/// The person closed the browser or the provider's sheet. Never shown.
final class Cancelled extends AuthFailure {
  const Cancelled();
  @override
  String get code => 'cancelled';
}

final class UnknownFailure extends AuthFailure {
  const UnknownFailure(this.code, {this.status = 0});
  @override
  final String code;
  final int status;
}
