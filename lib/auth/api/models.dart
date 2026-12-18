// The native sign-in API's bodies, field for field as the server's
// internal/http/native/{request,response}.go and the types they embed. Every enum has an
// `unknown` case: a server newer than the app may send a step, kind or status it doesn't know.

import 'json.dart';

/// A step of the application's login flow (model.LoginStep).
enum LoginStep {
  identifier('identifier'),
  password('password'),
  social('social'),
  emailCode('email_code'),
  phoneCode('phone_code'),
  totp('totp'),
  terms('terms'),
  consent('consent'),
  unknown('');

  const LoginStep(this.wire);
  final String wire;

  static LoginStep parse(String value) => values.firstWhere(
    (step) => step.wire == value && step != unknown,
    orElse: () => unknown,
  );
}

/// How a code reaches a phone (model.PhoneChannel).
enum PhoneChannel {
  telegram('telegram'),
  whatsapp('whatsapp'),
  unknown('');

  const PhoneChannel(this.wire);
  final String wire;

  static PhoneChannel parse(String value) => values.firstWhere(
    (channel) => channel.wire == value && channel != unknown,
    orElse: () => unknown,
  );
}

/// A social provider's kind, as far as the app has an SDK for it; any other signs in in the
/// browser.
enum ProviderKind {
  google('google'),
  apple('apple'),
  telegram('telegram'),
  unknown('');

  const ProviderKind(this.wire);
  final String wire;

  static ProviderKind parse(String value) => values.firstWhere(
    (kind) => kind.wire == value && kind != unknown,
    orElse: () => unknown,
  );
}

/// The application's app attestation setting (`app_attestation`).
enum AttestationMode {
  off('off'),
  monitor('monitor'),
  required('required'),
  unknown('');

  const AttestationMode(this.wire);
  final String wire;

  static AttestationMode parse(String value) => values.firstWhere(
    (mode) => mode.wire == value && mode != unknown,
    orElse: () => unknown,
  );
}

/// What a waiting second factor may be answered with (signin.Method*).
enum SecondFactorMethod {
  totp('totp'),
  passkey('passkey'),
  recoveryCode('recovery_code'),
  unknown('');

  const SecondFactorMethod(this.wire);
  final String wire;

  static SecondFactorMethod parse(String value) => values.firstWhere(
    (method) => method.wire == value && method != unknown,
    orElse: () => unknown,
  );
}

/// `POST /api/v1/native/start`'s body (startRequest).
class StartRequest {
  const StartRequest({
    required this.clientId,
    required this.redirectUri,
    required this.scope,
    required this.state,
    required this.nonce,
    required this.codeChallenge,
    this.resource = '',
    this.loginHint = '',
    this.attestation,
  });

  final String clientId;
  final String redirectUri;
  final String scope;
  final String state;
  final String nonce;
  final String codeChallenge;
  final String resource;
  final String loginHint;
  final AttestationProof? attestation;

  JsonObject toJson() => {
    'client_id': clientId,
    'redirect_uri': redirectUri,
    'response_type': 'code',
    'scope': scope,
    'state': state,
    'nonce': nonce,
    'code_challenge': codeChallenge,
    'code_challenge_method': 'S256',
    if (resource.isNotEmpty) 'resource': resource,
    if (loginHint.isNotEmpty) 'login_hint': loginHint,
    if (attestation case final proof?) 'attestation': proof.toJson(),
  };
}

/// What Apple or Google said about a challenge (attestationRequest).
class AttestationProof {
  const AttestationProof({
    required this.challenge,
    this.appleKeyId = '',
    this.appleAttestation = '',
    this.appleAssertion = '',
    this.playIntegrityToken = '',
  });

  final String challenge;
  final String appleKeyId;
  final String appleAttestation;
  final String appleAssertion;
  final String playIntegrityToken;

  /// An assertion with a kept key: the key may be one the server no longer knows.
  bool get isAppleAssertion => appleAssertion.isNotEmpty;

  JsonObject toJson() => {
    'challenge': challenge,
    if (appleKeyId.isNotEmpty) 'apple_key_id': appleKeyId,
    if (appleAttestation.isNotEmpty) 'apple_attestation': appleAttestation,
    if (appleAssertion.isNotEmpty) 'apple_assertion': appleAssertion,
    if (playIntegrityToken.isNotEmpty)
      'play_integrity_token': playIntegrityToken,
  };
}

/// `POST /api/v1/native/challenge`'s answer (challengeResponse).
class ChallengeResponse {
  const ChallengeResponse({
    required this.attestation,
    this.challenge = '',
    this.expiresAt,
  });

  factory ChallengeResponse.fromJson(JsonObject json) => ChallengeResponse(
    attestation: AttestationMode.parse(json.string('attestation')),
    challenge: json.string('challenge'),
    expiresAt: json.time('expires_at'),
  );

