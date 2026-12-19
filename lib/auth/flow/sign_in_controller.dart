import 'dart:async';

import 'package:flutter/foundation.dart';

import '../api/auth_failure.dart';
import '../api/json.dart';
import '../api/models.dart';
import '../api/native_auth_api.dart';
import '../api/oauth_api.dart';
import 'pkce.dart';
import 'ports.dart';
import 'sign_in_state.dart';

/// What the person typed, kept across a quiet restart of an expired sign-in.
class SignInDraft {
  String email = '';
  String phone = '';
  String country = '';
  PhoneChannel? channel;
  String firstName = '';
  String lastName = '';
}

/// The sign-in, as a state machine over the native sign-in API. No widget: the screens read
/// [state], [busy] and [error] and call the methods here.
///
/// One sign-in at a time: [start] makes its secrets (PKCE, `state`, `nonce`), which live in
/// memory only and are cleared when it ends.
class SignInController extends ChangeNotifier {
  SignInController({
    required this._api,
    required this._oauth,
    required this.issuer,
    required this.clientId,
    required this.redirectUri,
    required this.scope,
    this.resource = '',
    required this._sink,
    this._attestor,
    this._browser,
    List<ProviderSdk> providerSdks = const [],
    this._passkeys,
    DateTime Function()? clock,
  }) : _sdks = providerSdks,
       _now = clock ?? DateTime.now;

  final NativeAuthApi _api;
  final OAuthApi _oauth;
  final TokenSink _sink;

  /// What this sign-in proves, kept with the session.
  SignedInWith _via = SignedInWith.other;
  final Attestor? _attestor;
  final BrowserAuth? _browser;
  final List<ProviderSdk> _sdks;
  final PasskeyPlatform? _passkeys;
  final DateTime Function() _now;

  final String issuer;
  final String clientId;
  final String redirectUri;
  final String scope;

  /// The API the access token is for (RFC 8707), its audience; empty: the identity server only.
  final String resource;

  /// A handle this close to its end is replaced before use rather than sent.
  static const expiryMargin = Duration(seconds: 30);

  final draft = SignInDraft();

  SignInState _state = const SignInLoading();
  SignInState get state => _state;

  /// A call is under way: the screens disable their buttons.
  bool _busy = false;
  bool get busy => _busy;

  /// The last call's refusal, shown on the current screen; cleared by the next call.
  AuthFailure? _error;
  AuthFailure? get error => _error;

  SignInMenu? _menu;
  SignInMenu? get menu => _menu;

  SignInSecrets? _secrets;
  Authorized? _awaitingRecoveryAck;
  bool _disposed = false;

  // ---------------------------------------------------------------------------------------
  // Starting

  /// Starts a sign-in: a challenge, attested when the application checks it, then the
  /// authorization request with PKCE. The flow is read anew every time: never cached.
  Future<void> start() => _run(() async {
    _set(const SignInLoading());
    await _begin();
    _set(ChooseMethod(_menu!));
  }, terminal: true);

  /// A new sign-in in place of an expired one, keeping [draft].
  Future<void> _begin() async {
    _secrets?.clear();
    final secrets = SignInSecrets();
    final started = await _startWithAttestation(secrets);
    _secrets = secrets;
    _menu = SignInMenu(started);
  }

  Future<StartResponse> _startWithAttestation(
    SignInSecrets secrets, {
    bool fresh = false,
  }) async {
    final challenge = await _api.challenge(clientId);
    AttestationProof? proof;
    if (challenge.attestation != AttestationMode.off &&
        challenge.challenge.isNotEmpty) {
      proof = await _attest(challenge.challenge);
      // Monitor (or a mode this app doesn't know) only counts: go on without.
      if (proof == null && challenge.attestation == AttestationMode.required) {
        throw const AttestationFailed();
      }
    }
    try {
      return await _api.start(
        StartRequest(
          clientId: clientId,
          redirectUri: redirectUri,
          scope: scope,
          state: secrets.state,
          nonce: secrets.nonce,
          codeChallenge: secrets.challenge,
          resource: resource,
          attestation: proof,
        ),
      );
    } on AttestationFailed {
      // An App Attest key the server no longer knows (a reinstall, a year unused): attest a
      // new one, once.
      if (fresh || proof == null || !proof.isAppleAssertion) rethrow;
      await _attestor?.forgetKey();
      return _startWithAttestation(secrets, fresh: true);
    }
  }

