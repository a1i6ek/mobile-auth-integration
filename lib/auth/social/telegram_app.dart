import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

import '../api/auth_failure.dart';
import '../flow/pkce.dart';

/// The person went back without confirming in Telegram.
class TelegramCancelled implements Exception {
  const TelegramCancelled();
}

/// Telegram could not be used (not installed, no link): the caller falls back to the browser.
class TelegramUnavailable implements Exception {
  const TelegramUnavailable(this.reason);
  final String reason;

  @override
  String toString() => reason;
}

/// Signing in with Telegram in the Telegram app, as Telegram's own Login SDK does, with the one
/// thing the SDK cannot do: carry the identity server's `app_nonce`, so the ID token is good for
/// this sign-in only (`POST /api/v1/native/social/telegram` checks it).
///
/// 1. `oauth.telegram.org/crossapp` with the bot's client ID, this app's App Link as the
///    redirect (registered in @BotFather), PKCE, `state` and the nonce: a `tg://` link.
/// 2. The Telegram app asks the person to confirm, then opens the App Link, which only this app
///    receives (assetlinks.json at the link's host names this package and certificate).
/// 3. The code is exchanged at `oauth.telegram.org/token` with this app's PKCE verifier: a code
///    taken on the way is useless without it.
class TelegramAppSignIn {
  TelegramAppSignIn({
    required this.clientId,
    required this.redirectUri,
    http.Client? client,
    TelegramLinks? links,
  }) : _http = client ?? http.Client(),
       _links = links ?? PlatformTelegramLinks();

  /// The bot's ID: the Telegram provider's client ID in the panel, and the tokens' `aud`.
  final String clientId;

  /// The App Link @BotFather gave (`https://app…-login.tg.dev/tglogin`).
  final String redirectUri;
  final http.Client _http;
  final TelegramLinks _links;

  static final _telegram = Uri.parse('https://oauth.telegram.org');

  /// An ID token from Telegram carrying [nonce].
  Future<String> idToken({required String nonce}) async {
    final secrets = SignInSecrets();
    try {
      return await _signIn(secrets, nonce);
    } finally {
      secrets.clear();
    }
  }

  Future<String> _signIn(SignInSecrets secrets, String nonce) async {
    final link = await _crossAppLink(secrets, nonce);
    // Handled from the start: a cancel may come before it is awaited, and still reaches it.
    final callback = _links.next()..ignore();
    if (!await _links.open(link)) {
      unawaited(_links.cancel());
      throw const TelegramUnavailable('Telegram is not installed');
    }
    final answer = await callback;

    final query = answer.queryParameters;
    if (!_isRedirect(answer)) {
      throw const UnexpectedAnswer('telegram_answer');
    }
    if (query['error'] case final String error) {
      throw error == 'access_denied'
          ? const Cancelled()
          : UnknownFailure('telegram_$error');
    }
    // Telegram may leave state out, as its SDK sends none; when it is there it must be ours.
    if (query['state'] case final String state when state != secrets.state) {
      throw const UnexpectedAnswer('telegram_state');
    }
    final code = query['code'];
    if (code == null || code.isEmpty) {
      throw const UnexpectedAnswer('telegram_answer');
    }
    return _exchange(code, secrets);
  }

  /// Exactly the App Link: scheme, host and path, with nothing but a query after them.
  bool _isRedirect(Uri answer) {
    final expected = Uri.parse(redirectUri);
    return answer.scheme == expected.scheme &&
        answer.host == expected.host &&
        !answer.hasPort &&
        answer.userInfo.isEmpty &&
        answer.path == expected.path &&
        !answer.hasFragment;
  }

  Future<Uri> _crossAppLink(SignInSecrets secrets, String nonce) async {
    final uri = _telegram.replace(
      path: '/crossapp',
      queryParameters: {
        'client_id': clientId,
        'response_type': 'code',
        'scope': 'openid profile phone',
        'redirect_uri': redirectUri,
        'state': secrets.state,
        'nonce': nonce,
        'code_challenge': secrets.challenge,
        'code_challenge_method': 'S256',
        'android_sdk': '1',
      },
    );
    final response = await _http
        .get(uri, headers: const {'Accept': 'application/json'})
        .timeout(const Duration(seconds: 15));
    final json = _object(response.body);
    final url =
        json['url'] ?? (json['result'] as Map<String, Object?>?)?['url'];
    if (response.statusCode != 200 ||
        url is! String ||
        !url.startsWith('tg://')) {
      throw TelegramUnavailable('${json['error'] ?? 'no Telegram link'}');
    }
    return Uri.parse(url);
  }

  Future<String> _exchange(String code, SignInSecrets secrets) async {
    final response = await _http
        .post(
          _telegram.replace(path: '/token'),
          headers: const {'Accept': 'application/json'},
          body: {
            'grant_type': 'authorization_code',
            'client_id': clientId,
            'code': code,
            'redirect_uri': redirectUri,
            'code_verifier': secrets.verifier,
          },
        )
        .timeout(const Duration(seconds: 15));
    final json = _object(response.body);
    final token = json['id_token'] ?? json['result'];
    if (response.statusCode != 200 || token is! String) {
      throw const UnknownFailure('telegram_token');
    }
    return token;
  }

  /// Gives up waiting for Telegram ("Cancel" on the waiting screen).
  Future<void> cancel() => _links.cancel();

  static Map<String, Object?> _object(String body) {
    try {
      final json = jsonDecode(body);
      return json is Map<String, Object?> ? json : const {};
    } on FormatException {
      return const {};
    }
  }
}

/// Opening the Telegram app, and the App Link it comes back with.
abstract interface class TelegramLinks {
  Future<bool> open(Uri link);

  /// The next App Link to arrive; fails with [TelegramCancelled] on [cancel].
  Future<Uri> next();
  Future<void> cancel();
}

class PlatformTelegramLinks implements TelegramLinks {
  PlatformTelegramLinks() {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'callback' && call.arguments is String) {
        _waiting?.complete(Uri.parse(call.arguments as String));
        _waiting = null;
      }
    });
  }

  static const _channel = MethodChannel('com.avtotet.store/telegram');
  Completer<Uri>? _waiting;

  @override
  Future<bool> open(Uri link) async {
    try {
      return await launchUrl(
        link,
        mode: LaunchMode.externalNonBrowserApplication,
      );
    } on PlatformException {
      return false;
    }
  }

  @override
  Future<Uri> next() {
    _waiting?.completeError(const TelegramCancelled());
    return (_waiting = Completer<Uri>()).future;
  }

  @override
  Future<void> cancel() async {
    _waiting?.completeError(const TelegramCancelled());
    _waiting = null;
  }
}
