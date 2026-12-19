import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:store/auth/flow/ports.dart';
import 'package:store/auth/api/auth_failure.dart';
import 'package:store/auth/api/models.dart';
import 'package:store/auth/session/auth_http_client.dart';
import 'package:store/auth/session/auth_repository.dart';
import 'package:store/auth/session/token_store.dart';

class MemoryStore implements TokenStore {
  StoredTokens? kept;
  final writes = <StoredTokens>[];

  @override
  Future<StoredTokens?> read() async => kept;

  @override
  Future<void> write(StoredTokens tokens) async {
    writes.add(tokens);
    kept = tokens;
  }

  @override
  Future<void> clear() async => kept = null;
}

/// The token endpoint: each refresh rotates; it can be slow, refuse, or be unreachable.
class FakeAuthority implements TokenAuthority {
  int refreshes = 0;
  final revoked = <String>[];
  AuthFailure? refuse;
  bool offline = false;
  Completer<void>? gate;
  void Function()? onRefresh;

  @override
  Future<TokenResponse> refresh(String refreshToken) async {
    refreshes++;
    onRefresh?.call();
    await gate?.future;
    if (offline) throw const NetworkFailure();
    if (refuse case final failure?) throw failure;
    return TokenResponse(
      accessToken: 'access-${refreshes + 1}',
      expiresIn: const Duration(minutes: 5),
      refreshToken: 'refresh-${refreshes + 1}',
    );
  }

  @override
  Future<void> revoke(String refreshToken) async {
    if (offline) throw const NetworkFailure();
    revoked.add(refreshToken);
  }
}

void main() {
  late MemoryStore store;
  late FakeAuthority authority;
  late AuthRepository auth;

  setUp(() async {
    store = MemoryStore();
    authority = FakeAuthority();
    auth = AuthRepository(authority: authority, store: store);
    await auth.signedIn(
      const TokenResponse(
        accessToken: 'access-1',
        expiresIn: Duration(minutes: 5),
        refreshToken: 'refresh-1',
        idToken: 'id-1',
      ),
    );
  });

  tearDown(() => auth.dispose());

  test(
    'keeps the refresh and ID tokens on the device, never the access token',
    () {
      expect(store.kept?.refreshToken, 'refresh-1');
      expect(store.kept?.idToken, 'id-1');
      expect(store.kept.toString(), isNot(contains('access')));
    },
  );

  test('concurrent 401s make exactly one refresh, and every request is sent again once', () async {
    final seen = <String>[];
    final api = MockClient((request) async {
      final token = request.headers['Authorization']!;
      seen.add(token);
      return http.Response('', token == 'Bearer access-1' ? 401 : 200);
    });
    final client = AuthHttpClient(
      auth,
      origins: {'https://api.example.com'},
      inner: api,
    );
    authority.gate = Completer();

    final requests = [
      for (var i = 0; i < 5; i++)
        client.get(Uri.parse('https://api.example.com/orders/$i')),
    ];
    await pumpEventQueue();
    authority.gate!.complete();
    final responses = await Future.wait(requests);

    expect(authority.refreshes, 1);
    expect(responses.map((r) => r.statusCode), everyElement(200));
    expect(seen.where((t) => t == 'Bearer access-2'), hasLength(5));
  });

  test('the token is never sent to another host', () async {
    var sent = 0;
    final client = AuthHttpClient(
      auth,
      origins: {'https://api.example.com'},
      inner: MockClient((_) async {
        sent++;
        return http.Response('', 200);
      }),
    );
    for (final elsewhere in [
      'https://evil.example/orders',
      'http://api.example.com/orders',
      'https://api.example.com.evil.example/orders',
    ]) {
      await expectLater(
        client.get(Uri.parse(elsewhere)),
        throwsArgumentError,
        reason: elsewhere,
      );
    }
    expect(sent, 0);
  });

  test(
    'saves the new refresh token before the new access token is used',
    () async {
      authority.onRefresh = () =>
          expect(store.writes.last.refreshToken, 'refresh-1');
      final token = await auth.accessToken(force: true);
      expect(token, 'access-2');
      expect(store.kept?.refreshToken, 'refresh-2');
    },
  );

  test('invalid_grant wipes the tokens and signs out', () async {
    authority.refuse = const InvalidGrant();
    final statuses = <AuthStatus>[];
    auth.changes.listen(statuses.add);
    await expectLater(
      auth.accessToken(force: true),
      throwsA(isA<SignInRequired>()),
    );
    await pumpEventQueue();
    expect(auth.status, AuthStatus.signedOut);
    expect(auth.sessionEnded, isTrue);
    expect(store.kept, isNull);
    expect(statuses, [AuthStatus.signedOut]);
  });

  test('offline keeps the session and says so', () async {
    authority.offline = true;
    await expectLater(
      auth.accessToken(force: true),
      throwsA(isA<NetworkFailure>()),
    );
    expect(auth.status, AuthStatus.signedIn);
    expect(auth.offline, isTrue);
    expect(store.kept?.refreshToken, 'refresh-1');
  });

  test('sign-out revokes the refresh token and wipes the device', () async {
    await auth.signOut();
    expect(authority.revoked, ['refresh-1']);
    expect(store.kept, isNull);
    expect(auth.status, AuthStatus.signedOut);
  });

  test('sign-out offline still wipes the device', () async {
    authority.offline = true;
    await auth.signOut();
    expect(store.kept, isNull);
    expect(auth.status, AuthStatus.signedOut);
  });

  test('a restored session has no access token until it refreshes', () async {
    final restored = AuthRepository(authority: authority, store: store);
    await restored.restore();
    expect(restored.status, AuthStatus.signedIn);
    expect(authority.refreshes, 1);
    expect(await restored.accessToken(), 'access-2');
    restored.dispose();
  });

  test('keeps what the sign-in proved across a restart', () async {
    final store = MemoryStore();
    final first = AuthRepository(authority: FakeAuthority(), store: store);
    await first.signedIn(
      const TokenResponse(
        accessToken: 'a',
        expiresIn: Duration(minutes: 5),
        refreshToken: 'r',
      ),
      via: SignedInWith.phone,
    );
    expect(store.kept!.signedInWith, SignedInWith.phone);

    final restarted = AuthRepository(authority: FakeAuthority(), store: store);
    await restarted.restore();
    expect(restarted.session!.signedInWith, SignedInWith.phone);
    await restarted.accessToken(force: true);
    expect(
      restarted.session!.signedInWith,
      SignedInWith.phone,
      reason: 'a refresh keeps it',
    );
  });
}
