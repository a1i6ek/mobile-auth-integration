import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// The app's own sign-in settings, `config/auth.json` (`config/FORMAT.md`): the identity
/// server, this app's client there, and what each provider's SDK needs. They belong to the app,
/// as in any app with sign-in screens of its own; the server answers what each sign-in offers.
/// Read once at start; immutable; every value public.
@immutable
class AuthConfig {
  const AuthConfig({
    required this.issuer,
    required this.clientId,
    required this.redirectUri,
    required this.scopes,
    this.playCloudProjectNumber = '',
    this.providers = const {},
  });

  /// `--dart-define=AUTH_CONFIG=config/auth.dev.json` picks another file; both are assets.
  static const path = String.fromEnvironment(
    'AUTH_CONFIG',
    defaultValue: 'config/auth.json',
  );

  /// Loads and checks the file, failing fast with a sentence that says what to fix.
  static Future<AuthConfig> load({AssetBundle? bundle}) async {
    final String text;
    try {
      text = await (bundle ?? rootBundle).loadString(path);
    } on FlutterError {
      throw const AuthConfigError(
        'missing: add it as an asset in pubspec.yaml',
      );
    }
    final Object? json;
    try {
      json = jsonDecode(text);
    } on FormatException {
      throw const AuthConfigError('not JSON');
    }
    final config = AuthConfig.fromJson(json);
    config.check(release: kReleaseMode);
    return config;
  }

  factory AuthConfig.fromJson(Object? json) {
    final root = _map(json, 'the file');
    final scopes =
        (root['scopes'] as List?)?.whereType<String>().toList(
          growable: false,
        ) ??
        const [];
    if (scopes.isEmpty) {
      throw const AuthConfigError('scopes is required');
    }
    final android = _map(root['android'] ?? const {}, 'android');
    final providers = _map(root['providers'] ?? const {}, 'providers');
    return AuthConfig(
      issuer: _string(root['issuer'], 'issuer'),
      clientId: _string(root['client_id'], 'client_id'),
      redirectUri: _string(root['redirect_uri'], 'redirect_uri'),
      scopes: scopes,
      playCloudProjectNumber:
          android['play_cloud_project_number'] as String? ?? '',
      providers: {
        for (final MapEntry(:key, :value) in providers.entries)
          key: ProviderConfig.fromJson(key, _map(value, 'providers.$key')),
      },
    );
  }

  /// The identity server, exactly as its tokens name it (`iss`).
  final String issuer;

  /// This app's client ID: a public client, held by PKCE.
  final String clientId;

  /// A redirect URI registered for the app, with its own scheme (RFC 8252): a sign-in in the
  /// browser comes back to it.
  final String redirectUri;
  final List<String> scopes;

  /// Play Integrity's Google Cloud project, for a build Play did not install; may be empty.
  final String playCloudProjectNumber;

  /// Each provider's SDK settings, by the provider's slug on the server.
  final Map<String, ProviderConfig> providers;

  Uri get issuerUri => Uri.parse(issuer);
  String get redirectScheme => Uri.parse(redirectUri).scheme;
  String get scope => scopes.join(' ');

  /// What the app has for a provider the server offers, by its slug.
  ProviderConfig? provider(String slug) => providers[slug];

  /// https, except plain http to this machine in a debug build.
  void check({required bool release}) {
    final uri = Uri.tryParse(issuer);
    if (uri == null ||
        !uri.hasScheme ||
        uri.host.isEmpty ||
        uri.hasQuery ||
        uri.hasFragment) {
      throw AuthConfigError('issuer is not a URL: "$issuer"');
    }
    final loopback = const {'localhost', '127.0.0.1', '::1'}.contains(uri.host);
    if (uri.scheme != 'https' &&
        (release || !loopback || uri.scheme != 'http')) {
      throw AuthConfigError(
        'issuer must use https${release ? ' in a release build' : ''}: $issuer',
      );
    }
    final redirect = Uri.tryParse(redirectUri);
    if (redirect == null ||
        !redirect.scheme.contains('.') ||
        const {'http', 'https'}.contains(redirect.scheme) ||
        redirect.hasQuery ||
        redirect.hasFragment) {
      throw AuthConfigError(
        'redirect_uri must be a private-use scheme: $redirectUri',
      );
    }
    for (final entry in providers.values) {
      entry.check();
    }
  }

  static Map<String, Object?> _map(Object? value, String what) {
    if (value is Map<String, Object?>) return value;
    throw AuthConfigError('$what is not an object');
  }

  static String _string(Object? value, String what) {
    if (value is String && value.isNotEmpty) return value;
    throw AuthConfigError('$what is required');
  }
}

/// What a provider's own SDK or app needs to sign people in from this app. Which provider is
/// which kind, and whether it is offered at all, is the server's answer at each sign-in.
@immutable
class ProviderConfig {
  const ProviderConfig({
    required this.slug,
    this.clientId = '',
    this.iosClientId = '',
    this.androidAppLink = '',
    this.iosAppLink = '',
  });

  factory ProviderConfig.fromJson(String slug, Map<String, Object?> json) =>
      ProviderConfig(
        slug: slug,
        clientId: json['client_id'] as String? ?? '',
        iosClientId: json['ios_client_id'] as String? ?? '',
        androidAppLink: json['android_app_link'] as String? ?? '',
        iosAppLink: json['ios_app_link'] as String? ?? '',
      );

  final String slug;

  /// The provider's web client (Google: the SDK's `serverClientId`; Telegram: the bot ID).
  final String clientId;

  /// Google's iOS OAuth client, which signs in on iOS.
  final String iosClientId;

  /// Where the provider's app sends the sign-in back to each platform's build (Telegram's App
  /// Link, from @BotFather → Login Widget).
  final String androidAppLink;
  final String iosAppLink;

  /// This platform's own client of the provider; empty where none.
  String get appClientId =>
      defaultTargetPlatform == TargetPlatform.iOS ? iosClientId : '';

  /// This platform's App Link; empty where none.
  String get appLink =>
      defaultTargetPlatform == TargetPlatform.iOS ? iosAppLink : androidAppLink;

  void check() {
    for (final link in [androidAppLink, iosAppLink]) {
      if (link.isEmpty) continue;
      final parsed = Uri.tryParse(link);
      if (parsed == null || parsed.scheme != 'https' || parsed.host.isEmpty) {
        throw AuthConfigError(
          'providers.$slug: an App Link must be https: $link',
        );
      }
    }
  }
}

class AuthConfigError implements Exception {
  const AuthConfigError(this.message);
  final String message;

  @override
  String toString() => '${AuthConfig.path}: $message';
}
