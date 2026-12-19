import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:store/auth/api/auth_failure.dart';
import 'package:store/auth/api/models.dart';
import 'package:store/auth/session/auth_http_client.dart';
import 'package:store/auth/session/auth_repository.dart';
import 'package:store/auth/session/token_store.dart';
import 'package:store/auth/session/user_info.dart';

class _Store implements TokenStore {
  StoredTokens? kept;
  @override
  Future<StoredTokens?> read() async => kept;
  @override
  Future<void> write(StoredTokens tokens) async => kept = tokens;
  @override
  Future<void> clear() async => kept = null;
}

/// Each refresh rotates; [refuse] makes the next one fail as the server would.
class _Authority implements TokenAuthority {
  int refreshes = 0;
  AuthFailure? refuse;
  @override
  Future<TokenResponse> refresh(String refreshToken) async {
    refreshes++;
    if (refuse case final failure?) throw failure;
    return TokenResponse(
      accessToken: 'access-${refreshes + 1}',
      expiresIn: const Duration(minutes: 5),
      refreshToken: 'refresh-${refreshes + 1}',
    );
  }

  @override
  Future<void> revoke(String refreshToken) async {}
}

void main() {
  final issuer = Uri.parse('https://id.example.com');
  late _Authority authority;
  late AuthRepository auth;

  setUp(() async {
    authority = _Authority();
    auth = AuthRepository(authority: authority, store: _Store());
    await auth.signedIn(
      const TokenResponse(
        accessToken: 'access-1',
        expiresIn: Duration(minutes: 5),
        refreshToken: 'refresh-1',
      ),
    );
  });

  UserInfoApi api(Future<http.Response> Function(http.Request) answer) =>
      UserInfoApi(
        AuthHttpClient(
          auth,
          origins: {issuer.origin},
          inner: MockClient(answer),
        ),
        issuer,
      );

  test('asks the server, with the session\'s access token', () async {
    late http.Request sent;
    final profile = await api((request) async {
      sent = request;
      return http.Response(
        jsonEncode({'sub': 'user-1', 'email': 'a@x.com'}),
        200,
      );
    }).fetch(subject: 'user-1');

    expect(sent.url.toString(), 'https://id.example.com/oauth2/userinfo');
    expect(sent.headers['Authorization'], 'Bearer access-1');
    expect(profile['email'], 'a@x.com');
  });

  test('renews once on a 401, then asks again', () async {
    final tokens = <String?>[];
    final profile = await api((request) async {
      tokens.add(request.headers['Authorization']);
      return tokens.length == 1
          ? http.Response('', 401)
          : http.Response(jsonEncode({'sub': 'user-1'}), 200);
    }).fetch(subject: 'user-1');

    expect(tokens, ['Bearer access-1', 'Bearer access-2']);
    expect(profile['sub'], 'user-1');
  });

  test('a session the server ended signs out', () async {
    authority.refuse = const InvalidGrant();
    await expectLater(
      api((_) async => http.Response('', 401)).fetch(subject: 'user-1'),
      throwsA(isA<SignInRequired>()),
    );
    expect(auth.session, isNull);
  });

  test('another subject\'s profile is never used', () async {
    await expectLater(
      api((_) async => http.Response(jsonEncode({'sub': 'someone-else'}), 200))
          .fetch(subject: 'user-1'),
      throwsA(isA<UnexpectedAnswer>()),
    );
  });

  test('what is not a profile is refused', () async {
    for (final body in ['not json', '[]', '{"email":"a@x.com"}']) {
      await expectLater(
        api((_) async => http.Response(body, 200)).fetch(subject: 'user-1'),
        throwsA(isA<UnexpectedAnswer>()),
        reason: body,
      );
    }
  });

  test('offline and server failures say so', () async {
    await expectLater(
      api((_) async => throw http.ClientException('down')).fetch(subject: ''),
      throwsA(isA<NetworkFailure>()),
    );
    await expectLater(
      api((_) async => http.Response('', 502)).fetch(subject: ''),
      throwsA(isA<ServerFailure>()),
    );
  });
}
