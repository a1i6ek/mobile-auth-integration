import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../config.dart';
import 'pkce.dart';
import 'session.dart';

/// What the token endpoint gave.
class TokenGrant {
  const TokenGrant({
    required this.accessToken,
    required this.accessExpiresAt,
    this.refreshToken,
    this.idToken,
  });

  final String accessToken;
  final DateTime accessExpiresAt;
  final String? refreshToken;
  final String? idToken;
}

/// The identity server said no, as an OAuth error (RFC 6749): `invalid_grant` when the sign-in
/// is over (signed out elsewhere, the account blocked, the refresh token expired or revoked).
class OAuthError implements Exception {
  const OAuthError(this.error, [this.description]);

  final String error;
  final String? description;

  bool get sessionEnded => error == 'invalid_grant';

  @override
  String toString() => description == null ? error : '$error: $description';
}

/// The OAuth side of the identity server: discovery, the token endpoint, revocation. Requests
/// are forms with the client ID and no secret: a public client, held by PKCE.
class OAuthClient {
  OAuthClient(this.config, {http.Client? client}) : _http = client ?? http.Client();

  final AppConfig config;
  final http.Client _http;
  Map<String, Object?>? _discovery;

  static const timeout = Duration(seconds: 15);

  Uri endpoint(String path) => Uri.parse('${config.issuer.replaceAll(RegExp(r'/$'), '')}$path');

  /// The discovery document, fetched once, and only if it names this issuer (a server that
  /// names another is not the one configured).
  Future<Map<String, Object?>> discovery() async {
    if (_discovery case final cached?) return cached;
    final response = await _http
        .get(endpoint('/.well-known/openid-configuration'))
        .timeout(timeout);
    final json = decodeObject(response.body);
    if (response.statusCode != 200 || json['issuer'] != config.issuer) {
      throw const OAuthError('invalid_issuer', 'the server does not name the configured issuer');
    }
    return _discovery = json;
  }

  Future<Uri> _endpoint(String name, String fallback) async {
    final value = (await discovery())[name];
    return value is String ? Uri.parse(value) : endpoint(fallback);
  }

  /// RFC 6749 §4.1.3 with PKCE: the code a sign-in ended with. Its ID token is checked: this
  /// issuer, this app, this sign-in's nonce (OIDC Core 3.1.3.7). Its signature is not: it came
  /// straight from the token endpoint over TLS, and the app only reads who signed in.
  Future<TokenGrant> exchange(String code, SignInSecrets secrets) async {
    final grant = await _token({
      'grant_type': 'authorization_code',
      'code': code,
      'redirect_uri': config.redirectUri,
      'client_id': config.clientId,
      'code_verifier': secrets.verifier,
    });
    final idToken = grant.idToken;
    if (idToken != null) {
      final claims = jwtClaims(idToken);
      final audience = claims['aud'];
      final forThisApp =
          audience == config.clientId || (audience is List && audience.contains(config.clientId));
      if (claims['iss'] != config.issuer || !forThisApp || claims['nonce'] != secrets.nonce) {
        throw const OAuthError('invalid_id_token', 'the ID token is not for this sign-in');
      }
    }
    return grant;
  }

  /// A new access token, and a new refresh token: each refresh rotates it, and the old one is
  /// spent (used again after 30 s, it ends the whole sign-in).
  Future<TokenGrant> refresh(String refreshToken) => _token({
    'grant_type': 'refresh_token',
    'refresh_token': refreshToken,
    'client_id': config.clientId,
  });

  /// RFC 7009: ends the sign-in the refresh token belongs to, and its session on the server.
  Future<void> revoke(String refreshToken) async {
    await _http
        .post(
          await _endpoint('revocation_endpoint', '/oauth2/revoke'),
          body: {
            'token': refreshToken,
            'token_type_hint': 'refresh_token',
            'client_id': config.clientId,
          },
        )
        .timeout(timeout);
  }

  Future<TokenGrant> _token(Map<String, String> form) async {
    final response = await _http
        .post(await _endpoint('token_endpoint', '/oauth2/token'), body: form)
        .timeout(timeout);
    final json = decodeObject(response.body);
    if (response.statusCode != 200) {
      throw OAuthError(
        json['error'] as String? ?? 'http_${response.statusCode}',
        json['error_description'] as String?,
      );
    }
    final access = json['access_token'];
    if (access is! String || access.isEmpty) {
      throw const OAuthError('invalid_response', 'no access token');
    }
    return TokenGrant(
      accessToken: access,
      accessExpiresAt: DateTime.now().add(
        Duration(seconds: (json['expires_in'] as num?)?.toInt() ?? 300),
      ),
      refreshToken: json['refresh_token'] as String?,
      idToken: json['id_token'] as String?,
    );
  }
}

Map<String, Object?> decodeObject(String body) {
  if (body.isEmpty) return const {};
  try {
    final json = jsonDecode(body);
    return json is Map<String, Object?> ? json : const {};
  } on FormatException {
    return const {};
  }
}
