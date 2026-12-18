import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../api/auth_failure.dart';
import '../api/json.dart';
import 'auth_repository.dart';

/// The person's profile from the identity server's userinfo endpoint (OpenID Connect Core
/// §5.3), with the session's own access token: what the server holds now, where the ID token
/// is what it held at sign-in. A session the server has ended answers 401, and the client
/// renews once; a refused renewal signs out ([SignInRequired]).
class UserInfoApi {
  UserInfoApi(this._client, Uri issuer)
    : _url = issuer.replace(
        path: '${issuer.path.replaceAll(RegExp(r'/+$'), '')}/oauth2/userinfo',
      );

  /// An [AuthHttpClient], which adds the access token and renews it on a 401.
  final http.Client _client;
  final Uri _url;

  /// The claims, held to the signed-in [subject] (§5.3.2: a different `sub` is not used).
  Future<JsonObject> fetch({required String subject}) async {
    final http.Response response;
    try {
      response = await _client
          .get(_url, headers: {'Accept': 'application/json'})
          .timeout(const Duration(seconds: 15));
    } on SignInRequired {
      rethrow;
    } on http.ClientException {
      throw const NetworkFailure();
    } on TimeoutException {
      throw const NetworkFailure();
    }
    if (response.statusCode == 401) throw const SignInRequired();
    if (response.statusCode >= 500) throw ServerFailure(response.statusCode);
    if (response.statusCode != 200) {
      throw UnexpectedAnswer('userinfo_${response.statusCode}');
    }
    final Object? body;
    try {
      body = jsonDecode(response.body);
    } on FormatException {
      throw const UnexpectedAnswer('userinfo_not_json');
    }
    if (body is! JsonObject || body['sub'] is! String) {
      throw const UnexpectedAnswer('userinfo_without_sub');
    }
    if (subject.isNotEmpty && body['sub'] != subject) {
      throw const UnexpectedAnswer('userinfo_other_subject');
    }
    return body;
  }
}