  Future<AttestationProof?> _attest(String challenge) async {
    try {
      return await _attestor?.attest(challenge);
    } on Object {
      return null;
    }
  }

  // ---------------------------------------------------------------------------------------
  // Ways in

  /// Back to the first screen of the same sign-in.
  void back() {
    _error = null;
    if (_menu case final menu?) _set(ChooseMethod(menu));
  }

  /// The address typed: an emailed code where the flow offers one, else the password.
  Future<void> continueWithEmail(String email) async {
    draft.email = email.trim();
    final menu = _menu;
    if (menu == null) return;
    if (menu.emailCode) return sendEmailCode(draft.email);
    if (menu.password) {
      _error = null;
      _set(PasswordEntry(draft.email));
    }
  }

  /// "Use my password instead".
  void usePassword() {
    _error = null;
    if (_menu?.password ?? false) _set(PasswordEntry(draft.email));
  }

  void showRegister() {
    _error = null;
    if (_menu?.canRegister ?? false) _set(const RegisterEntry());
  }

  void showForgotPassword() {
    _error = null;
    if (_menu?.canResetPassword ?? false) _set(const ForgotPassword());
  }

  Future<void> submitPassword(String email, String password) => _run(() async {
    _via = SignedInWith.email;
    draft.email = email.trim();
    final step = await _withRequest(
      (request) => _api.password(
        request: request,
        email: draft.email,
        password: password,
      ),
    );
    await handleStep(step);
  });

  Future<void> submitRegister({
    required String email,
    required String password,
    String firstName = '',
    String lastName = '',
    bool acceptTerms = false,
  }) => _run(() async {
    _via = SignedInWith.email;
    draft
      ..email = email.trim()
      ..firstName = firstName.trim()
      ..lastName = lastName.trim();
    final step = await _withRequest(
      (request) => _api.register(
        request: request,
        email: draft.email,
        password: password,
        firstName: draft.firstName,
        lastName: draft.lastName,
        acceptTerms: acceptTerms,
      ),
    );
    await handleStep(step);
  });

  Future<void> submitForgotPassword(String email, {String language = ''}) =>
      _run(() async {
        draft.email = email.trim();
        await _withRequest(
          (request) => _api.forgotPassword(
            request: request,
            email: draft.email,
            language: language,
          ),
        );
        _set(const ForgotPassword(sent: true));
      });

  Future<void> sendEmailCode(String email) => _run(() async {
    draft.email = email.trim();
    await _startCode(draft.email);
  });

  Future<void> sendPhoneCode(String phone, PhoneChannel channel) =>
      _run(() async {
        draft
          ..phone = phone.trim()
          ..channel = channel;
        await _startCode(draft.phone, channel: channel);
      });

  /// One start for both (`POST /api/v1/native/login/start`): the server reads what was typed,
  /// and its reading, not the field it came from, decides which code screen follows.
  Future<void> _startCode(String identifier, {PhoneChannel? channel}) async {
    final challenge = await _withRequest(
      (request) => _api.startCode(
        request: request,
        identifier: identifier,
        channel: channel,
      ),
    );
    _via = challenge.byPhone ? SignedInWith.phone : SignedInWith.email;
    _set(
      challenge.byPhone ? PhoneCodeEntry(challenge) : EmailCodeEntry(challenge),
    );
  }

  /// Another code, by [channel] for a phone (another of the challenge's channels).
  Future<void> resendCode({PhoneChannel? channel}) => _run(() async {
    switch (_state) {
      case EmailCodeEntry(:final handle):
        _set(EmailCodeEntry(await _handled(() => _api.resendEmail(handle))));
      case PhoneCodeEntry(:final handle, channel: final current):
        final by = channel ?? current;
        _set(
          PhoneCodeEntry(
            await _handled(() => _api.resendPhone(handle: handle, channel: by)),
          ),
        );
      default:
        return;
    }
  });

