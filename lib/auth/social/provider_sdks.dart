import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_web_auth_2/flutter_web_auth_2.dart';
import 'package:google_sign_in_platform_interface/google_sign_in_platform_interface.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';

import '../api/auth_failure.dart';
import '../api/models.dart';
import '../config/auth_config.dart';
import '../flow/ports.dart';
import 'telegram_app.dart';

// The server compares the ID token's `nonce` claim with `app_nonce` exactly
// (federation.checkIDToken), so every SDK gets `app_nonce` as it is, never its SHA-256.

/// Google Sign-In (Credential Manager on Android, GIDSignIn on iOS). The provider's `client_id`
/// in config/auth.json is its web client: the SDK's `serverClientId`, and the ID token's audience
/// on Android. iOS signs in as its own iOS client (`ios_client_id`). The server takes the token
/// only for the web client or a client listed on the provider (Social → App client IDs).
class GoogleSdk implements ProviderSdk {
  GoogleSdk(this._config, {this._platform});

  final AuthConfig _config;
  final GoogleSignInPlatform? _platform;

  GoogleSignInPlatform get _google =>
      _platform ?? GoogleSignInPlatform.instance;

  // On a phone Google signs in only with the account picker, never in the browser: with the
  // app not set up for it, the failure is shown.
  @override
  bool supports(ProviderOption provider) =>
      provider.knownKind == ProviderKind.google && _mobile;

  @override
  bool get fallsBackToBrowser => false;

  @override
  Future<ProviderToken> signIn(
    ProviderOption provider, {
    required String nonce,
  }) async {
    final app = _config.provider(provider.slug);
    final clientId = app?.clientId ?? '';
    final iosClientId = defaultTargetPlatform == TargetPlatform.iOS
        ? app?.appClientId ?? ''
        : '';
    if (clientId.isEmpty) {
      throw const ProviderUnavailable(
        'google has no client_id in config/auth.json',
      );
    }
    try {
      // The nonce is per sign-in and the SDK takes it only at init; both platforms' init only
      // keeps the parameters, so it is called for each sign-in.
      await _google.init(
        InitParameters(
          clientId: iosClientId.isEmpty ? null : iosClientId,
          serverClientId: clientId,
          nonce: nonce,
        ),
      );
      final result = await _google.authenticate(const AuthenticateParameters());
      final idToken = result.authenticationTokens.idToken;
      if (idToken == null || idToken.isEmpty) {
        throw const ProviderUnavailable('no id_token');
      }
      return ProviderToken(idToken: idToken);
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled) throw const Cancelled();
      throw ProviderUnavailable('google: ${e.code.name}');
    } on PlatformException catch (e) {
      throw ProviderUnavailable('google: ${e.code}');
    }
  }
}

/// Sign in with Apple, on iOS only: Android goes through the browser.
class AppleSdk implements ProviderSdk {
  const AppleSdk();

  @override
  bool get fallsBackToBrowser => true;

  @override
  bool supports(ProviderOption provider) =>
      provider.knownKind == ProviderKind.apple &&
      defaultTargetPlatform == TargetPlatform.iOS;

  @override
  Future<ProviderToken> signIn(
    ProviderOption provider, {
    required String nonce,
  }) async {
    try {
      final credential = await SignInWithApple.getAppleIDCredential(
        scopes: const [
          AppleIDAuthorizationScopes.email,
          AppleIDAuthorizationScopes.fullName,
        ],
        nonce: nonce,
      );
      final idToken = credential.identityToken;
      if (idToken == null || idToken.isEmpty) {
        throw const ProviderUnavailable('no identityToken');
      }
      return ProviderToken(
        idToken: idToken,
        firstName: credential.givenName ?? '',
        lastName: credential.familyName ?? '',
      );
    } on SignInWithAppleAuthorizationException catch (e) {
      if (e.code == AuthorizationErrorCode.canceled) throw const Cancelled();
      throw ProviderUnavailable('apple: ${e.code.name}');
    } on SignInWithAppleException catch (e) {
      throw ProviderUnavailable('apple: $e');
    } on PlatformException catch (e) {
      throw ProviderUnavailable('apple: ${e.code}');
    }
  }
}

/// Telegram in the Telegram app, where the app has the bot ID and its App Link.
class TelegramSdk implements ProviderSdk {
  TelegramSdk(
    this._config, {
    TelegramAppSignIn Function(ProviderConfig app)? build,
  }) : _build =
           build ??
           ((app) => TelegramAppSignIn(
             clientId: app.clientId,
             redirectUri: app.appLink,
           ));

  final AuthConfig _config;
  final TelegramAppSignIn Function(ProviderConfig app) _build;
  TelegramAppSignIn? _current;

  /// The bot and this build's App Link; without either, Telegram signs in in the browser.
  ProviderConfig? _app(ProviderOption provider) {
    final app = _config.provider(provider.slug);
    return app != null && app.clientId.isNotEmpty && app.appLink.isNotEmpty
        ? app
        : null;
  }

  @override
  bool get fallsBackToBrowser => true;

  @override
  bool supports(ProviderOption provider) =>
      provider.knownKind == ProviderKind.telegram &&
      _mobile &&
      _app(provider) != null;

  @override
  Future<ProviderToken> signIn(
    ProviderOption provider, {
    required String nonce,
  }) async {
    final app = _app(provider);
    if (app == null) {
      throw const ProviderUnavailable('telegram: not configured');
    }
    final telegram = _current = _build(app);
    try {
      return ProviderToken(idToken: await telegram.idToken(nonce: nonce));
    } on TelegramUnavailable catch (e) {
      throw ProviderUnavailable('telegram: ${e.reason}');
    } on TelegramCancelled {
      throw const Cancelled();
    } finally {
      _current = null;
    }
  }

  /// "Cancel" on the waiting screen.
  Future<void> cancel() async => _current?.cancel();
}

/// ASWebAuthenticationSession on iOS, a Custom Tab on Android: never a web view.
class SystemBrowserAuth implements BrowserAuth {
  const SystemBrowserAuth();

  @override
  Future<Uri> open(Uri url, {required String callbackScheme}) async {
    try {
      return Uri.parse(
        await FlutterWebAuth2.authenticate(
          url: url.toString(),
          callbackUrlScheme: callbackScheme,
        ),
      );
    } on PlatformException catch (e) {
      if (e.code == 'CANCELED') throw const Cancelled();
      throw const NetworkFailure();
    }
  }
}

bool get _mobile =>
    defaultTargetPlatform == TargetPlatform.android ||
    defaultTargetPlatform == TargetPlatform.iOS;
