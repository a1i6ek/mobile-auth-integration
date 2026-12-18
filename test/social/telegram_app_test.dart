import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:store/auth/api/auth_failure.dart';
import 'package:store/auth/social/telegram_app.dart';

const redirect = 'https://app1724168484-login.tg.dev/tglogin';

class FakeLinks implements TelegramLinks {
  bool installed = true;
  Uri? opened;
  String Function(Map<String, String> crossApp)? answer;
  Map<String, String> crossApp = const {};
  Completer<Uri>? _waiting;

  @override
  Future<bool> open(Uri link) async {
    opened = link;
    if (!installed) return false;
    if (answer case final answer?) {
      scheduleMicrotask(() => _waiting?.complete(Uri.parse(answer(crossApp))));
    }
    return true;
  }

  @override
  Future<Uri> next() => (_waiting = Completer<Uri>()).future;

  @override
  Future<void> cancel() async {
    _waiting?.completeError(const TelegramCancelled());
    _waiting = null;
  }
}

void main() {
  late FakeLinks links;
  late Map<String, String> exchanged;
  late TelegramAppSignIn telegram;

  setUp(() {
    links = FakeLinks();
    exchanged = {};
    final client = MockClient((request) async {
      if (request.url.path == '/crossapp') {
        links.crossApp = request.url.queryParameters;
        if (request.url.queryParameters['redirect_uri'] != redirect) {
          return http.Response('{"error":"Invalid redirect_uri"}', 400);
        }
        return http.Response(
          r'{"url":"tg:\/\/resolve?domain=oauth&startapp=abc"}',
          200,
        );
      }
      if (request.url.path == '/token') {
        exchanged = Uri.splitQueryString(request.body);
        final verifier = exchanged['code_verifier']!;
        final challenge = base64Url
            .encode(sha256.convert(ascii.encode(verifier)).bytes)
            .replaceAll('=', '');
        if (exchanged['code'] != 'tg-code' ||
            challenge != links.crossApp['code_challenge']) {
          return http.Response('{"error":"invalid_grant"}', 400);
        }
        return http.Response(
          jsonEncode({'id_token': 'telegram.id.token'}),
          200,
        );
      }
      return http.Response('', 404);
    });
    telegram = TelegramAppSignIn(
      clientId: '7491884325',
      redirectUri: redirect,
      client: client,
      links: links,
    );
  });

  test(
    'opens the Telegram app with the nonce, then exchanges with the verifier',
    () async {
      links.answer = (q) => '$redirect?code=tg-code&state=${q['state']}';
      final token = await telegram.idToken(nonce: 'server-nonce');
      expect(token, 'telegram.id.token');
      expect(links.opened.toString(), startsWith('tg://resolve'));
      expect(links.crossApp, containsPair('nonce', 'server-nonce'));
      expect(links.crossApp, containsPair('client_id', '7491884325'));
      expect(links.crossApp, containsPair('code_challenge_method', 'S256'));
      expect(links.crossApp, containsPair('scope', 'openid profile phone'));
      expect(exchanged['redirect_uri'], redirect);
      expect(exchanged.containsKey('client_secret'), isFalse);
    },
  );

  test(
    'takes an answer without state, as Telegram\'s SDK flow sends none',
    () async {
      links.answer = (_) => '$redirect?code=tg-code';
      expect(await telegram.idToken(nonce: 'n'), 'telegram.id.token');
    },
  );

  test('refuses an answer for another sign-in, or from elsewhere', () async {
    links.answer = (_) => '$redirect?code=tg-code&state=other';
    await expectLater(
      telegram.idToken(nonce: 'n'),
      throwsA(
        isA<UnexpectedAnswer>().having((p) => p.code, 'code', 'telegram_state'),
      ),
    );
    links.answer = (q) =>
        'https://evil.example/tglogin?code=tg-code&state=${q['state']}';
    await expectLater(
      telegram.idToken(nonce: 'n'),
      throwsA(isA<AuthFailure>()),
    );
    for (final lookalike in [
      'https://app1724168484-login.tg.dev/tglogin2?code=tg-code',
      'https://app1724168484-login.tg.dev:8443/tglogin?code=tg-code',
      'https://x@app1724168484-login.tg.dev/tglogin?code=tg-code',
      'https://app1724168484-login.tg.dev/tglogin?code=tg-code#f',
    ]) {
      links.answer = (_) => lookalike;
      await expectLater(
        telegram.idToken(nonce: 'n'),
        throwsA(isA<AuthFailure>()),
        reason: lookalike,
      );
    }
  });

  test('a code from another sign-in is useless without its verifier', () async {
    links.answer = (q) => '$redirect?code=stolen&state=${q['state']}';
    await expectLater(
      telegram.idToken(nonce: 'n'),
      throwsA(
        isA<UnknownFailure>().having((p) => p.code, 'code', 'telegram_token'),
      ),
    );
  });

  test('Telegram refused, not installed, or cancelled', () async {
    links.answer = (q) => '$redirect?error=access_denied&state=${q['state']}';
    await expectLater(
      telegram.idToken(nonce: 'n'),
      throwsA(isA<AuthFailure>()),
    );

    links.installed = false;
    await expectLater(
      telegram.idToken(nonce: 'n'),
      throwsA(isA<TelegramUnavailable>()),
    );

    links
      ..installed = true
      ..answer = null
      ..opened = null;
    final waiting = telegram.idToken(nonce: 'n');
    while (links.opened == null) {
      await Future<void>.delayed(Duration.zero);
    }
    final cancelled = expectLater(waiting, throwsA(isA<TelegramCancelled>()));
    await telegram.cancel();
    await cancelled;
  });
}
