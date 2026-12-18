import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../api/auth_failure.dart';
import '../api/models.dart';
import '../api/oauth_api.dart';
import '../flow/ports.dart';
import 'session.dart';
import 'token_store.dart';

enum AuthStatus { starting, signedOut, signedIn }

/// What renews and ends tokens: the token and revocation endpoints.
abstract interface class TokenAuthority {
  Future<TokenResponse> refresh(String refreshToken);
  Future<void> revoke(String refreshToken);
}

class OAuthTokenAuthority implements TokenAuthority {
  const OAuthTokenAuthority(this._oauth);
  final OAuthApi _oauth;

  @override
  Future<TokenResponse> refresh(String refreshToken) =>
      _oauth.refresh(refreshToken);

  @override
  Future<void> revoke(String refreshToken) => _oauth.revoke(refreshToken);
}

/// The session ended, or there is none: sign in again.
class SignInRequired implements Exception {
  const SignInRequired();

  @override
  String toString() => 'SignInRequired';
}

/// Who is signed in, and a fresh access token, for the whole app.
///
/// A sign-in lasts until the person signs out or the server ends it (`invalid_grant`: signed
/// out on the account page, the account blocked, the refresh token expired). Offline or a
/// server error never signs anyone out: the session is kept and renewed when the network is
/// back.
///
/// One refresh at a time: each one rotates the refresh token, and the new one is saved before
/// the new access token is used.
class AuthRepository extends ChangeNotifier implements TokenSink {
  AuthRepository({
    required this._authority,
    required this._store,
    DateTime Function()? clock,
  }) : _now = clock ?? DateTime.now;

  final TokenAuthority _authority;
  final TokenStore _store;
  final DateTime Function() _now;

  /// Renew this long before expiry, so a token never expires on its way to an API.
  static const renewBefore = Duration(seconds: 60);

  final _changes = StreamController<AuthStatus>.broadcast();
  AuthStatus _status = AuthStatus.starting;
  Session? _session;
  Future<Session>? _refreshing;
  Timer? _timer;
  int _failures = 0;
  bool _offline = false;
  bool _ended = false;

  AuthStatus get status => _status;

  /// Every change of [status], for the app's router.
  Stream<AuthStatus> get changes => _changes.stream;

  Session? get session => _session;
  bool get isSignedIn => _status == AuthStatus.signedIn;

  /// The last renewal could not reach the server; the session is kept, and retried.
  bool get offline => _offline;

  /// The server ended the session (rather than the person signing out).
  bool get sessionEnded => _ended;

  bool get canRenew => _session?.refreshToken != null;

  /// Signed in, but the access token expired with nothing to renew it.
  bool get expired {
    final session = _session;
    return session != null &&
        !canRenew &&
        session.expiresWithin(Duration.zero, _now());
  }

  /// Opens the app signed in from what the device kept, offline too, then renews.
  Future<void> restore() async {
    StoredTokens? stored;
    try {
      stored = await _store.read();
    } on Object {
      await _store.clear();
    }
    if (stored == null) {
      _set(AuthStatus.signedOut, null);
      return;
    }
    _set(
      AuthStatus.signedIn,
      Session(
        accessToken: '',
        accessExpiresAt: DateTime.fromMillisecondsSinceEpoch(0),
        refreshToken: stored.refreshToken,
        idToken: stored.idToken,
        signedInWith: stored.signedInWith,
      ),
    );
    await renewIfDue();
  }

  /// Keeps the tokens a sign-in ended with.
  @override
  Future<void> signedIn(
    TokenResponse tokens, {
    SignedInWith via = SignedInWith.other,
  }) async {
    _ended = false;
    await _keep(
      Session(
        accessToken: tokens.accessToken,
        accessExpiresAt: _now().add(tokens.expiresIn),
        refreshToken: tokens.refreshToken,
        idToken: tokens.idToken,
        signedInWith: via,
      ),
    );
  }