  Future<void> submitCode(String code, {bool acceptTerms = false}) =>
      _run(() async {
        final typed = code.replaceAll(RegExp(r'\s'), '');
        final step = switch (_state) {
          EmailCodeEntry(:final handle) => await _handled(
            () => _api.emailCode(
              handle: handle,
              code: typed,
              acceptTerms: acceptTerms,
            ),
          ),
          PhoneCodeEntry(:final handle) => await _handled(
            () => _api.phoneCode(
              handle: handle,
              code: typed,
              acceptTerms: acceptTerms,
            ),
          ),
          _ => null,
        };
        if (step != null) await handleStep(step);
      });

  /// A passkey alone, through the platform's sheet.
  Future<void> signInWithPasskey() => _run(() async {
    _via = SignedInWith.other;
    final passkeys = _passkeys;
    if (passkeys == null) throw const PasskeyFailed('passkey_unavailable');
    final previous = _state;
    final offer = await _withRequest(_api.beginPasskey);
    _set(const PasskeyPending());
    final JsonObject credential;
    try {
      credential = await passkeys.get(offer.options);
    } on Object {
      _set(previous);
      rethrow;
    }
    await handleStep(
      await _handled(
        () => _api.finishPasskey(handle: offer.handle, response: credential),
      ),
    );
  });

  /// A social provider: its SDK where the server takes its tokens and the app has it, else the
  /// system browser. An SDK that cannot be used falls back to the browser unless it signs in
  /// only on the device (Google). An unknown kind always takes the browser.
  Future<void> signInWithProvider(ProviderOption provider) => _run(() async {
    _via = SignedInWith.other;
    await _refreshIfExpiring();
    final current = _providerNamed(provider.slug) ?? provider;
    final sdk = current.appTokens && current.knownKind != ProviderKind.unknown
        ? _sdks.where((sdk) => sdk.supports(current)).firstOrNull
        : null;
    if (sdk != null) {
      try {
        final token = await sdk.signIn(current, nonce: _menu!.start.appNonce);
        // The token carries this request's nonce: a restarted sign-in could not take it.
        final step = await _handled(
          () => _api.socialToken(
            slug: current.slug,
            request: _menu!.start.request,
            idToken: token.idToken,
            firstName: token.firstName,
            lastName: token.lastName,
          ),
        );
        await handleStep(step);
        return;
      } on ProviderUnavailable catch (e) {
        if (!sdk.fallsBackToBrowser) {
          throw ProviderAppFailed(current.slug, e.reason);
        }
      }
    }
    await _signInInBrowser(current);
  });

  Future<void> _signInInBrowser(ProviderOption provider) async {
    final browser = _browser;
    final url = Uri.tryParse(provider.browserUrl);
    if (browser == null || url == null || !_isIssuerUrl(url)) {
      throw const UnexpectedAnswer('browser_url');
    }
    final callback = await browser.open(
      url,
      callbackScheme: Uri.parse(redirectUri).scheme,
    );
    if (!isRedirect(callback, redirectUri)) {
      throw const UnexpectedAnswer('browser_redirect');
    }
    final query = callback.queryParameters;
    // An error comes back with the state too (RFC 6749 §4.1.2.1): one this sign-in did not send
    // is not its answer.
    final secrets = _secrets;
    if (secrets == null || secrets.cleared || query['state'] != secrets.state) {
      throw const UnexpectedAnswer('state_mismatch');
    }
    if (query['error'] case final String error) {
      return handleStep(
        Refused(error: error, description: query['error_description'] ?? ''),
      );
    }
    await handleStep(
      Authorized(
        code: query['code'] ?? '',
        state: query['state'] ?? '',
        issuer: query['iss'] ?? '',
      ),
    );
  }

  /// Only the issuer's own pages open in the browser.
  bool _isIssuerUrl(Uri url) {
    final expected = Uri.parse(issuer);
    return url.scheme == expected.scheme &&
        url.host == expected.host &&
        url.port == expected.port;
  }

  ProviderOption? _providerNamed(String slug) =>
      _menu?.start.providers.where((p) => p.slug == slug).firstOrNull;

