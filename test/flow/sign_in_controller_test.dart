import 'package:flutter_test/flutter_test.dart';
import 'package:store/auth/flow/ports.dart';
import 'package:store/auth/api/auth_failure.dart';
import 'package:store/auth/api/models.dart';
import 'package:store/auth/flow/sign_in_state.dart';

import '../support/fake_id_server.dart';
import '../support/harness.dart';

void main() {
  Future<Harness> started(Harness h) async {
    await h.controller.start();
    expect(h.controller.state, isA<ChooseMethod>());
    return h;
  }

  void expectSignedIn(Harness h) {
    expect(h.controller.state, isA<SignedIn>());
    expect(h.sink.tokens.single.accessToken, 'access-1');
    expect(h.server.calls, contains('/oauth2/token'));
  }

  group('start', () {
    test('sends PKCE S256, state and nonce, and draws from the flow', () async {
      final h = await started(Harness());
      final body = h.server.starts.single;
      expect(body['code_challenge_method'], 'S256');
      expect(body['code_challenge'], isNotEmpty);
      expect(body['state'], isNot(body['nonce']));
      expect(body.containsKey('attestation'), isFalse);
      final menu = (h.controller.state as ChooseMethod).menu;
      expect(
        [menu.emailCode, menu.password, menu.phone, menu.passkey],
        [true, true, false, false],
      );
      expect(menu.canRegister, isTrue);
    });

    test('names the API the token is for, when the app has one', () async {
      expect(
        (await started(Harness())).server.starts.single.containsKey('resource'),
        isFalse,
      );
      final h = await started(Harness(resource: 'https://api.example.com'));
      expect(h.server.starts.single['resource'], 'https://api.example.com');
    });

    test('never reuses a start: each sign-in reads the flow again', () async {
      final h = await started(Harness());
      h.server.login = {
        ...h.server.login,
        'steps': ['identifier', 'password'],
      };
      await h.controller.start();
      expect(h.server.startsCount, 2);
      expect((h.controller.state as ChooseMethod).menu.emailCode, isFalse);
    });

    test('a closed door offers nothing', () async {
      final h = Harness();
      h.server.login = {...h.server.login, 'allow_sign_in': false};
      await started(h);
      final menu = (h.controller.state as ChooseMethod).menu;
      expect(
        [menu.closed, menu.email, menu.canRegister, menu.providers.isEmpty],
        [true, false, false, true],
      );
    });

    test('an application without native sign-in stops at the start', () async {
      final h = Harness();
      h.server.attestation = 'required';
      h.attestor.canAttest = false;
      await h.controller.start();
      expect(
        h.controller.state,
        isA<SignInFailed>().having(
          (s) => s.failure,
          'failure',
          isA<AttestationFailed>(),
        ),
      );
      expect(
        h.server.startsCount,
        0,
        reason: 'required and unable: nothing is sent',
      );
    });
  });

  group('attestation', () {
    test('monitor: a device that cannot attest starts without', () async {
      final h = Harness();
      h.server.attestation = 'monitor';
      h.attestor.canAttest = false;
      await started(h);
      expect(h.server.starts.single.containsKey('attestation'), isFalse);
    });

    test(
      'required: attests the challenge, then asserts with the kept key',
      () async {
        final h = Harness();
        h.server.attestation = 'required';
        await started(h);
        await h.controller.start();
        final first = h.server.starts[0]['attestation'] as Map;
        final second = h.server.starts[1]['attestation'] as Map;
        expect(first, {
          'challenge': 'challenge-1',
          'apple_key_id': 'key-1',
          'apple_attestation': 'attestation',
        });
        expect(second['apple_assertion'], 'assertion');
      },
    );

    test('a key the server forgot is replaced once', () async {
      final h = Harness();
      h.server.attestation = 'required';
      await started(h);
      h.server.forgetAppleKey = true;
      await h.controller.start();
      expect(h.controller.state, isA<ChooseMethod>());
      expect(h.attestor.forgotten, 1);
      expect(
        (h.server.starts.last['attestation'] as Map)['apple_attestation'],
        'attestation',
      );
    });
  });

  group('ways in', () {
    test('password', () async {
      final h = await started(Harness());
      h.controller.usePassword();
      await h.controller.submitPassword('ada@example.com', 'wrong');
      expect(h.controller.error, isA<InvalidCredentials>());
      expect(h.controller.state, isA<PasswordEntry>());

      await h.controller.submitPassword('ada@example.com', 'right password');
      expectSignedIn(h);
      expect(h.controller.error, isNull);
      expect(h.sink.via, [SignedInWith.email]);
    });

    test('emailed code, offered before the password', () async {
      final h = await started(Harness());
      await h.controller.continueWithEmail(' ada@example.com ');
      expect(
        h.server.bodies['/api/v1/native/login/start']?['identifier'],
        'ada@example.com',
      );
      final entry = h.controller.state as EmailCodeEntry;
      expect(
        [entry.handle, entry.challenge.sentTo, entry.challenge.resendAfter],
        ['email-handle', 'a***@example.com', 60],
      );

      await h.controller.submitCode('111111');
      expect(h.controller.error, isA<CodeInvalid>());
      await h.controller.resendCode();
      expect(h.server.calls.last, '/api/v1/native/email/resend');
      await h.controller.submitCode('000 000', acceptTerms: true);
      expect(h.server.bodies['/api/v1/native/email/code'], {
        'handle': 'email-handle',
        'code': '000000',
        'accept_terms': true,
      });
      expectSignedIn(h);
      expect(h.sink.via, [SignedInWith.email]);
    });

    test('phone code by the channel picked, another by the other', () async {
      final h = Harness();
      h.server.login = {
        ...h.server.login,
        'steps': ['identifier', 'phone_code'],
        'phone_channels': ['whatsapp', 'telegram'],
        'phone_countries': ['KG'],
        'phone_default_country': 'KG',
      };
      await started(h);
      final menu = (h.controller.state as ChooseMethod).menu;
      expect([menu.phone, menu.email], [true, false]);
      expect(menu.phoneChannels, [
        PhoneChannel.whatsapp,
        PhoneChannel.telegram,
      ]);

      await h.controller.sendPhoneCode('+996555123789', PhoneChannel.whatsapp);
      expect(
        (h.controller.state as PhoneCodeEntry).channel,
        PhoneChannel.whatsapp,
      );
      await h.controller.resendCode(channel: PhoneChannel.telegram);
      expect(h.server.bodies['/api/v1/native/phone/resend'], {
        'handle': 'phone-handle',
        'channel': 'telegram',
      });
      expect(
        (h.controller.state as PhoneCodeEntry).channel,
        PhoneChannel.telegram,
      );
      await h.controller.submitCode('000000');
      expectSignedIn(h);
      expect(h.sink.via, [SignedInWith.phone], reason: 'shown as the number');
    });

    test('register, refused for a short password, then made', () async {
      final h = await started(Harness());
      h.controller.showRegister();
      await h.controller.submitRegister(
        email: 'new@example.com',
        password: 'short',
        acceptTerms: true,
      );
      expect(
        h.controller.error,
        isA<PasswordRejected>().having((p) => p.minLength, 'min', 12),
      );
      await h.controller.submitRegister(
        email: 'new@example.com',
        password: 'a long enough one',
        acceptTerms: true,
      );
      expectSignedIn(h);
    });

    test('forgotten password answers alike', () async {
      final h = await started(Harness());
      h.controller.showForgotPassword();
      await h.controller.submitForgotPassword(
        'anyone@example.com',
        language: 'ru',
      );
      expect(
        h.controller.state,
        isA<ForgotPassword>().having((f) => f.sent, 'sent', isTrue),
      );
      expect(
        h.server.bodies['/api/v1/native/forgot-password']?['language'],
        'ru',
      );
    });

    test('a passkey alone, its options passed through unchanged', () async {
      final h = Harness();
      h.server.login = {
        ...h.server.login,
        'steps': ['identifier', 'password', 'totp'],
      };
      await started(h);
      expect((h.controller.state as ChooseMethod).menu.passkey, isTrue);
      await h.controller.signInWithPasskey();
      expect(h.passkeys.requests.single, {
        'challenge': 'webauthn-challenge',
        'rpId': 'id.example.com',
        'userVerification': 'required',
      });
      expect(
        h.server.bodies['/api/v1/native/passkey/finish']?['handle'],
        'passkey-handle',
      );
      expectSignedIn(h);
      expect(h.sink.via, [SignedInWith.other]);
    });
  });

  group('social', () {
    const google = {
      'slug': 'google',
      'name': 'Google',
      'kind': 'google',
      'app_tokens': true,
      'browser_url': '$issuer/oauth2/social/google/start?request=request-1',
    };

    test(
      'Google\'s SDK gets app_nonce as it is, and its token goes to the server',
      () async {
        final sdk = FakeSdk(ProviderKind.google);
        final h = Harness(sdks: [sdk]);
        h.server.providers = [google];
        await started(h);
        await h.controller.signInWithProvider(
          (h.controller.state as ChooseMethod).menu.providers.single,
        );
        expect(sdk.nonces, ['app-nonce-1']);
        expect(h.browser.opened, isEmpty);
        expectSignedIn(h);
      },
    );

    test('an SDK that cannot be used falls back to the browser', () async {
      final sdk = FakeSdk(ProviderKind.google, unavailable: true);
      late Harness h;
      h = Harness(
        sdks: [sdk],
        browser: FakeBrowser(
          (_) => Uri.parse(
            '$redirectUri?code=code-9&state=${h.server.state}&iss=$issuer',
          ),
        ),
      );
      h.server.providers = [google];
      await started(h);
      await h.controller.signInWithProvider(
        (h.controller.state as ChooseMethod).menu.providers.single,
      );
      expect(h.browser.opened.single.toString(), google['browser_url']);
      expectSignedIn(h);
    });

    test('an SDK that signs in only on the device shows its failure, never the browser', () async {
      final h = Harness(
        sdks: [
          FakeSdk(
            ProviderKind.google,
            unavailable: true,
            fallsBackToBrowser: false,
          ),
        ],
      );
      h.server.providers = [google];
      await started(h);
      await h.controller.signInWithProvider(
        (h.controller.state as ChooseMethod).menu.providers.single,
      );
      expect(h.browser.opened, isEmpty);
      expect(h.controller.state, isA<ChooseMethod>());
      expect(h.controller.error, isA<ProviderAppFailed>());
    });

    test('a cancelled SDK sheet stays put, saying nothing', () async {
      final h = Harness(sdks: [FakeSdk(ProviderKind.google, cancel: true)]);
      h.server.providers = [google];
      await started(h);
      await h.controller.signInWithProvider(
        (h.controller.state as ChooseMethod).menu.providers.single,
      );
      expect(h.controller.state, isA<ChooseMethod>());
      expect(h.controller.error, isNull);
    });

    test(
      'an unknown kind always takes the browser, even with app tokens',
      () async {
        final sdk = FakeSdk(ProviderKind.unknown);
        late Harness h;
        h = Harness(
          sdks: [sdk],
          browser: FakeBrowser(
            (_) => Uri.parse(
              '$redirectUri?code=c&state=${h.server.state}&iss=$issuer',
            ),
          ),
        );
        h.server.providers = [
          {
            'slug': 'yandex',
            'name': 'Yandex',
            'kind': 'yandex',
            'app_tokens': true,
            'browser_url':
                '$issuer/oauth2/social/yandex/start?request=request-1',
          },
        ];
        await started(h);
        await h.controller.signInWithProvider(
          (h.controller.state as ChooseMethod).menu.providers.single,
        );
        expect(sdk.nonces, isEmpty);
        expect(h.browser.opened, hasLength(1));
        expectSignedIn(h);
      },
    );

    test('a browser_url off the issuer is never opened', () async {
      final h = Harness();
      h.server.providers = [
        {
          ...google,
          'app_tokens': false,
          'browser_url': 'https://evil.example.com/start',
        },
      ];
      await started(h);
      await h.controller.signInWithProvider(
        (h.controller.state as ChooseMethod).menu.providers.single,
      );
      expect(h.browser.opened, isEmpty);
      expect(h.controller.state, isA<SignInFailed>());
    });

    test('a provider\'s refusal in the browser ends the sign-in', () async {
      late Harness h;
      h = Harness(
        browser: FakeBrowser(
          (_) => Uri.parse(
            '$redirectUri?error=access_denied&state=${h.server.state}',
          ),
        ),
      );
      h.server.providers = [
        {...google, 'app_tokens': false},
      ];
      await started(h);
      await h.controller.signInWithProvider(
        (h.controller.state as ChooseMethod).menu.providers.single,
      );
      expect(
        h.controller.state,
        isA<SignInRefused>().having((r) => r.error, 'error', 'access_denied'),
      );
    });

    test('a refusal this sign-in did not ask for is not its answer', () async {
      // No state, or another's: something else fired the app's redirect.
      for (final query in [
        'error=access_denied',
        'error=access_denied&state=x',
      ]) {
        final h = Harness(
          browser: FakeBrowser((_) => Uri.parse('$redirectUri?$query')),
        );
        h.server.providers = [
          {...google, 'app_tokens': false},
        ];
        await started(h);
        await h.controller.signInWithProvider(
          (h.controller.state as ChooseMethod).menu.providers.single,
        );
        expect(
          h.controller.state,
          isA<SignInFailed>().having(
            (f) => (f.failure as UnexpectedAnswer).code,
            'code',
            'state_mismatch',
          ),
          reason: query,
        );
      }
    });
  });

  group('every status', () {
    Future<Harness> afterPassword(
      List<Map<String, Object?> Function(Harness)> steps,
    ) async {
      final h = await started(Harness());
      for (final step in steps) {
        h.server.afterProof.add(() => step(h));
      }
      h.controller.usePassword();
      await h.controller.submitPassword('ada@example.com', 'right password');
      return h;
    }

    test('second_factor: a code, after a wrong one', () async {
      final h = await afterPassword([
        (_) => {'status': 'second_factor', 'second_factor': 'sf-1'},
      ]);
      expect(
        h.controller.state,
        isA<SecondFactorEntry>().having((s) => s.handle, 'handle', 'sf-1'),
      );
      await h.controller.submitSecondFactor('000000');
      expect(h.controller.error, isA<CodeInvalid>());
      await h.controller.submitSecondFactor('123 456');
      expectSignedIn(h);
    });

    test(
      'second_factor with enrolment: the secret, then recovery codes once',
      () async {
        final h = await started(Harness());
        h.server.secondFactorOptions = {
          ...h.server.secondFactorOptions,
          'enrol': true,
          'methods': ['totp', 'passkey'],
        };
        h.server.afterProof.add(
          () => {'status': 'second_factor', 'second_factor': 'sf-1'},
        );
        h.controller.usePassword();
        await h.controller.submitPassword('ada@example.com', 'right password');
        final enrol = h.controller.state as EnrolAuthenticator;
        expect(enrol.setup.uri, startsWith('otpauth://'));

        await h.controller.confirmAuthenticator('123456');
        expect(
          h.controller.state,
          isA<RecoveryCodesShown>().having((r) => r.codes, 'codes', [
            'rc-1',
            'rc-2',
          ]),
        );
        expect(
          h.sink.tokens,
          isEmpty,
          reason: 'not signed in until the codes were seen',
        );
        await h.controller.acknowledgeRecoveryCodes();
        expectSignedIn(h);
      },
    );

    test('second_factor given up: refused', () async {
      final h = await afterPassword([
        (_) => {'status': 'second_factor', 'second_factor': 'sf-1'},
      ]);
      await h.controller.leaveSecondFactor();
      expect(h.controller.state, isA<SignInRefused>());
      expect(h.sink.tokens, isEmpty);
    });

    test('agreements, then consent, then authorized', () async {
      final h = await afterPassword([
        (_) => {
          'status': 'agreements',
          'agreements': {
            'terms_url': 'https://shop/terms',
            'privacy_url': 'https://shop/privacy',
          },
        },
        (h) => {
          'status': 'consent',
          'consent': {
            'application': {'name': 'Shop'},
            'scopes': [
              {'name': 'email', 'description': 'Your email address'},
            ],
          },
        },
      ]);
      expect(h.controller.state, isA<AgreementsStep>());
      await h.controller.answerAgreements(yes: true);
      expect(
        h.controller.state,
        isA<ConsentStep>().having(
          (c) => c.scopes.single.name,
          'scope',
          'email',
        ),
      );
      await h.controller.answerConsent(yes: true);
      expect(h.server.bodies['/api/v1/native/consent'], {
        'request': 'request-1',
        'yes': true,
      });
      expectSignedIn(h);
    });

    test('consent declined: refused', () async {
      final h = await afterPassword([
        (_) => {
          'status': 'consent',
          'consent': {'scopes': <Object>[]},
        },
      ]);
      await h.controller.answerConsent(yes: false);
      expect(h.controller.state, isA<SignInRefused>());
    });

    test(
      'password_change_required: a new password, then sign in again',
      () async {
        final h = await afterPassword([
          (_) => {
            'status': 'password_change_required',
            'reset_token': 'reset-1',
          },
        ]);
        expect(h.controller.state, isA<PasswordChange>());
        await h.controller.changePassword('a brand new password');
        expect(h.server.bodies['/api/v1/auth/reset-password'], {
          'token': 'reset-1',
          'password': 'a brand new password',
        });
        expect(
          h.controller.state,
          isA<PasswordEntry>().having(
            (p) => p.email,
            'email',
            'ada@example.com',
          ),
        );
        expect(h.server.startsCount, 2);
      },
    );

    test('an unknown status stops, never guesses', () async {
      final h = await afterPassword([
        (_) => {'status': 'face_scan'},
      ]);
      expect(h.controller.state, isA<SignInFailed>());
      expect(h.sink.tokens, isEmpty);
    });
  });

  group('refuses answers that are not this sign-in\'s', () {
    for (final (name, tamper) in <(String, void Function(FakeIdServer))>[
      ('another state', (s) => s.wrongState = 'forged'),
      ('another issuer', (s) => s.wrongIssuer = 'https://evil.example.com'),
    ]) {
      test(name, () async {
        final h = await started(Harness());
        tamper(h.server);
        h.controller.usePassword();
        await h.controller.submitPassword('ada@example.com', 'right password');
        expect(
          h.controller.state,
          isA<SignInFailed>().having(
            (s) => s.failure,
            'failure',
            isA<UnexpectedAnswer>(),
          ),
        );
        expect(
          h.server.calls,
          isNot(contains('/oauth2/token')),
          reason: 'the code is never exchanged',
        );
        expect(h.sink.tokens, isEmpty);
      });
    }

    test('an ID token for another nonce', () async {
      final h = await started(Harness());
      h.server.wrongNonce = 'forged';
      h.controller.usePassword();
      await h.controller.submitPassword('ada@example.com', 'right password');
      expect(h.controller.state, isA<SignInFailed>());
      expect(h.sink.tokens, isEmpty);
    });
  });

  group('expiry', () {
    test('the server says the request expired: a new one, quietly, and the call again', () async {
      final h = await started(Harness());
      h.server.expireRequests = 1;
      h.controller.usePassword();
      await h.controller.submitPassword('ada@example.com', 'right password');
      expect(h.server.startsCount, 2);
      expectSignedIn(h);
    });

    test('about to expire here: replaced before it is sent', () async {
      var now = DateTime(2030);
      final h = Harness(clock: () => now);
      h.server.requestLifetime = const Duration(minutes: 1);
      await started(h);
      now = now.add(const Duration(minutes: 2));
      await h.controller.continueWithEmail('ada@example.com');
      expect(h.server.startsCount, 2);
      expect(
        h.server.bodies['/api/v1/native/login/start']?['request'],
        'request-2',
      );
    });

    test(
      'a code\'s sign-in expired: back to the start, with what was typed',
      () async {
        final h = await started(Harness());
        await h.controller.continueWithEmail('ada@example.com');
        h.server.expireRequests = 1;
        await h.controller.submitCode('000000');
        expect(h.controller.state, isA<ChooseMethod>());
        expect(h.controller.error, isA<RequestExpired>());
        expect(h.controller.draft.email, 'ada@example.com');
        expect(h.server.startsCount, 2);
      },
    );
  });

  test('a finished sign-in forgets its secrets', () async {
    final h = await started(Harness());
    h.controller.usePassword();
    await h.controller.submitPassword('ada@example.com', 'right password');
    expectSignedIn(h);
    // A replayed answer cannot be checked against anything any more.
    await expectLater(
      h.controller.handleStep(
        Authorized(code: 'c', state: h.server.state!, issuer: issuer),
      ),
      throwsA(isA<UnexpectedAnswer>()),
    );
  });
}
