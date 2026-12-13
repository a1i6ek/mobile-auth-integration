import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:store/src/auth/auth_service.dart';
import 'package:store/src/auth/oauth_client.dart';
import 'package:store/src/auth/token_store.dart';

class MemoryTokenStore implements TokenStore {
  StoredTokens? tokens;

  @override
  Future<StoredTokens?> read() async => tokens;

  @override
  Future<void> write(StoredTokens tokens) async => this.tokens = tokens;

  @override
  Future<void> clear() async => tokens = null;
}

class FakeAuthority implements TokenAuthority {
  FakeAuthority(this.now);
  final DateTime Function() now;
  int refreshes = 0;
  Object? error;
  final revoked = <String>[];

  @override
  Future<TokenGrant> refresh(String refreshToken) async {
    refreshes++;
    if (error case final e?) throw e;
    return TokenGrant(
      accessToken: 'access-${refreshes + 1}',
      accessExpiresAt: now().add(const Duration(minutes: 10)),
      refreshToken: 'refresh-${refreshes + 1}',
    );
  }

  @override
  Future<void> revoke(String refreshToken) async => revoked.add(refreshToken);
}

void main() {
  late DateTime now;
  late MemoryTokenStore store;
  late FakeAuthority authority;
  late AuthService auth;

  TokenGrant grant({String? refresh = 'refresh-1'}) => TokenGrant(
    accessToken: 'access-1',
    accessExpiresAt: now.add(const Duration(minutes: 10)),
    refreshToken: refresh,
  );

  setUp(() {
    now = DateTime(2026, 12, 13, 12);
    store = MemoryTokenStore();
    authority = FakeAuthority(() => now);
    auth = AuthService(authority: authority, store: store, clock: () => now);
  });
  tearDown(() => auth.dispose());

  test('opens signed out with nothing kept, signed in with something', () async {
    await auth.restore();
    expect(auth.status, AuthStatus.signedOut);

    await auth.signedIn(grant());
    final again = AuthService(authority: authority, store: store, clock: () => now);
    await again.restore();
    expect(again.isSignedIn, isTrue);
    expect(again.session!.refreshToken, 'refresh-1');
    again.dispose();
  });

  test('renews a minute before expiry, and keeps the rotated refresh token first', () async {
    await auth.signedIn(grant());
    expect(await auth.accessToken(), 'access-1');
    now = now.add(const Duration(minutes: 9, seconds: 30));
    expect(await auth.accessToken(), 'access-2');
    expect(store.tokens!.refreshToken, 'refresh-2');
  });

  test('one refresh at a time', () async {
    await auth.signedIn(grant());
    now = now.add(const Duration(minutes: 11));
    final tokens = await Future.wait([auth.accessToken(), auth.accessToken(), auth.accessToken()]);
    expect(tokens.toSet(), {'access-2'});
    expect(authority.refreshes, 1);
  });

  test('offline keeps the session, says so, and retries', () {
    fakeAsync((async) {
      auth.signedIn(grant());
      async.flushMicrotasks();
      authority.error = const OAuthError('server_error');
      now = now.add(const Duration(minutes: 11));
      auth.renewIfDue();
      async.flushMicrotasks();
      expect(auth.isSignedIn, isTrue);
      expect(auth.offline, isTrue);

      authority.error = null;
      async.elapse(const Duration(seconds: 16));
      expect(auth.offline, isFalse);
      expect(auth.session!.accessToken, 'access-3');
    });
  });

  test('the background timer renews without anyone asking', () {
    fakeAsync((async) {
      auth.signedIn(grant());
      async.flushMicrotasks();
      now = now.add(const Duration(minutes: 9));
      async.elapse(const Duration(minutes: 9, seconds: 1));
      expect(authority.refreshes, 1);
    });
  });

  test('invalid_grant ends it: signed out, tokens forgotten', () async {
    await auth.signedIn(grant());
    authority.error = const OAuthError('invalid_grant');
    now = now.add(const Duration(minutes: 11));
    await expectLater(auth.accessToken(), throwsA(isA<SignInRequired>()));
    expect(auth.status, AuthStatus.signedOut);
    expect(auth.message, contains('ended'));
    expect(store.tokens, isNull);
  });

  test('without a refresh token: valid until expiry, then asks to sign in', () async {
    await auth.signedIn(grant(refresh: null));
    expect(auth.canRenew, isFalse);
    expect(await auth.accessToken(), 'access-1');
    now = now.add(const Duration(minutes: 11));
    expect(auth.expired, isTrue);
    await expectLater(auth.accessToken(), throwsA(isA<SignInRequired>()));
    expect(authority.refreshes, 0);
  });

  test('sign-out forgets at once and revokes the refresh token', () async {
    await auth.signedIn(grant());
    await auth.signOut();
    expect(auth.status, AuthStatus.signedOut);
    expect(store.tokens, isNull);
    expect(authority.revoked, ['refresh-1']);
  });

  test('sign-out offline still signs out', () async {
    await auth.signedIn(grant());
    authority.error = const OAuthError('unreachable');
    await auth.signOut();
    expect(auth.status, AuthStatus.signedOut);
  });
}
