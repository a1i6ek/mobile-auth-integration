import 'dart:async';
import 'dart:convert';

import 'package:flutter_web_auth_2/flutter_web_auth_2.dart';
import 'package:http/http.dart' as http;

import '../config.dart';
import 'attestation.dart';
import 'oauth_client.dart';
import 'pkce.dart';

/// The identity server refused a step: its problem `code` (RFC 9457) or OAuth `error` to branch
/// on, and its sentence, already in the person's language.
class SignInProblem implements Exception {
  const SignInProblem(this.code, this.message, {this.status = 400, this.retryAfter});

  final String code;
  final String message;
  final int status;

  /// Seconds to wait, when throttled (429).
  final int? retryAfter;

  @override
  String toString() => message;
}

/// The application as the sign-in shows it.
class AppInfo {
  const AppInfo({
    required this.name,
    this.logoUrl = '',
    this.termsUrl = '',
    this.privacyUrl = '',
    this.allowRegistration = false,
  });

  factory AppInfo.fromJson(Map<String, Object?> json) => AppInfo(
    name: json['name'] as String? ?? '',
    logoUrl: json['logo_url'] as String? ?? '',
    termsUrl: json['terms_url'] as String? ?? '',
    privacyUrl: json['privacy_url'] as String? ?? '',
    allowRegistration: json['allow_registration'] == true,
  );

  final String name;
  final String logoUrl;
  final String termsUrl;
  final String privacyUrl;
  final bool allowRegistration;

  /// New accounts accept these: the box is shown when either is set.
  bool get hasTerms => termsUrl.isNotEmpty || privacyUrl.isNotEmpty;
}

/// What the application's login flow lets its screens offer. The panel changes it; the app
/// reads it at every start, so a change needs no release.
class LoginOptions {
  const LoginOptions({
    required this.steps,
    this.allowSignIn = true,
    this.allowRegistration = false,
    this.allowPasswordReset = false,
    this.phoneChannels = const [],
    this.phoneCountries = const [],
    this.phoneDefaultCountry = '',
  });

  factory LoginOptions.fromJson(Map<String, Object?> json) => LoginOptions(
    steps: _strings(json['steps']).toSet(),
    allowSignIn: json['allow_sign_in'] != false,
    allowRegistration: json['allow_registration'] == true,
    allowPasswordReset: json['allow_password_reset'] == true,
    phoneChannels: _strings(json['phone_channels']),
    phoneCountries: _strings(json['phone_countries']),
    phoneDefaultCountry: json['phone_default_country'] as String? ?? '',
  );

  final Set<String> steps;
  final bool allowSignIn;
  final bool allowRegistration;
  final bool allowPasswordReset;

  /// How a code can reach a phone (`telegram`, `whatsapp`), in the order to offer them.
  final List<String> phoneChannels;
  final List<String> phoneCountries;
  final String phoneDefaultCountry;

  bool get emailCode => steps.contains('email_code');
  bool get password => steps.contains('password');
  bool get email => emailCode || password;
  bool get phone => steps.contains('phone_code') && phoneChannels.isNotEmpty;
  bool get social => steps.contains('social');
}

/// A social provider the flow offers. [browserUrl] starts it in the browser, which comes back
/// to the app's redirect URI with a code.
class SocialProvider {
  const SocialProvider({
    required this.slug,
    required this.name,
    required this.kind,
    required this.browserUrl,
    this.appTokens = false,
  });

  factory SocialProvider.fromJson(Map<String, Object?> json) => SocialProvider(
    slug: json['slug'] as String? ?? '',
    name: json['name'] as String? ?? '',
    kind: json['kind'] as String? ?? '',
    browserUrl: json['browser_url'] as String? ?? '',
    appTokens: json['app_tokens'] == true,
  );

  final String slug;
  final String name;
  final String kind;
  final String browserUrl;

  /// Its own SDK's ID token is accepted too (Google, Apple, Telegram).
  final bool appTokens;
}

/// Where a sign-in stands after a step ("Where a sign-in stands" in the docs).
sealed class SignInStep {
  const SignInStep();
}

/// Done: a code to exchange. [recoveryCodes] come once, after setting up an authenticator.
class Authorized extends SignInStep {
  const Authorized({required this.code, this.state, this.issuer, this.recoveryCodes = const []});

  final String code;
  final String? state;
  final String? issuer;
  final List<String> recoveryCodes;
}

/// A code went to an address or a number; prove it under [handle].
class CodeSent extends SignInStep {
  const CodeSent({
    required this.handle,
    required this.sentTo,
    required this.resendAfter,
    this.attemptsLeft,
    this.channel,
    this.channels = const [],
  });