  final AttestationMode attestation;

  /// Empty when attestation is off.
  final String challenge;
  final DateTime? expiresAt;

  JsonObject toJson() => {
    'attestation': attestation.wire,
    if (challenge.isNotEmpty) 'challenge': challenge,
    if (expiresAt case final at?) 'expires_at': at.toUtc().toIso8601String(),
  };
}

/// The application as a sign-in shows it (authreq.PublicApplication).
class PublicApplication {
  const PublicApplication({
    this.name = '',
    this.logoUrl = '',
    this.websiteUrl = '',
    this.privacyUrl = '',
    this.termsUrl = '',
    this.allowRegistration = false,
  });

  factory PublicApplication.fromJson(JsonObject json) => PublicApplication(
    name: json.string('name'),
    logoUrl: json.string('logo_url'),
    websiteUrl: json.string('website_url'),
    privacyUrl: json.string('privacy_url'),
    termsUrl: json.string('terms_url'),
    allowRegistration: json.flag('allow_registration'),
  );

  final String name;
  final String logoUrl;
  final String websiteUrl;
  final String privacyUrl;
  final String termsUrl;
  final bool allowRegistration;

  /// A new account accepts these: the checkbox shows when either is set.
  bool get hasTerms => termsUrl.isNotEmpty || privacyUrl.isNotEmpty;

  JsonObject toJson() => {
    'name': name,
    'logo_url': logoUrl,
    'website_url': websiteUrl,
    'privacy_url': privacyUrl,
    'terms_url': termsUrl,
    'allow_registration': allowRegistration,
  };
}

/// What the flow lets the screens offer (model.PublicLoginOptions).
class LoginOptions {
  const LoginOptions({
    this.steps = const [],
    this.allowSignIn = false,
    this.allowRegistration = false,
    this.allowPasswordReset = false,
    this.allowEmailChange = false,
    this.phoneChannels = const [],
    this.phoneCountries = const [],
    this.phoneDefaultCountry = '',
  });

  factory LoginOptions.fromJson(JsonObject json) => LoginOptions(
    steps: json.strings('steps').map(LoginStep.parse).toList(growable: false),
    allowSignIn: json.flag('allow_sign_in'),
    allowRegistration: json.flag('allow_registration'),
    allowPasswordReset: json.flag('allow_password_reset'),
    allowEmailChange: json.flag('allow_email_change'),
    phoneChannels: json
        .strings('phone_channels')
        .map(PhoneChannel.parse)
        .toList(growable: false),
    phoneCountries: json.strings('phone_countries'),
    phoneDefaultCountry: json.string('phone_default_country'),
  );

  /// The steps that will run, in order; unknown ones are kept as [LoginStep.unknown].
  final List<LoginStep> steps;

  /// False is a closed door: nothing is offered.
  final bool allowSignIn;
  final bool allowRegistration;
  final bool allowPasswordReset;
  final bool allowEmailChange;

  /// In the order to offer them; may hold [PhoneChannel.unknown].
  final List<PhoneChannel> phoneChannels;

  /// ISO 3166 regions whose numbers may sign in; empty for every one.
  final List<String> phoneCountries;

  /// The region the field starts on; empty to let the app choose.
  final String phoneDefaultCountry;

  bool has(LoginStep step) => steps.contains(step);

  JsonObject toJson() => {
    'steps': [
      for (final step in steps)
        if (step != LoginStep.unknown) step.wire,
    ],
    'allow_sign_in': allowSignIn,
    'allow_registration': allowRegistration,
    'allow_password_reset': allowPasswordReset,
    'allow_email_change': allowEmailChange,
    'phone_channels': [
      for (final channel in phoneChannels)
        if (channel != PhoneChannel.unknown) channel.wire,
    ],
    'phone_countries': phoneCountries,
    'phone_default_country': phoneDefaultCountry,
  };
}

/// A social provider the flow offers (providerResponse).
class ProviderOption {
  const ProviderOption({
    required this.slug,
    required this.name,
    required this.kind,
    required this.browserUrl,
    this.appTokens = false,
  });

  factory ProviderOption.fromJson(JsonObject json) => ProviderOption(
    slug: json.string('slug'),
    name: json.string('name'),
    kind: json.string('kind'),
    browserUrl: json.string('browser_url'),
    appTokens: json.flag('app_tokens'),
  );

  final String slug;
  final String name;

  /// As the server sent it; [knownKind] is what the app makes of it.
  final String kind;
  final String browserUrl;

  /// The provider's own SDK's ID token is taken (`POST /native/social/:slug`).
  final bool appTokens;

  ProviderKind get knownKind => ProviderKind.parse(kind);

  JsonObject toJson() => {
    'slug': slug,
    'name': name,
    'kind': kind,
    'app_tokens': appTokens,
    'browser_url': browserUrl,
  };
}

