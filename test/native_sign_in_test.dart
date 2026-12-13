import 'package:flutter_test/flutter_test.dart';
import 'package:store/src/auth/native_api.dart';
import 'package:store/src/auth/oauth_client.dart';
import 'package:store/src/auth/session.dart';
import 'package:store/src/config.dart';

import 'fake_server.dart';

void main() {
  late FakeServer server;
  late FakeAttestor attestor;
  setUp(() {
    server = FakeServer();
    attestor = FakeAttestor();
  });

  Future<NativeSignIn> start() => server.api(attestor: attestor).start();

  group('starting', () {
    test('asks with PKCE (S256), state and nonce, and reads the flow', () async {
      final attempt = await start();
      final body = server.starts.single;
      expect(body['client_id'], clientId);
      expect(body['response_type'], 'code');
      expect(body['scope'], AppConfig.defaultScopes.join(' '));
      expect((body['code_challenge'] as String).length, 43);
      expect(body['state'], isNot(body['nonce']));
      expect(body.containsKey('attestation'), isFalse, reason: 'attestation is off');
      expect(attestor.challenges, isEmpty);

      expect(attempt.application.name, 'Avtotet Mobile');
      expect(attempt.options.emailCode && attempt.options.password, isTrue);
      expect(attempt.options.phone, isFalse);
      expect(attempt.providers.single.name, 'Telegram');
      expect(attempt.canRegister, isTrue);
    });

    test('each start is new: no two share a verifier, state or nonce', () async {
      await start();
      await start();
      final [a, b] = server.starts;
      for (final key in ['state', 'nonce', 'code_challenge']) {
        expect(a[key], isNot(b[key]));
      }
    });

    test('attests the challenge when the application checks it', () async {
      server.attestation = 'required';
      await start();
      expect(attestor.challenges, ['challenge-0']);
      expect(server.starts.single['attestation'], {
        'challenge': 'challenge-0',
        'apple_key_id': 'k1',
        'apple_assertion': 'assert',
      });
    });

    test('an App Attest key the server forgot is replaced, once', () async {
      server
        ..attestation = 'required'
        ..refuseAttestationOnce = true;
      await start();
      expect(attestor.keyForgotten, isTrue);
      expect((server.starts.last['attestation']! as Map)['apple_attestation'], 'att');
    });

    test('a device that cannot attest still starts; "required" refuses it', () async {
      server.attestation = 'monitor';
      attestor.canAttest = false;
      await start();
      expect(server.starts.single.containsKey('attestation'), isFalse);

      server.attestation = 'required';
      await expectLater(
        start(),
        throwsA(isA<SignInProblem>().having((p) => p.code, 'code', 'attestation_failed')),
      );
    });
  });

  group('ways in', () {
    test('a password, then the code is exchanged with the verifier', () async {
      final attempt = await start();
      await expectLater(
        attempt.password('ada@example.com', 'wrong'),
        throwsA(
          isA<SignInProblem>()
              .having((p) => p.code, 'code', 'invalid_credentials')
              .having((p) => p.message, 'message', 'detail of invalid_credentials'),
        ),
      );
      final step = await attempt.password('ada@example.com', 'right');
      final grant = await attempt.complete(step as Authorized);
      expect(grant.refreshToken, 'refresh-1');
      expect(jwtClaims(grant.idToken)['email'], 'ada@example.com');
    });

    test('an emailed code', () async {
      final attempt = await start();
      final sent = await attempt.sendEmailCode('ada@example.com') as CodeSent;
      expect(sent.byPhone, isFalse);
      expect(sent.sentTo, 'a•••@example.com');
      final step = await attempt.proveCode(sent, '000000');
      expect(await attempt.complete(step as Authorized), isA<TokenGrant>());
      expect(server.requests['/api/v1/native/email/code'], {
        'handle': 'email-handle',
        'code': '000000',
        'accept_terms': false,
      });
    });

    test('a phone code, sent again by WhatsApp', () async {
      final attempt = await start();
      final sent = await attempt.sendPhoneCode('+996 555 123 456', 'telegram') as CodeSent;
      expect(sent.channel, 'telegram');
      final again = await attempt.resendCode(sent, channel: 'whatsapp') as CodeSent;
      expect(again.channel, 'whatsapp');
      expect(server.requests['/api/v1/native/phone/resend']?['channel'], 'whatsapp');
      final step = await attempt.proveCode(again, '000000', acceptTerms: true);
      expect(server.requests['/api/v1/native/phone/code']?['accept_terms'], isTrue);
      expect(step, isA<Authorized>());
    });

    test('registration needs the terms accepted', () async {
      final attempt = await start();
      Future<SignInStep> register(bool terms) => attempt.register(
        email: 'ada@example.com',
        password: 'long enough',
        firstName: 'Ada',
        lastName: 'Lovelace',
        acceptTerms: terms,
      );
      await expectLater(
        register(false),
        throwsA(isA<SignInProblem>().having((p) => p.code, 'code', 'terms_required')),
      );
      expect(await register(true), isA<Authorized>());
    });

    test('a social provider in the browser comes back with a code', () async {
      final browser = FakeBrowser(
        (url) =>
            '${AppConfig.defaultRedirectUri}?code=code-1&state=${server.state}&iss=${Uri.encodeComponent(issuer)}',
      );
      final attempt = await server.api(attestor: attestor, browser: browser).start();
      final step = await attempt.signInWithProvider(attempt.providers.single);
      expect(browser.opened, '$issuer/oauth2/social/telegram/start?request=held');
      expect(await attempt.complete(step as Authorized), isA<TokenGrant>());
    });

    test('a provider\'s own ID token goes to /social/:slug with this sign-in', () async {
      final attempt = await start();
      expect(attempt.appNonce, 'app-nonce-for-held');
      final step = await attempt.providerToken(attempt.providers.single, 'telegram.id.token');
      expect(server.requests['/api/v1/native/social/telegram'], {
        'request': 'held',
        'id_token': 'telegram.id.token',
      });
      expect(await attempt.complete(step as Authorized), isA<TokenGrant>());
    });

    test('a social provider that refused, or a look-alike redirect', () async {
      var answer = '${AppConfig.defaultRedirectUri}?error=access_denied&state=x';
      final browser = FakeBrowser((_) => answer);
      final attempt = await server.api(attestor: attestor, browser: browser).start();
      expect(await attempt.signInWithProvider(attempt.providers.single), isA<Refused>());

      answer = 'com.avtotet.store:/oauth2redirect-evil?code=code-1';
      await expectLater(
        attempt.signInWithProvider(attempt.providers.single),
        throwsA(isA<SignInProblem>()),
      );
    });
  });

  group('what the flow asks on the way', () {
    test('a second factor', () async {
      server.nextStep = () => {'status': 'second_factor', 'second_factor': 'mfa-handle'};
      final attempt = await start();
      final step = await attempt.password('ada@example.com', 'right') as SecondFactorRequired;
      final options = await attempt.secondFactorOptions(step.handle);
      expect(options.enrol, isFalse);
      expect(options.acceptsCode, isTrue);
      await expectLater(attempt.secondFactor(step.handle, '000000'), throwsA(isA<SignInProblem>()));
      expect(await attempt.secondFactor(step.handle, '123456'), isA<Authorized>());
    });

    test('setting up an authenticator, which gives recovery codes once', () async {
      final attempt = await start();
      server.nextStep = null;
      final options = await attempt.secondFactorOptions('mfa-handle');
      expect(options.enrol, isTrue);
      final setup = await attempt.beginAuthenticator('mfa-handle');
      expect(setup.uri, startsWith('otpauth://'));
      final step = await attempt.confirmAuthenticator('mfa-handle', '123456') as Authorized;
      expect(step.recoveryCodes, ['aaaa-bbbb', 'cccc-dddd']);
    });

    test('agreements and consent: yes goes on, no stops', () async {
      final attempt = await start();
      expect(await attempt.answerAgreements(yes: true), isA<Authorized>());
      final no = await attempt.answerConsent(yes: false) as Refused;
      expect(no.error, 'access_denied');
    });

    test('each status is read', () async {
      final answers = <Map<String, Object?>, Type>{
        {
          'status': 'agreements',
          'agreements': {'terms_url': 't', 'privacy_url': 'p'},
        }: AgreementsRequired,
        {
          'status': 'consent',
          'consent': {
            'scopes': [
              {'name': 'email', 'description': 'Your address'},
            ],
          },
        }: ConsentRequired,
        {'status': 'password_change_required', 'reset_token': 'r'}: PasswordChangeRequired,
        {'status': 'refused', 'error': 'access_denied'}: Refused,
      };
      for (final MapEntry(key: answer, value: type) in answers.entries) {
        server.nextStep = () => answer;
        final attempt = await start();
        expect((await attempt.password('a@b.c', 'right')).runtimeType, type);
      }
    });
  });

  group('the answer is checked before the code is spent', () {
    Future<Object?> signIn() async {
      final attempt = await start();
      try {
        await attempt.complete(await attempt.password('ada@example.com', 'right') as Authorized);
        return null;
      } on OAuthError catch (e) {
        return e.error;
      }
    }

    test('state: an answer for another sign-in', () async {
      server.wrongState = 'other';
      expect(await signIn(), 'invalid_state');
    });

    test('iss: an answer from another server, or none', () async {
      server.wrongIssuer = 'https://evil.example';
      expect(await signIn(), 'invalid_issuer');
      server.wrongIssuer = '';
      expect(await signIn(), 'invalid_issuer');
    });

    test('nonce: an ID token for another sign-in', () async {
      server.wrongNonce = 'other';
      expect(await signIn(), 'invalid_id_token');
    });
  });

  test('the redirect URI in both spellings, and nothing else', () {
    bool ok(String s) => isRedirect(Uri.parse(s), AppConfig.defaultRedirectUri);
    expect(ok('com.avtotet.store:/oauth2redirect?code=a'), isTrue);
    expect(ok('com.avtotet.store://oauth2redirect/?code=a'), isTrue);
    expect(ok('com.avtotet.store:/oauth2redirect-evil?code=a'), isFalse);
    expect(ok('com.avtotet.store://evil/oauth2redirect?code=a'), isFalse);
    expect(ok('https://id.example.com/oauth2redirect?code=a'), isFalse);
  });
}