  factory CodeSent.fromJson(Map<String, Object?> json, {required bool phone}) => CodeSent(
    handle: json['handle']! as String,
    sentTo: (phone ? json['phone'] : json['email']) as String? ?? '',
    resendAfter: (json['resend_after'] as num?)?.toInt() ?? 60,
    attemptsLeft: (json['attempts_left'] as num?)?.toInt(),
    channel: phone ? json['channel'] as String? ?? 'telegram' : null,
    channels: phone ? _strings(json['channels']) : const [],
  );

  final String handle;

  /// The address or number, masked by the server.
  final String sentTo;
  final int resendAfter;
  final int? attemptsLeft;

  /// For a phone: how it went, and the other ways another may be asked for.
  final String? channel;
  final List<String> channels;

  bool get byPhone => channel != null;
}

/// The flow asks for a second factor, under [handle].
class SecondFactorRequired extends SignInStep {
  const SecondFactorRequired(this.handle);
  final String handle;
}

/// The organisation's terms, to accept or decline on the app's screen.
class AgreementsRequired extends SignInStep {
  const AgreementsRequired({required this.termsUrl, required this.privacyUrl});
  final String termsUrl;
  final String privacyUrl;
}

/// What the application asks to see, to allow or deny.
class ConsentRequired extends SignInStep {
  const ConsentRequired(this.scopes);
  final List<({String name, String description})> scopes;
}

/// The password is temporary: set a new one with [resetToken], then sign in again.
class PasswordChangeRequired extends SignInStep {
  const PasswordChangeRequired(this.resetToken);
  final String resetToken;
}

/// Stopped (`access_denied` and the like), as a redirect would have said.
class Refused extends SignInStep {
  const Refused(this.error, [this.description]);
  final String error;
  final String? description;
}

class SecondFactorOptions {
  const SecondFactorOptions({required this.methods, required this.enrol});

  final List<String> methods;

  /// The flow requires a second factor the person has not set up: set one up now.
  final bool enrol;

  /// Answerable on this screen: an authenticator's code, or a recovery code.
  bool get acceptsCode => methods.any((m) => m != 'passkey');
}

class AuthenticatorSetup {
  const AuthenticatorSetup({required this.secret, required this.uri});
  final String secret;

  /// `otpauth://…`: opens the authenticator app on this phone.
  final String uri;
}

/// The native sign-in API (`/api/v1/native`, docs: "Native sign-in"): the app's own screens,
/// over JSON, with no cookie. Requests carry no `Origin`, as a program's.
class NativeApi {
  NativeApi(this.oauth, {http.Client? client, Attestor? attestor, BrowserAuth? browser})
    : _http = client ?? http.Client(),
      _attestor = attestor ?? const PlatformAttestor(),
      _browser = browser ?? const SystemBrowserAuth();

  final OAuthClient oauth;
  final http.Client _http;
  final Attestor _attestor;
  final BrowserAuth _browser;

  AppConfig get config => oauth.config;

  /// Starts a sign-in: a challenge, attested when the application checks it, then the
  /// authorization request with PKCE.
  Future<NativeSignIn> start({bool retried = false}) async {
    final secrets = SignInSecrets();
    final proof = await _attest(fresh: retried);
    try {
      final json = await _post('/api/v1/native/start', {
        'client_id': config.clientId,
        'redirect_uri': config.redirectUri,
        'response_type': 'code',
        'scope': config.scopes.join(' '),
        'state': secrets.state,
        'nonce': secrets.nonce,
        'code_challenge': secrets.challenge,
        'code_challenge_method': 'S256',
        'attestation': ?proof,
      });
      return NativeSignIn._(this, secrets, json);
    } on SignInProblem catch (e) {
      // App Attest: a key the server no longer knows (the app was reinstalled, or it went
      // unused a year). Attest a new one, once.
      if (e.code == 'attestation_failed' && !retried && proof?['apple_assertion'] != null) {
        await _attestor.forgetKey();
        return start(retried: true);
      }
      rethrow;
    }
  }

  Future<Map<String, String>?> _attest({required bool fresh}) async {
    final json = await _post('/api/v1/native/challenge', {'client_id': config.clientId});
    final mode = json['attestation'];
    final challenge = json['challenge'];
    if (mode == 'off' || challenge is! String) return null;
    // A device that cannot attest still starts: with "monitor" the server only counts it,
    // with "required" it refuses it and the app says so.
    final proof = await _attestor.attest(challenge, cloudProject: config.playCloudProjectNumber);
    return proof == null ? null : {'challenge': challenge, ...proof};
  }