/// `POST /api/v1/native/start`'s answer (startResponse).
class StartResponse {
  const StartResponse({
    required this.request,
    required this.expiresAt,
    required this.application,
    required this.login,
    required this.providers,
    required this.appNonce,
  });

  factory StartResponse.fromJson(JsonObject json) => StartResponse(
    request: json.string('request'),
    expiresAt:
        json.time('expires_at') ??
        DateTime.now().add(const Duration(minutes: 30)),
    application: PublicApplication.fromJson(json.object('application')),
    login: LoginOptions.fromJson(json.object('login')),
    providers: [
      for (final provider
          in json.objects('providers').map(ProviderOption.fromJson))
        if (provider.slug.isNotEmpty) provider,
    ],
    appNonce: json.string('app_nonce'),
  );

  /// The handle every later call names. Memory only.
  final String request;
  final DateTime expiresAt;
  final PublicApplication application;
  final LoginOptions login;

  /// In the server's order.
  final List<ProviderOption> providers;

  /// The nonce for a provider SDK, sent to it as it is (the server compares it unhashed).
  final String appNonce;

  JsonObject toJson() => {
    'request': request,
    'expires_at': expiresAt.toUtc().toIso8601String(),
    'application': application.toJson(),
    'login': login.toJson(),
    'providers': [for (final provider in providers) provider.toJson()],
    'app_nonce': appNonce,
  };
}

/// A code sent to an address or a number (signin.CodeChallenge, signin.PhoneChallenge). The
/// email calls answer it under `code`, the phone calls under `phone`.
class CodeChallenge {
  const CodeChallenge({
    required this.handle,
    required this.sentTo,
    this.expiresAt,
    this.resendAfter = 0,
    this.attemptsLeft,
    this.channel,
    this.channels = const [],
  });

  factory CodeChallenge.email(JsonObject json) => CodeChallenge(
    handle: json.string('handle'),
    sentTo: json.string('email'),
    expiresAt: json.time('expires_at'),
    resendAfter: json.integer('resend_after') ?? 0,
    attemptsLeft: json.integer('attempts_left'),
  );

  factory CodeChallenge.phone(JsonObject json) => CodeChallenge(
    handle: json.string('handle'),
    sentTo: json.string('phone'),
    expiresAt: json.time('expires_at'),
    resendAfter: json.integer('resend_after') ?? 0,
    attemptsLeft: json.integer('attempts_left'),
    channel: PhoneChannel.parse(json.string('channel')),
    channels: json
        .strings('channels')
        .map(PhoneChannel.parse)
        .toList(growable: false),
  );

  final String handle;

  /// Masked by the server.
  final String sentTo;
  final DateTime? expiresAt;

  /// Seconds until another code may be asked for.
  final int resendAfter;
  final int? attemptsLeft;

  /// A phone code's channel, and the others another code may go by; null for an email.
  final PhoneChannel? channel;
  final List<PhoneChannel> channels;

  bool get byPhone => channel != null;

  JsonObject toJson() => {
    'handle': handle,
    if (byPhone) 'phone': sentTo else 'email': sentTo,
    if (expiresAt case final at?) 'expires_at': at.toUtc().toIso8601String(),
    'resend_after': resendAfter,
    'attempts_left': ?attemptsLeft,
    if (channel case final channel?) 'channel': channel.wire,
    if (byPhone) 'channels': [for (final c in channels) c.wire],
  };
}

/// A passkey sign-in started (signin.PasskeyOffer): [options] are the WebAuthn request
/// options, passed to the platform unchanged.
class PasskeyOffer {
  const PasskeyOffer({required this.handle, required this.options});

  factory PasskeyOffer.fromJson(JsonObject json) => PasskeyOffer(
    handle: json.string('handle'),
    options: json.object('passkey'),
  );

  final String handle;
  final JsonObject options;

  JsonObject toJson() => {'handle': handle, 'passkey': options};
}

/// What a waiting second factor may be answered with (signin.SecondFactorChallenge), under
/// `second_factor` in the options answer.
class SecondFactorOptions {
  const SecondFactorOptions({
    required this.methods,
    this.enrol = false,
    this.expiresAt,
    this.passkey,
  });

  factory SecondFactorOptions.fromJson(JsonObject json) => SecondFactorOptions(
    methods: json
        .strings('methods')
        .map(SecondFactorMethod.parse)
        .toList(growable: false),
    enrol: json.flag('enrol'),
    expiresAt: json.time('expires_at'),
    passkey: json.objectOrNull('passkey'),
  );

  final List<SecondFactorMethod> methods;

  /// The flow requires a second factor the person has none of: [methods] are what may be set
  /// up, and setting one up finishes the sign-in.
  final bool enrol;
  final DateTime? expiresAt;