  // ---------------------------------------------------------------------------------------
  // After the first factor

  Future<void> submitSecondFactor(String code) => _run(() async {
    if (_state case SecondFactorEntry(:final handle)) {
      final typed = code.replaceAll(RegExp(r'\s'), '');
      await handleStep(
        await _handled(
          () => _api.secondFactorCode(handle: handle, code: typed),
        ),
      );
    }
  });

  Future<void> secondFactorWithPasskey() => _run(() async {
    if (_state case SecondFactorEntry(:final handle, :final options)) {
      final passkeys = _passkeys;
      final request = options.passkey;
      if (passkeys == null || request == null) {
        throw const PasskeyFailed('passkey_unavailable');
      }
      final credential = await passkeys.get(request);
      await handleStep(
        await _handled(
          () => _api.secondFactorPasskey(handle: handle, response: credential),
        ),
      );
    }
  });

  /// "Not now": the server answers `refused`.
  Future<void> leaveSecondFactor() => _run(() async {
    final handle = switch (_state) {
      SecondFactorEntry(:final handle) ||
      EnrolAuthenticator(:final handle) => handle,
      _ => null,
    };
    if (handle != null) {
      await handleStep(await _handled(() => _api.leaveSecondFactor(handle)));
    }
  });

  Future<void> confirmAuthenticator(String code) => _run(() async {
    if (_state case EnrolAuthenticator(:final handle)) {
      final typed = code.replaceAll(RegExp(r'\s'), '');
      await handleStep(
        await _handled(
          () => _api.confirmAuthenticator(handle: handle, code: typed),
        ),
      );
    }
  });

  /// The recovery codes were seen: finish the sign-in.
  Future<void> acknowledgeRecoveryCodes() => _run(() async {
    final authorized = _awaitingRecoveryAck;
    _awaitingRecoveryAck = null;
    if (authorized != null) await _finish(authorized);
  });

  Future<void> answerAgreements({required bool yes}) => _run(() async {
    final request = _menu?.start.request;
    if (_state is AgreementsStep && request != null) {
      await handleStep(
        await _handled(() => _api.agreements(request: request, yes: yes)),
      );
    }
  });

  Future<void> answerConsent({required bool yes}) => _run(() async {
    final request = _menu?.start.request;
    if (_state is ConsentStep && request != null) {
      await handleStep(
        await _handled(() => _api.consent(request: request, yes: yes)),
      );
    }
  });

  /// Sets the new password a temporary one asks for, then signs in again from the start.
  Future<void> changePassword(String password) => _run(() async {
    if (_state case PasswordChange(:final resetToken)) {
      await _api.resetPassword(token: resetToken, password: password);
      await _begin();
      _set(PasswordEntry(draft.email));
    }
  });

  // ---------------------------------------------------------------------------------------
  // Every answer

  /// Where an answer leaves the sign-in. Every call that may finish it comes through here.
  Future<void> handleStep(StepResponse step) async {
    switch (step) {
      case Authorized():
        _verify(step);
        if (step.recoveryCodes.isNotEmpty) {
          _awaitingRecoveryAck = step;
          _set(RecoveryCodesShown(step.recoveryCodes));
          return;
        }
        await _finish(step);
      case SecondFactorRequired(:final handle):
        final options = await _handled(() => _api.secondFactorOptions(handle));
        if (options.enrol) {
          // Passkey enrolment while signing in natively is not offered by the server yet
          // (ADR 0027, "Owed"): an authenticator is set up.
          final setup = await _handled(() => _api.beginAuthenticator(handle));
          _set(EnrolAuthenticator(handle, setup));
        } else {
          _set(SecondFactorEntry(handle, options));
        }
      case AgreementsRequired(:final termsUrl, :final privacyUrl):
        _set(AgreementsStep(termsUrl: termsUrl, privacyUrl: privacyUrl));
      case ConsentRequired(:final application, :final scopes):
        _set(ConsentStep(application: application, scopes: scopes));
      case Refused(:final error, :final description):
        _end();
        _set(SignInRefused(error: error, description: description));
      case PasswordChangeRequired(:final resetToken):
        _set(PasswordChange(resetToken));
      case UnknownStep(:final status):
        throw UnexpectedAnswer('unknown_status:$status');
    }
  }

