import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// The identity server and this app as registered there: `config/auth.json`, the file the
/// admin panel exports (Applications → the app → Export config.json; `config/FORMAT.md`).
/// The Android build reads the same file for the application ID, the redirect scheme and the
/// App Link hosts, so the two never disagree.
class AppConfig {
  const AppConfig({
    required this.issuer,
    required this.clientId,
    this.name = '',
    this.redirectUri = defaultRedirectUri,
    this.scopes = defaultScopes,
    this.androidPackage = '',
    this.playCloudProjectNumber = '',
    this.social = const [],
  });

  /// The file chosen with `--dart-define=AUTH_CONFIG=config/auth.dev.json`, else
  /// `config/auth.json`. Both are assets (pubspec.yaml).
  static const path = String.fromEnvironment('AUTH_CONFIG', defaultValue: 'config/auth.json');

  /// The app's own provider settings: where each provider's app sends this app's builds back
  /// (Telegram's App Link from @BotFather). The server keeps none of these, so the export
  /// leaves them empty and a new export never loses them.
  static const providerAppsPath = 'config/provider_apps.json';

  static Future<AppConfig> load({AssetBundle? bundle}) async {
    final assets = bundle ?? rootBundle;
    final text = await assets.loadString(path);
    final providerApps = await assets.loadString(providerAppsPath);
    final config = AppConfig.fromJson(jsonDecode(text), providerApps: jsonDecode(providerApps));
    config.check(release: kReleaseMode);
    return config;
  }

  /// Reads an exported file, refusing one of another format or version: an app built against
  /// version 1 cannot know what a later one means.
  ///
  /// [providerApps] (`config/provider_apps.json`) fills in each offered provider's app redirects
  /// the export left empty. A provider the export doesn't offer stays off, whatever it says.
  factory AppConfig.fromJson(Object? json, {Object? providerApps}) {
    final root = _map(json, 'the file');
    final own = _map(providerApps ?? const <String, Object?>{}, 'provider_apps.json');
    if (root['format'] != 'id-mobile-config' || root['version'] != 1) {
      throw const FormatException(
        'auth config: not an id-mobile-config version 1 file (export it from the admin panel)',
      );
    }
    final app = _map(root['application'], 'application');
    final android = _map(root['android'] ?? const {}, 'android');
    final scopes = (app['scopes'] as List?)?.whereType<String>().toList();
    return AppConfig(
      issuer: _string(root['issuer'], 'issuer'),
      clientId: _string(app['client_id'], 'application.client_id'),
      name: app['name'] as String? ?? '',
      redirectUri: _string(app['redirect_uri'], 'application.redirect_uri'),
      scopes: scopes == null || scopes.isEmpty ? defaultScopes : scopes,
      androidPackage: android['package'] as String? ?? '',
      playCloudProjectNumber: android['play_cloud_project_number'] as String? ?? '',
      social: [
        for (final entry in (root['social'] as List?) ?? const [])
          SocialAppConfig.fromJson(_map(entry, 'social[]'), own: own),
      ],
    );
  }

  /// The identity server, exactly as its tokens' `iss` (`https://id.avtotet.com`).
  final String issuer;

  /// The mobile application's client ID: a public client, no secret, PKCE on every sign-in.
  final String clientId;
  final String name;

  /// A registered redirect URI with a private-use scheme (RFC 8252): a native sign-in never
  /// opens it; a social sign-in in the browser comes back to it with the code.
  final String redirectUri;

  /// What a sign-in asks for. The server grants only what the application may use and leaves
  /// out the rest; `offline_access` brings the refresh token that keeps people signed in.
  final List<String> scopes;

  /// The Android application ID the panel lists for this app (the build uses the same).
  final String androidPackage;

  /// Play Integrity for a build not installed from Google Play: its Google Cloud project.
  final String playCloudProjectNumber;

  /// What the providers' own apps need (Telegram: the bot ID and its App Link).
  final List<SocialAppConfig> social;

  String get redirectScheme => Uri.parse(redirectUri).scheme;