  /// The WebAuthn request options, when the person has a passkey.
  final JsonObject? passkey;

  bool offers(SecondFactorMethod method) => methods.contains(method);

  JsonObject toJson() => {
    'methods': [for (final m in methods) m.wire],
    'enrol': enrol,
    if (expiresAt case final at?) 'expires_at': at.toUtc().toIso8601String(),
    'passkey': ?passkey,
  };
}

/// An authenticator being set up (signin.AuthenticatorSetup), under `authenticator`.
class AuthenticatorSetup {
  const AuthenticatorSetup({required this.secret, required this.uri});

  factory AuthenticatorSetup.fromJson(JsonObject json) => AuthenticatorSetup(
    secret: json.string('secret'),
    uri: json.string('uri'),
  );

  final String secret;

  /// `otpauth://…`
  final String uri;

  JsonObject toJson() => {'secret': secret, 'uri': uri};
}

/// A scope the application asks for (oauth.RequestedScope).
class RequestedScope {
  const RequestedScope({
    required this.name,
    this.description = '',
    this.api = '',
  });

  factory RequestedScope.fromJson(JsonObject json) => RequestedScope(
    name: json.string('name'),
    description: json.string('description'),
    api: json.string('api'),
  );

  final String name;
  final String description;
  final String api;

  JsonObject toJson() => {
    'name': name,
    'description': description,
    if (api.isNotEmpty) 'api': api,
  };
}

/// Where a sign-in stands after a call that may finish it (stepResponse).
sealed class StepResponse {
  const StepResponse();

  factory StepResponse.fromJson(JsonObject json) {
    switch (json.string('status')) {
      case 'authorized':
        return Authorized(
          code: json.string('code'),
          state: json.string('state'),
          issuer: json.string('iss'),
          recoveryCodes: json.strings('recovery_codes'),
        );
      case 'second_factor':
        return SecondFactorRequired(json.string('second_factor'));
      case 'agreements':
        final agreements = json.object('agreements');
        return AgreementsRequired(
          termsUrl: agreements.string('terms_url'),
          privacyUrl: agreements.string('privacy_url'),
        );
      case 'consent':
        final consent = json.object('consent');
        return ConsentRequired(
          application: PublicApplication.fromJson(
            consent.object('application'),
          ),
          scopes: consent
              .objects('scopes')
              .map(RequestedScope.fromJson)
              .toList(growable: false),
        );
      case 'refused':
        return Refused(
          error: json.string('error'),
          description: json.string('error_description'),
        );
      case 'password_change_required':
        return PasswordChangeRequired(json.string('reset_token'));
      case final status:
        return UnknownStep(status);
    }
  }
}

/// The code to exchange. [recoveryCodes] come once, with an authenticator set up on the way.
final class Authorized extends StepResponse {
  const Authorized({
    required this.code,
    required this.state,
    required this.issuer,
    this.recoveryCodes = const [],
  });

  final String code;
  final String state;
  final String issuer;
  final List<String> recoveryCodes;
}

final class SecondFactorRequired extends StepResponse {
  const SecondFactorRequired(this.handle);
  final String handle;
}

final class AgreementsRequired extends StepResponse {
  const AgreementsRequired({required this.termsUrl, required this.privacyUrl});
  final String termsUrl;
  final String privacyUrl;
}

final class ConsentRequired extends StepResponse {
  const ConsentRequired({required this.application, required this.scopes});
  final PublicApplication application;
  final List<RequestedScope> scopes;
}

/// Over without a code, as a redirect would have said (`access_denied`).
final class Refused extends StepResponse {
  const Refused({required this.error, this.description = ''});
  final String error;
  final String description;
}

final class PasswordChangeRequired extends StepResponse {
  const PasswordChangeRequired(this.resetToken);
  final String resetToken;
}

/// A status this app doesn't know.
final class UnknownStep extends StepResponse {
  const UnknownStep(this.status);
  final String status;
}

/// The token endpoint's answer.
class TokenResponse {
  const TokenResponse({
    required this.accessToken,
    required this.expiresIn,
    this.refreshToken,
    this.idToken,
    this.scope = '',
  });

  factory TokenResponse.fromJson(JsonObject json) => TokenResponse(
    accessToken: json.string('access_token'),
    expiresIn: Duration(seconds: json.integer('expires_in') ?? 300),
    refreshToken: switch (json.string('refresh_token')) {
      '' => null,
      final token => token,
    },
    idToken: switch (json.string('id_token')) {
      '' => null,
      final token => token,
    },
    scope: json.string('scope'),
  );

  final String accessToken;
  final Duration expiresIn;
  final String? refreshToken;
  final String? idToken;
  final String scope;

  @override
  String toString() => 'TokenResponse(expiresIn: $expiresIn)'; // never a token
}