  /// The answer is this sign-in's, from this server (RFC 9207), with a code.
  void _verify(Authorized step) {
    final secrets = _secrets;
    if (secrets == null || secrets.cleared || step.state != secrets.state) {
      throw const UnexpectedAnswer('state_mismatch');
    }
    if (step.issuer != issuer) throw const UnexpectedAnswer('issuer_mismatch');
    if (step.code.isEmpty) throw const UnexpectedAnswer('code_missing');
  }

  Future<void> _finish(Authorized step) async {
    final secrets = _secrets!;
    final tokens = await _oauth.exchangeCode(
      code: step.code,
      verifier: secrets.verifier,
    );
    if (tokens.idToken case final idToken?) {
      final claims = jwtClaims(idToken);
      final audience = claims['aud'];
      final forThisApp =
          audience == clientId ||
          (audience is List && audience.contains(clientId));
      if (claims['iss'] != issuer ||
          !forThisApp ||
          claims['nonce'] != secrets.nonce) {
        throw const UnexpectedAnswer('id_token_mismatch');
      }
    }
    await _sink.signedIn(tokens, via: _via);
    _end();
    _set(const SignedIn());
  }

  void _end() {
    _secrets?.clear();
    _secrets = null;
    _awaitingRecoveryAck = null;
  }

  // ---------------------------------------------------------------------------------------
  // Expiry

  /// A call naming the request: replaced quietly first when about to expire, and once more
  /// if the server says it has.
  Future<T> _withRequest<T>(Future<T> Function(String request) call) async {
    await _refreshIfExpiring();
    try {
      return await call(_menu!.start.request);
    } on RequestExpired {
      await _begin();
      return call(_menu!.start.request);
    }
  }

  Future<void> _refreshIfExpiring() async {
    final menu = _menu;
    if (menu == null ||
        !_now().add(expiryMargin).isBefore(menu.start.expiresAt)) {
      await _begin();
    }
  }

  /// A call naming a handle an earlier answer gave (a code, a second factor, a step): when it
  /// expired, the sign-in starts again on its first screen, with what was typed.
  Future<T> _handled<T>(Future<T> Function() call) async {
    try {
      return await call();
    } on RequestExpired catch (expired) {
      await _begin();
      _set(ChooseMethod(_menu!));
      throw _Restarted(expired);
    }
  }

  // ---------------------------------------------------------------------------------------

  Future<void> _run(
    Future<void> Function() action, {
    bool terminal = false,
  }) async {
    if (_busy || _disposed) return;
    _busy = true;
    _error = null;
    _notify();
    try {
      await action();
    } on _Restarted catch (restarted) {
      _error = restarted.cause;
    } on Cancelled {
      // The person backed out of a sheet or the browser.
    } on AuthFailure catch (failure) {
      if (terminal || _isTerminal(failure)) {
        _end();
        _set(SignInFailed(failure));
      } else {
        _error = failure;
      }
    } finally {
      _busy = false;
      _notify();
    }
  }

  static bool _isTerminal(AuthFailure failure) => switch (failure) {
    NativeSignInOff() ||
    AttestationFailed() ||
    SignInClosed() ||
    UnexpectedAnswer() => true,
    _ => false,
  };

  void _set(SignInState state) {
    _state = state;
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _end();
    super.dispose();
  }
}

class _Restarted implements Exception {
  const _Restarted(this.cause);
  final RequestExpired cause;
}

/// The app's redirect URI however it is spelled (`com.example.app:/oauth2redirect`, or
/// normalised `com.example.app://oauth2redirect/`), never a look-alike.
bool isRedirect(Uri uri, String redirectUri) {
  final expected = Uri.parse(redirectUri);
  if (uri.scheme != expected.scheme || uri.hasFragment) return false;
  final name = expected.path.replaceAll('/', '');
  return (uri.host.isEmpty && uri.path == expected.path) ||
      (uri.host == name && (uri.path.isEmpty || uri.path == '/'));
}