  /// The provider's app settings for this platform, if it can sign in through its app.
  SocialAppConfig? socialApp(String slug) {
    for (final entry in social) {
      if (entry.slug == slug && entry.usable) return entry;
    }
    return null;
  }

  static const defaultRedirectUri = 'com.avtotet.store:/oauth2redirect';
  static const defaultScopes = ['openid', 'profile', 'email', 'phone', 'offline_access', 'roles'];

  /// https, except plain http to this machine in a debug build: tokens and passwords never
  /// cross a network in the clear. The redirect is a private-use scheme, never a web address.
  void check({required bool release}) {
    final uri = Uri.tryParse(issuer);
    if (uri == null || !uri.hasScheme || uri.host.isEmpty || uri.hasQuery || uri.hasFragment) {
      throw StateError('issuer is not a URL: "$issuer"');
    }
    if (uri.scheme != 'https' && (release || !_loopback(uri))) {
      throw StateError('issuer must use https${release ? ' in a release build' : ''}: $issuer');
    }
    if (clientId.isEmpty) throw StateError('application.client_id is required');
    final redirect = Uri.tryParse(redirectUri);
    if (redirect == null ||
        !redirect.scheme.contains('.') ||
        const {'http', 'https'}.contains(redirect.scheme) ||
        redirect.hasQuery ||
        redirect.hasFragment) {
      throw StateError('application.redirect_uri must be a private-use scheme: $redirectUri');
    }
    for (final entry in social) {
      entry.check();
    }
  }

  static bool _loopback(Uri uri) =>
      uri.scheme == 'http' && const {'localhost', '127.0.0.1', '::1'}.contains(uri.host);

  static Map<String, Object?> _map(Object? value, String what) {
    if (value is Map<String, Object?>) return value;
    throw FormatException('auth config: $what is not an object');
  }

  static String _string(Object? value, String what) {
    if (value is String && value.isNotEmpty) return value;
    throw FormatException('auth config: $what is required');
  }
}

/// A social provider's app settings, as exported.
class SocialAppConfig {
  const SocialAppConfig({
    required this.slug,
    required this.kind,
    this.name = '',
    this.appClientId = '',
    this.androidRedirectUri = '',
    this.iosRedirectUri = '',
  });

  factory SocialAppConfig.fromJson(
    Map<String, Object?> json, {
    Map<String, Object?> own = const {},
  }) {
    final slug = AppConfig._string(json['slug'], 'social[].slug');
    final mine = AppConfig._map(own[slug] ?? const <String, Object?>{}, 'provider_apps.$slug');
    String pick(String key) {
      final exported = json[key] as String? ?? '';
      return exported.isNotEmpty ? exported : mine[key] as String? ?? '';
    }

    return SocialAppConfig(
      slug: slug,
      kind: AppConfig._string(json['kind'], 'social[].kind'),
      name: json['name'] as String? ?? '',
      appClientId: json['app_client_id'] as String? ?? '',
      androidRedirectUri: pick('android_redirect_uri'),
      iosRedirectUri: pick('ios_redirect_uri'),
    );
  }

  final String slug;
  final String kind;
  final String name;
  final String appClientId;
  final String androidRedirectUri;
  final String iosRedirectUri;

  /// Where the provider's app sends this platform's sign-in back.
  String get redirectUri =>
      defaultTargetPlatform == TargetPlatform.iOS ? iosRedirectUri : androidRedirectUri;

  bool get usable => appClientId.isNotEmpty && redirectUri.isNotEmpty;

  /// The provider's app answers only to https (an App Link or universal link): a link no
  /// other app can claim.
  void check() {
    for (final uri in [androidRedirectUri, iosRedirectUri].where((u) => u.isNotEmpty)) {
      final parsed = Uri.tryParse(uri);
      if (parsed == null || parsed.scheme != 'https' || parsed.host.isEmpty) {
        throw StateError('social "$slug": redirect must be an https App Link: $uri');
      }
    }
  }
}