  Future<Map<String, Object?>> _post(String path, Map<String, Object?> body) async {
    final response = await _http
        .post(
          oauth.endpoint(path),
          headers: const {'Content-Type': 'application/json', 'Accept': 'application/json'},
          body: jsonEncode(body),
        )
        .timeout(OAuthClient.timeout);
    final json = decodeObject(utf8.decode(response.bodyBytes));
    if (response.statusCode >= 200 && response.statusCode < 300) return json;
    // The start and challenge answer OAuth errors; the steps, problem details.
    final code =
        json['code'] as String? ??
        json['error'] as String? ??
        (response.statusCode == 429 ? 'too_many_requests' : 'http_${response.statusCode}');
    throw SignInProblem(
      code,
      json['detail'] as String? ??
          json['error_description'] as String? ??
          'The sign-in server answered ${response.statusCode}',
      status: response.statusCode,
      retryAfter: int.tryParse(response.headers['retry-after'] ?? ''),
    );
  }
}

/// One sign-in, from its start until it is authorized or given up. Lives in memory only: its
/// handle is good for 30 minutes.
class NativeSignIn {
  NativeSignIn._(this._api, this._secrets, Map<String, Object?> json)
    : request = json['request']! as String,
      appNonce = json['app_nonce'] as String? ?? '',
      application = AppInfo.fromJson(json['application'] as Map<String, Object?>? ?? const {}),
      options = LoginOptions.fromJson(json['login'] as Map<String, Object?>? ?? const {}),
      providers = [
        for (final p in (json['providers'] as List? ?? const []).whereType<Map<String, Object?>>())
          SocialProvider.fromJson(p),
      ].where((p) => p.slug.isNotEmpty && p.browserUrl.isNotEmpty).toList();

  final NativeApi _api;
  final SignInSecrets _secrets;
  final String request;

  /// What a provider's own ID token has to carry to be taken for this sign-in.
  final String appNonce;
  final AppInfo application;
  final LoginOptions options;
  final List<SocialProvider> providers;

  /// "Create an account": the flow and the application both allow it, with a password.
  bool get canRegister =>
      options.allowRegistration && application.allowRegistration && options.password;

  Future<SignInStep> _step(String path, Map<String, Object?> body) async =>
      _parse(await _api._post(path, body));

  Future<SignInStep> password(String email, String password) =>
      _step('/api/v1/native/password', {'request': request, 'email': email, 'password': password});

  Future<SignInStep> register({
    required String email,
    required String password,
    required String firstName,
    required String lastName,
    required bool acceptTerms,
  }) => _step('/api/v1/native/register', {
    'request': request,
    'email': email,
    'password': password,
    'first_name': firstName,
    'last_name': lastName,
    'accept_terms': acceptTerms,
  });

  /// Mails a link to reset the password; answers alike for any address.
  Future<void> forgotPassword(String email, {required String language}) => _api._post(
    '/api/v1/native/forgot-password',
    {'request': request, 'email': email, 'language': language},
  );

  Future<SignInStep> sendEmailCode(String email) =>
      _step('/api/v1/native/email', {'request': request, 'email': email});

  Future<SignInStep> sendPhoneCode(String phone, String channel) =>
      _step('/api/v1/native/phone', {'request': request, 'phone': phone, 'channel': channel});

  Future<SignInStep> resendCode(CodeSent sent, {String? channel}) => sent.byPhone
      ? _step('/api/v1/native/phone/resend', {
          'handle': sent.handle,
          'channel': channel ?? sent.channel,
        })
      : _step('/api/v1/native/email/resend', {'handle': sent.handle});

  Future<SignInStep> proveCode(CodeSent sent, String code, {bool acceptTerms = false}) => _step(
    sent.byPhone ? '/api/v1/native/phone/code' : '/api/v1/native/email/code',
    {'handle': sent.handle, 'code': code, 'accept_terms': acceptTerms},
  );

  Future<SecondFactorOptions> secondFactorOptions(String handle) async {
    final json = await _api._post('/api/v1/native/second-factor/options', {
      'second_factor': handle,
    });
    final options = json['second_factor'] as Map<String, Object?>? ?? const {};
    return SecondFactorOptions(
      methods: _strings(options['methods']),
      enrol: options['enrol'] == true,
    );
  }

  Future<SignInStep> secondFactor(String handle, String code) =>
      _step('/api/v1/native/second-factor', {'second_factor': handle, 'code': code});

  Future<AuthenticatorSetup> beginAuthenticator(String handle) async {
    final json = await _api._post('/api/v1/native/second-factor/authenticator', {
      'second_factor': handle,
    });
    final setup = json['authenticator'] as Map<String, Object?>? ?? const {};
    return AuthenticatorSetup(
      secret: setup['secret'] as String? ?? '',
      uri: setup['uri'] as String? ?? '',
    );
  }

  Future<SignInStep> confirmAuthenticator(String handle, String code) => _step(
    '/api/v1/native/second-factor/authenticator/confirm',
    {'second_factor': handle, 'code': code},
  );

  Future<SignInStep> leaveSecondFactor(String handle) =>
      _step('/api/v1/native/second-factor/leave', {'second_factor': handle});

