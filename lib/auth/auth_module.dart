import 'package:http/http.dart' as http;

import 'api/native_auth_api.dart';
import 'api/oauth_api.dart';
import 'api/transport.dart';
import 'attestation/platform_attestor.dart';
import 'config/auth_config.dart';
import 'flow/ports.dart';
import 'flow/sign_in_controller.dart';
import 'session/auth_http_client.dart';
import 'session/auth_repository.dart';
import 'session/token_store.dart';
import 'session/user_info.dart';
import 'social/platform_passkeys.dart';
import 'social/provider_sdks.dart';

/// Everything the app's auth is built from: its own `config/auth.json`, and the identity
/// server's endpoints for every sign-in, token and profile.
class AuthModule {
  AuthModule(
    this.config, {
    http.Client? client,
    TokenStore? store,
    Attestor? attestor,
    BrowserAuth? browser,
    List<ProviderSdk>? providerSdks,
    PasskeyPlatform? passkeys,
  }) : _client = client,
       _transport = Transport(issuer: config.issuerUri, client: client),
       _attestor =
           attestor ??
           PlatformAttestor(cloudProjectNumber: config.playCloudProjectNumber),
       _browser = browser ?? const SystemBrowserAuth(),
       _sdks =
           providerSdks ??
           [GoogleSdk(config), const AppleSdk(), TelegramSdk(config)],
       _passkeys = passkeys ?? PlatformPasskeys() {
    native = NativeAuthApi(_transport);
    oauth = OAuthApi(
      _transport,
      clientId: config.clientId,
      redirectUri: config.redirectUri,
    );
    repository = AuthRepository(
      authority: OAuthTokenAuthority(oauth),
      store: store ?? SecureTokenStore(),
    );
    userInfo = UserInfoApi(apiClient(client), config.issuerUri);
  }

  final AuthConfig config;
  final http.Client? _client;
  final Transport _transport;
  final Attestor _attestor;
  final BrowserAuth _browser;
  final List<ProviderSdk> _sdks;
  final PasskeyPlatform _passkeys;

  late final NativeAuthApi native;
  late final OAuthApi oauth;
  late final AuthRepository repository;

  /// The signed-in person's profile, as the server holds it now.
  late final UserInfoApi userInfo;

  /// A sign-in, for one visit to the sign-in screen.
  SignInController newSignIn() => SignInController(
    api: native,
    oauth: oauth,
    issuer: config.issuer,
    clientId: config.clientId,
    redirectUri: config.redirectUri,
    scope: config.scope,
    resource: config.apiResource,
    sink: repository,
    attestor: _attestor,
    browser: _browser,
    providerSdks: _sdks,
    passkeys: _passkeys,
  );

  /// The client for this app's own APIs, sending the access token only to the identity server
  /// and `api.url`.
  http.Client apiClient([http.Client? inner]) => AuthHttpClient(
    repository,
    origins: config.tokenOrigins,
    inner: inner ?? _client,
  );
}
