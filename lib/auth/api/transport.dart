import 'dart:async';
import 'dart:convert';
import 'dart:io' show SocketException, HandshakeException;

import 'package:http/http.dart' as http;

import 'auth_failure.dart';
import 'json.dart';

/// The one HTTP client the auth code uses: the issuer's base URL, a timeout on every call, and
/// failures turned into [AuthFailure]. TLS is the platform's, never relaxed. Nothing here logs:
/// bodies hold passwords, codes and tokens.
class Transport {
  Transport({
    required Uri issuer,
    http.Client? client,
    this.timeout = const Duration(seconds: 15),
  }) : _base = issuer.replace(path: issuer.path.replaceAll(RegExp(r'/+$'), '')),
       _http = client ?? http.Client();

  final Uri _base;
  final http.Client _http;
  final Duration timeout;

  Uri url(String path) => _base.replace(path: '${_base.path}$path');

  /// A JSON call (the native API, the account API).
  Future<JsonObject> postJson(String path, JsonObject body) => _send(
    () => _http.post(
      url(path),
      headers: const {
        'Content-Type': 'application/json',
        'Accept': 'application/json',
      },
      body: jsonEncode(body),
    ),
  );

  /// A form call (the provider's `/oauth2/*` endpoints).
  Future<JsonObject> postForm(String path, Map<String, String> form) => _send(
    () => _http.post(
      url(path),
      headers: const {'Accept': 'application/json'},
      body: form,
    ),
  );

  Future<JsonObject> _send(Future<http.Response> Function() call) async {
    final http.Response response;
    try {
      response = await call().timeout(timeout);
    } on TimeoutException {
      throw const NetworkFailure();
    } on SocketException {
      throw const NetworkFailure();
    } on HandshakeException {
      throw const NetworkFailure();
    } on http.ClientException {
      throw const NetworkFailure();
    }
    final body = decodeObject(
      utf8.decode(response.bodyBytes, allowMalformed: true),
    );
    if (response.statusCode >= 200 && response.statusCode < 300) return body;
    throw AuthFailure.fromAnswer(
      response.statusCode,
      body,
      retryAfter: int.tryParse(response.headers['retry-after'] ?? ''),
    );
  }

  void close() => _http.close();
}
