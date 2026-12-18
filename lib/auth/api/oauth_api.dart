import 'auth_failure.dart';
import 'json.dart';
import 'models.dart';
import 'transport.dart';

/// The provider's token and revocation endpoints, as a public client: the client ID and no
/// secret, held by PKCE.
class OAuthApi {
  OAuthApi(
    this._transport, {
    required this.clientId,
    required this.redirectUri,
  });

  final Transport _transport;
  final String clientId;
  final String redirectUri;

  /// RFC 6749 §4.1.3 with the PKCE verifier (RFC 7636).
  Future<TokenResponse> exchangeCode({
    required String code,
    required String verifier,
  }) => _token({
    'grant_type': 'authorization_code',
    'code': code,
    'redirect_uri': redirectUri,
    'client_id': clientId,
    'code_verifier': verifier,
  });

  /// Rotates the refresh token: the one sent is spent.
  Future<TokenResponse> refresh(String refreshToken) => _token({
    'grant_type': 'refresh_token',
    'refresh_token': refreshToken,
    'client_id': clientId,
  });

  /// RFC 7009: ends the sign-in the refresh token belongs to.
  Future<void> revoke(String refreshToken) =>
      _transport.postForm('/oauth2/revoke', {
        'token': refreshToken,
        'token_type_hint': 'refresh_token',
        'client_id': clientId,
      });

  Future<TokenResponse> _token(Map<String, String> form) async {
    final JsonObject json = await _transport.postForm('/oauth2/token', form);
    final tokens = TokenResponse.fromJson(json);
    if (tokens.accessToken.isEmpty) {
      throw const UnexpectedAnswer('token_without_access_token');
    }
    return tokens;
  }
}
