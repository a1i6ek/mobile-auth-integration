import 'package:http/http.dart' as http;

import 'auth_repository.dart';

/// The client for this app's own APIs: each request carries the access token as `Bearer`; on a
/// 401 the token is renewed once (shared with every other request refused alongside it) and
/// the request sent once more. The token goes only to [origins] (the identity server and the
/// app's API): a request anywhere else is refused before anything is sent.
class AuthHttpClient extends http.BaseClient {
  AuthHttpClient(this._auth, {required Set<String> origins, http.Client? inner})
    : _origins = Set.unmodifiable(origins),
      _inner = inner ?? http.Client();

  final AuthRepository _auth;
  final Set<String> _origins;
  final http.Client _inner;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    if (!_origins.contains(request.url.origin)) {
      throw ArgumentError.value(
        request.url.origin,
        'url',
        'the access token is not sent there',
      );
    }
    final token = await _auth.accessToken();
    final retry = _copy(request);
    final response = await _inner.send(_withToken(request, token));
    if (response.statusCode != 401 || retry == null) return response;
    await response.stream.drain<void>();
    final renewed = await _auth.accessTokenAfter(token);
    return _inner.send(_withToken(retry, renewed));
  }

  static http.BaseRequest _withToken(http.BaseRequest request, String token) =>
      request..headers['Authorization'] = 'Bearer $token';

  /// A copy to send again; only plain requests, whose body is in memory.
  static http.Request? _copy(http.BaseRequest request) {
    if (request is! http.Request) return null;
    return http.Request(request.method, request.url)
      ..headers.addAll(request.headers)
      ..bodyBytes = request.bodyBytes
      ..followRedirects = request.followRedirects
      ..maxRedirects = request.maxRedirects
      ..persistentConnection = request.persistentConnection;
  }

  @override
  void close() => _inner.close();
}