  Future<SignInStep> answerAgreements({required bool yes}) =>
      _step('/api/v1/native/agreements', {'request': request, 'yes': yes});

  Future<SignInStep> answerConsent({required bool yes}) =>
      _step('/api/v1/native/consent', {'request': request, 'yes': yes});

  /// Sets the new password a temporary one asks for (the account API, with the reset token).
  Future<void> changePassword(String resetToken, String password) =>
      _api._post('/api/v1/account/reset-password', {'token': resetToken, 'password': password});

  /// A social provider in the browser (a Custom Tab, ASWebAuthenticationSession). It comes back
  /// to the redirect URI with the code, or with an error, as any authorization response.
  Future<SignInStep> signInWithProvider(SocialProvider provider) async {
    final callback = Uri.parse(
      await _api._browser.open(provider.browserUrl, _api.config.redirectScheme),
    );
    if (!isRedirect(callback, _api.config.redirectUri)) {
      throw const SignInProblem('unexpected_answer', 'The browser came back somewhere else');
    }
    final query = callback.queryParameters;
    if (query['error'] case final String error) {
      return Refused(error, query['error_description']);
    }
    return Authorized(code: query['code'] ?? '', state: query['state'], issuer: query['iss']);
  }

  /// A provider's own ID token (its SDK, or the Telegram app), which must carry [appNonce].
  Future<SignInStep> providerToken(SocialProvider provider, String idToken) => _step(
    '/api/v1/native/social/${Uri.encodeComponent(provider.slug)}',
    {'request': request, 'id_token': idToken},
  );

  /// Exchanges an authorized sign-in's code, once it is shown to be this sign-in's answer, from
  /// this server (RFC 9207: the issuer is named every time).
  Future<TokenGrant> complete(Authorized step) async {
    if (step.state != _secrets.state) {
      throw const OAuthError('invalid_state', 'the answer is not for this sign-in');
    }
    if (step.issuer != _api.config.issuer) {
      throw const OAuthError('invalid_issuer', 'the answer came from another server');
    }
    if (step.code.isEmpty) throw const OAuthError('invalid_response', 'no code');
    return _api.oauth.exchange(step.code, _secrets);
  }

  static SignInStep _parse(Map<String, Object?> json) {
    if (json['code'] case final Map<String, Object?> code) {
      return CodeSent.fromJson(code, phone: false);
    }
    if (json['phone'] case final Map<String, Object?> code) {
      return CodeSent.fromJson(code, phone: true);
    }
    switch (json['status']) {
      case 'authorized':
        return Authorized(
          code: json['code'] as String? ?? '',
          state: json['state'] as String?,
          issuer: json['iss'] as String?,
          recoveryCodes: _strings(json['recovery_codes']),
        );
      case 'second_factor':
        return SecondFactorRequired(json['second_factor']! as String);
      case 'agreements':
        final agreements = json['agreements'] as Map<String, Object?>? ?? const {};
        return AgreementsRequired(
          termsUrl: agreements['terms_url'] as String? ?? '',
          privacyUrl: agreements['privacy_url'] as String? ?? '',
        );
      case 'consent':
        final consent = json['consent'] as Map<String, Object?>? ?? const {};
        return ConsentRequired([
          for (final s
              in (consent['scopes'] as List? ?? const []).whereType<Map<String, Object?>>())
            (name: s['name'] as String? ?? '', description: s['description'] as String? ?? ''),
        ]);
      case 'password_change_required':
        return PasswordChangeRequired(json['reset_token']! as String);
      case 'refused':
        return Refused(
          json['error'] as String? ?? 'access_denied',
          json['error_description'] as String?,
        );
    }
    throw const SignInProblem('unexpected_answer', 'The sign-in server answered unexpectedly');
  }
}

/// The app's redirect URI, however it is spelled (`com.avtotet.store:/oauth2redirect`, or
/// normalised `com.avtotet.store://oauth2redirect/`), and never a look-alike.
bool isRedirect(Uri uri, String redirectUri) {
  final expected = Uri.parse(redirectUri);
  if (uri.scheme != expected.scheme || uri.hasFragment) return false;
  final name = expected.path.replaceAll('/', '');
  return (uri.host.isEmpty && uri.path == expected.path) ||
      (uri.host == name && (uri.path.isEmpty || uri.path == '/'));
}

/// Opens a page in the system's authentication browser and answers the URL it came back to.
abstract interface class BrowserAuth {
  Future<String> open(String url, String callbackScheme);
}

class SystemBrowserAuth implements BrowserAuth {
  const SystemBrowserAuth();

  @override
  Future<String> open(String url, String callbackScheme) =>
      FlutterWebAuth2.authenticate(url: url, callbackUrlScheme: callbackScheme);
}

List<String> _strings(Object? value) =>
    value is List ? value.whereType<String>().toList() : const [];