  /// A valid access token: the current one, or a renewed one.
  Future<String> accessToken({bool force = false}) async {
    final session = _session;
    if (session == null) throw const SignInRequired();
    if (!force &&
        session.accessToken.isNotEmpty &&
        !session.expiresWithin(renewBefore, _now())) {
      return session.accessToken;
    }
    if (!canRenew) {
      if (session.accessToken.isNotEmpty &&
          !session.expiresWithin(Duration.zero, _now())) {
        return session.accessToken;
      }
      throw const SignInRequired();
    }
    return (await _refresh()).accessToken;
  }

  /// After an API refused [rejected] with 401: a newer token if one came meanwhile, else one
  /// refresh shared by every caller that saw the same refusal.
  Future<String> accessTokenAfter(String rejected) async {
    final session = _session;
    if (session == null) throw const SignInRequired();
    if (session.accessToken.isNotEmpty && session.accessToken != rejected) {
      return session.accessToken;
    }
    if (!canRenew) throw const SignInRequired();
    return (await _refresh()).accessToken;
  }

  /// Renews when due, quietly: for the timer and the app's resume.
  Future<void> renewIfDue() async {
    final session = _session;
    if (session == null || !canRenew) return;
    if (session.accessToken.isNotEmpty &&
        !session.expiresWithin(renewBefore, _now())) {
      return _schedule();
    }
    try {
      await _refresh();
    } on Object {
      // Offline: _refresh scheduled another try. A refused grant has signed out.
    }
  }

  Future<Session> _refresh() =>
      _refreshing ??= _doRefresh().whenComplete(() => _refreshing = null);

  Future<Session> _doRefresh() async {
    final session = _session!;
    try {
      final tokens = await _authority.refresh(session.refreshToken!);
      _failures = 0;
      _offline = false;
      final next = session.refreshed(
        accessToken: tokens.accessToken,
        accessExpiresAt: _now().add(tokens.expiresIn),
        refreshToken: tokens.refreshToken,
        idToken: tokens.idToken,
      );
      await _keep(next); // saved before use: the old refresh token is spent
      return next;
    } on AuthFailure catch (failure) {
      if (_endsSession(failure)) {
        _ended = true;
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

  static bool _endsSession(AuthFailure failure) => switch (failure) {
    InvalidGrant() || NativeSignInOff() => true,
    UnknownFailure(code: 'invalid_client') => true,
    _ => false,
  };

  /// Offline: try again in 15 s, doubling to 5 minutes.
  void _retryLater() {
    _offline = true;
    _failures++;
    notifyListeners();
    _timer?.cancel();
    final seconds = min(300, 15 * pow(2, _failures - 1).toInt());
    _timer = Timer(Duration(seconds: seconds), renewIfDue);
  }

  void _schedule() {
    _timer?.cancel();
    final session = _session;
    if (session == null || !canRenew) return;
    final wait = session.accessExpiresAt
        .subtract(renewBefore)
        .difference(_now());
    _timer = Timer(wait.isNegative ? Duration.zero : wait, renewIfDue);
  }

  /// Signs out here at once, then revokes the refresh token, which ends its session at the
  /// server. Offline, the tokens are wiped anyway.
  Future<void> signOut() async {
    final refreshToken = _session?.refreshToken;
    _ended = false;
    await _forget();
    if (refreshToken == null) return;
    try {
      await _authority.revoke(refreshToken);
    } on Object {
      // Unreachable: the access token expires within minutes, the refresh token unused.
    }
  }

  Future<void> _keep(Session session) async {
    final refresh = session.refreshToken;
    if (refresh != null) {
      await _store.write(
        StoredTokens(
          refreshToken: refresh,
          idToken: session.idToken,
          signedInWith: session.signedInWith,
        ),
      );
    } else {
      await _store.clear();
    }
    _set(AuthStatus.signedIn, session);
    _schedule();
  }

  Future<void> _forget() async {
    _timer?.cancel();
    _offline = false;
    _failures = 0;
    try {
      await _store.clear();
    } finally {
      _set(AuthStatus.signedOut, null);
    }
  }

  void _set(AuthStatus status, Session? session) {
    final changed = status != _status;
    _status = status;
    _session = session;
    if (changed) _changes.add(status);
    notifyListeners();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _changes.close();
    super.dispose();
  }
}
