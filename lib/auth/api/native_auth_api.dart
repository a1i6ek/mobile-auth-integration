import 'auth_failure.dart';
import 'json.dart';
import 'models.dart';
import 'transport.dart';

/// The native sign-in API, `/api/v1/native/*` (ADR 0027), one method per endpoint. Every handle
/// travels in the body; no cookie is read or written.
class NativeAuthApi {
  NativeAuthApi(this._transport);

  final Transport _transport;

  static const _base = '/api/v1/native';

  Future<ChallengeResponse> challenge(String clientId) async =>
      ChallengeResponse.fromJson(
        await _transport.postJson('$_base/challenge', {'client_id': clientId}),
      );

  Future<StartResponse> start(StartRequest request) async {
    final answer = StartResponse.fromJson(
      await _transport.postJson('$_base/start', request.toJson()),
    );
    if (answer.request.isEmpty) {
      throw const UnexpectedAnswer('start_without_request');
    }
    return answer;
  }

  Future<StepResponse> password({
    required String request,
    required String email,
    required String password,
  }) => _step('/password', {
    'request': request,
    'email': email,
    'password': password,
  });

  Future<StepResponse> register({
    required String request,
    required String email,
    required String password,
    String firstName = '',
    String lastName = '',
    bool acceptTerms = false,
  }) => _step('/register', {
    'request': request,
    'email': email,
    'password': password,
    'first_name': firstName,
    'last_name': lastName,
    'accept_terms': acceptTerms,
  });

  /// Mails a reset link; answers alike for any address (`202 {"status":"sent"}`).
  Future<void> forgotPassword({
    required String request,
    required String email,
    String language = '',
  }) => _transport.postJson('$_base/forgot-password', {
    'request': request,
    'email': email,
    if (language.isNotEmpty) 'language': language,
  });

  /// Starts the emailed-code or the phone sign-in from what was typed (ADR 0032): the server
  /// reads it — an `@` is an address, anything else a number — and its reading decides which
  /// code follows; [channel] is used only for a number.
  Future<CodeChallenge> startCode({
    required String request,
    required String identifier,
    PhoneChannel? channel,
  }) async {
    final json = await _transport.postJson('$_base/login/start', {
      'request': request,
      'identifier': identifier,
      if (channel != null) 'channel': channel.wire,
    });
    return switch (json.string('kind')) {
      'phone' => CodeChallenge.phone(_inner(json, 'phone')),
      _ => CodeChallenge.email(_inner(json, 'code')),
    };
  }

  Future<CodeChallenge> resendEmail(String handle) async => CodeChallenge.email(
    _inner(
      await _transport.postJson('$_base/email/resend', {'handle': handle}),
      'code',
    ),
  );

  Future<StepResponse> emailCode({
    required String handle,
    required String code,
    bool acceptTerms = false,
  }) => _step('/email/code', {
    'handle': handle,
    'code': code,
    'accept_terms': acceptTerms,
  });

  Future<CodeChallenge> resendPhone({
    required String handle,
    required PhoneChannel channel,
  }) async => CodeChallenge.phone(
    _inner(
      await _transport.postJson('$_base/phone/resend', {
        'handle': handle,
        'channel': channel.wire,
      }),
      'phone',
    ),
  );

  Future<StepResponse> phoneCode({
    required String handle,
    required String code,
    bool acceptTerms = false,
  }) => _step('/phone/code', {
    'handle': handle,
    'code': code,
    'accept_terms': acceptTerms,
  });

  Future<PasskeyOffer> beginPasskey(String request) async {
    final offer = PasskeyOffer.fromJson(
      await _transport.postJson('$_base/passkey', {'request': request}),
    );
    if (offer.handle.isEmpty) {
      throw const UnexpectedAnswer('passkey_without_handle');
    }
    return offer;
  }

  /// [response] is the platform's WebAuthn credential JSON, unchanged.
  Future<StepResponse> finishPasskey({
    required String handle,
    required JsonObject response,
  }) => _step('/passkey/finish', {'handle': handle, 'response': response});

  /// An ID token from a provider's own SDK, which carries the start's `app_nonce`.
  Future<StepResponse> socialToken({
    required String slug,
    required String request,
    required String idToken,
    String firstName = '',
    String lastName = '',
  }) => _step('/social/${Uri.encodeComponent(slug)}', {
    'request': request,
    'id_token': idToken,
    if (firstName.isNotEmpty) 'first_name': firstName,
    if (lastName.isNotEmpty) 'last_name': lastName,
  });

  Future<SecondFactorOptions> secondFactorOptions(String handle) async =>
      SecondFactorOptions.fromJson(
        _inner(
          await _transport.postJson('$_base/second-factor/options', {
            'second_factor': handle,
          }),
          'second_factor',
        ),
      );

  Future<StepResponse> secondFactorCode({
    required String handle,
    required String code,
  }) => _step('/second-factor', {'second_factor': handle, 'code': code});

  Future<StepResponse> secondFactorPasskey({
    required String handle,
    required JsonObject response,
  }) => _step('/second-factor', {'second_factor': handle, 'passkey': response});

  Future<AuthenticatorSetup> beginAuthenticator(String handle) async =>
      AuthenticatorSetup.fromJson(
        _inner(
          await _transport.postJson('$_base/second-factor/authenticator', {
            'second_factor': handle,
          }),
          'authenticator',
        ),
      );

  Future<StepResponse> confirmAuthenticator({
    required String handle,
    required String code,
  }) => _step('/second-factor/authenticator/confirm', {
    'second_factor': handle,
    'code': code,
  });

  Future<StepResponse> leaveSecondFactor(String handle) =>
      _step('/second-factor/leave', {'second_factor': handle});

  Future<StepResponse> agreements({
    required String request,
    required bool yes,
  }) => _step('/agreements', {'request': request, 'yes': yes});

  Future<StepResponse> consent({required String request, required bool yes}) =>
      _step('/consent', {'request': request, 'yes': yes});

  /// Sets a new password with a reset token (the account API): the answer to
  /// `password_change_required`.
  Future<void> resetPassword({
    required String token,
    required String password,
  }) => _transport.postJson('/api/v1/auth/reset-password', {
    'token': token,
    'password': password,
  });

  Future<StepResponse> _step(String path, JsonObject body) async =>
      StepResponse.fromJson(await _transport.postJson('$_base$path', body));

  static JsonObject _inner(JsonObject json, String key) =>
      json.objectOrNull(key) ?? (throw UnexpectedAnswer('missing_$key'));
}
