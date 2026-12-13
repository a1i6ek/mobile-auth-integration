import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';

import 'oauth_client.dart';
import 'session.dart';
import 'token_store.dart';

enum AuthStatus { starting, signedOut, signedIn }

/// What renews and ends tokens at the identity server: the token and revocation endpoints.
abstract interface class TokenAuthority {
  Future<TokenGrant> refresh(String refreshToken);
  Future<void> revoke(String refreshToken);
}

class OAuthTokenAuthority implements TokenAuthority {
  const OAuthTokenAuthority(this._oauth);
  final OAuthClient _oauth;

  @override
  Future<TokenGrant> refresh(String refreshToken) => _oauth.refresh(refreshToken);

  @override
  Future<void> revoke(String refreshToken) => _oauth.revoke(refreshToken);
}

/// The access token expired and cannot be renewed: there is no refresh token (the application
/// is not given `offline_access`).
class SignInRequired implements Exception {
  const SignInRequired();

  @override
  String toString() => 'Sign in again to continue';
}

/// Who is signed in, and a fresh access token.
///
/// Like most apps, a sign-in lasts until the person signs out or the identity server ends it
/// (`invalid_grant`: signed out on the account page, the account blocked, the refresh token
/// expired). Being offline or a server error never signs anyone out: the session is kept and
/// renewed when the network is back.
///
/// The access token is renewed in the background shortly before it expires, and when the app
/// comes back to the foreground. One refresh at a time: each one rotates the refresh token, and
/// a spent one used again ends the whole sign-in.
class AuthService extends ChangeNotifier {
  AuthService({required this._authority, required this._store, DateTime Function()? clock})
    : _now = clock ?? DateTime.now;

  final TokenAuthority _authority;
  final TokenStore _store;
  final DateTime Function() _now;

  /// Renew this long before expiry, so a token never expires on its way to an API.
  static const renewBefore = Duration(seconds: 60);

  AuthStatus _status = AuthStatus.starting;
  Session? _session;
  Future<Session>? _refreshing;
  Timer? _timer;
  int _failures = 0;
  bool _offline = false;
  String? _message;

  AuthStatus get status => _status;
  Session? get session => _session;
  bool get isSignedIn => _status == AuthStatus.signedIn;

  /// The last renewal could not reach the server; the session is kept, and retried.
  bool get offline => _offline;

  /// Why the person was signed out.
  String? get message => _message;

  /// The session renews by itself: it has a refresh token.
  bool get canRenew => _session?.refreshToken != null;

  /// Signed in, but the access token expired with nothing to renew it.
  bool get expired {
    final session = _session;
    return session != null && !canRenew && session.expiresWithin(Duration.zero, _now());
  }

  /// Opens the app signed in from what the device kept, at once and offline too, then renews
  /// if due.
  Future<void> restore() async {
    StoredTokens? stored;
    try {
      stored = await _store.read();
    } on Object {
      await _store.clear(); // unreadable: a restored backup, a changed key
    }
    if (stored == null) {
      _set(AuthStatus.signedOut, null);
      return;
    }
    _set(
      AuthStatus.signedIn,
      Session(
        accessToken: stored.accessToken,
        accessExpiresAt: stored.accessExpiresAt,
        refreshToken: stored.refreshToken,
        idToken: stored.idToken,
      ),
    );
    await renewIfDue();
  }

  /// Keeps the tokens a sign-in ended with.
  Future<void> signedIn(TokenGrant grant) async {
    _message = null;
    await _keep(
      Session(
        accessToken: grant.accessToken,
        accessExpiresAt: grant.accessExpiresAt,
        refreshToken: grant.refreshToken,
        idToken: grant.idToken,
      ),
    );
  }

  /// A valid access token: the current one, or a renewed one.
  Future<String> accessToken({bool force = false}) async {
    final session = _session;
    if (session == null) throw const SignInRequired();
    if (!force && !session.expiresWithin(renewBefore, _now())) return session.accessToken;
    if (!canRenew) {
      if (!session.expiresWithin(Duration.zero, _now())) return session.accessToken;
      throw const SignInRequired();
    }
    return (await _refresh()).accessToken;
  }

  /// Renews when due, keeping quiet about failures: for the timer and the app's resume.
  Future<void> renewIfDue() async {
    final session = _session;
    if (session == null || !canRenew) return;
    if (!session.expiresWithin(renewBefore, _now())) return _schedule();
    try {
      await _refresh();
    } on Object {
      // Offline or the server erred: _refresh scheduled another try. A refused grant has
      // already signed out.
    }
  }

  Future<Session> _refresh() => _refreshing ??= _doRefresh().whenComplete(() => _refreshing = null);

  Future<Session> _doRefresh() async {
    final session = _session!;
    try {
      final grant = await _authority.refresh(session.refreshToken!);
      _failures = 0;
      _offline = false;
      final next = session.refreshed(
        accessToken: grant.accessToken,
        accessExpiresAt: grant.accessExpiresAt,
        refreshToken: grant.refreshToken,
        idToken: grant.idToken,
      );
      await _keep(next); // saved before use: the old refresh token is spent
      return next;
    } on OAuthError catch (e) {
      if (e.sessionEnded || e.error == 'invalid_client' || e.error == 'unauthorized_client') {
        _message = 'Your session ended. Sign in again.';
        await _forget();
        throw const SignInRequired();
      }
      _retryLater();
      rethrow;
    } on Object {
      _retryLater();
      rethrow;
    }
  }

  /// Offline: try again in 15 s, doubling to 5 minutes, and say so.
  void _retryLater() {
    _offline = true;
    _failures++;
    notifyListeners();
    _timer?.cancel();
    final seconds = min(300, 15 * pow(2, _failures - 1).toInt());
    _timer = Timer(Duration(seconds: seconds), renewIfDue);
  }

  /// Wakes up to renew a minute before the access token expires.
  void _schedule() {
    _timer?.cancel();
    final session = _session;
    if (session == null || !canRenew) return;
    final wait = session.accessExpiresAt.subtract(renewBefore).difference(_now());
    _timer = Timer(wait.isNegative ? Duration.zero : wait, renewIfDue);
  }

  /// Signs out here at once, then ends the sign-in at the server (revoking the refresh token
  /// ends its session too). Offline, the tokens are forgotten anyway and simply expire.
  Future<void> signOut() async {
    final refreshToken = _session?.refreshToken;
    _message = null;
    await _forget();
    if (refreshToken == null) return;
    try {
      await _authority.revoke(refreshToken);
    } on Object {
      // Unreachable: the access token expires within minutes, the refresh token unused.
    }
  }

  Future<void> _keep(Session session) async {
    await _store.write(
      StoredTokens(
        accessToken: session.accessToken,
        accessExpiresAt: session.accessExpiresAt,
        refreshToken: session.refreshToken,
        idToken: session.idToken,
      ),
    );
    _set(AuthStatus.signedIn, session);
    _schedule();
  }

  Future<void> _forget() async {
    _timer?.cancel();
    _offline = false;
    _failures = 0;
    await _store.clear();
    _set(AuthStatus.signedOut, null);
  }

  void _set(AuthStatus status, Session? session) {
    _status = status;
    _session = session;
    notifyListeners();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}
