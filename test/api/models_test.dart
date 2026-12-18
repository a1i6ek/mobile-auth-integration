import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:store/auth/api/json.dart';
import 'package:store/auth/api/models.dart';

// The examples are web/docs/src/content/en/native-sign-in.md's, and the shapes of
// internal/http/native/response.go where the docs leave a field out.
JsonObject parse(String json) => jsonDecode(json) as JsonObject;

void main() {
  test('reads the start answer from the docs', () {
    final start = StartResponse.fromJson(
      parse('''
{
	"request": "Qm9hcmRpbmcgcGFzcyBmb3IgdGhlIG5hdGl2ZSBzaWduLWlu",
	"expires_at": "2026-12-13T12:30:00Z",
	"application": { "name": "Shop", "logo_url": "", "allow_registration": true },
	"login": {
		"steps": ["identifier", "email_code", "password", "social"],
		"allow_sign_in": true,
		"allow_registration": true,
		"allow_password_reset": true,
		"phone_channels": [],
		"phone_countries": [],
		"phone_default_country": ""
	},
	"providers": [
		{
			"slug": "google",
			"name": "Google",
			"kind": "google",
			"app_tokens": true,
			"browser_url": "https://id.example.com/oauth2/social/google/start?request=…"
		}
	],
	"app_nonce": "5f1c…"
}'''),
    );
    expect(start.request, 'Qm9hcmRpbmcgcGFzcyBmb3IgdGhlIG5hdGl2ZSBzaWduLWlu');
    expect(start.expiresAt, DateTime.utc(2026, 12, 13, 12, 30));
    expect(start.application.allowRegistration, isTrue);
    expect(start.login.steps, [
      LoginStep.identifier,
      LoginStep.emailCode,
      LoginStep.password,
      LoginStep.social,
    ]);
    expect(start.login.allowPasswordReset, isTrue);
    expect(start.providers.single.knownKind, ProviderKind.google);
    expect(start.providers.single.appTokens, isTrue);
    expect(start.appNonce, '5f1c…');
  });

  test('reads what the code sends beyond the docs, and round-trips', () {
    final json = {
      'request': 'r',
      'expires_at': '2026-12-13T12:30:00.000Z',
      'application': {
        'name': 'Shop',
        'logo_url': 'https://cdn/logo.png',
        'website_url': 'https://shop',
        'privacy_url': 'https://shop/privacy',
        'terms_url': 'https://shop/terms',
        'allow_registration': false,
      },
      'login': {
        'steps': ['identifier', 'phone_code', 'totp', 'terms', 'consent'],
        'allow_sign_in': true,
        'allow_registration': false,
        'allow_password_reset': false,
        'allow_email_change': true,
        'phone_channels': ['whatsapp', 'telegram'],
        'phone_countries': ['KG', 'KZ'],
        'phone_default_country': 'KG',
      },
      'providers': <Object>[],
      'app_nonce': 'n',
    };
    final start = StartResponse.fromJson(json);
    expect(start.application.termsUrl, 'https://shop/terms');
    expect(start.login.allowEmailChange, isTrue);
    expect(start.login.phoneChannels, [
      PhoneChannel.whatsapp,
      PhoneChannel.telegram,
    ]);
    expect(start.toJson(), json);
  });

  test(
    'a step, a kind, a channel or a status it does not know never breaks it',
    () {
      final start = StartResponse.fromJson({
        'request': 'r',
        'login': {
          'steps': ['identifier', 'face_scan'],
          'phone_channels': ['sms', 'telegram'],
        },
        'providers': [
          {
            'slug': 'vk',
            'name': 'VK',
            'kind': 'vkontakte',
            'browser_url': 'https://id.example.com/x',
          },
          {'slug': '', 'kind': 'google'},
        ],
      });
      expect(start.login.steps, [LoginStep.identifier, LoginStep.unknown]);
      expect(start.login.phoneChannels, [
        PhoneChannel.unknown,
        PhoneChannel.telegram,
      ]);
      expect(start.providers.single.knownKind, ProviderKind.unknown);
      expect(
        StepResponse.fromJson({'status': 'device_check'}),
        isA<UnknownStep>(),
      );
      expect(StepResponse.fromJson(const {}), isA<UnknownStep>());
      expect(AttestationMode.parse('strict'), AttestationMode.unknown);
      expect(SecondFactorMethod.parse('sms'), SecondFactorMethod.unknown);
    },
  );

  test('reads every status a step answers', () {
    expect(
      StepResponse.fromJson(
        parse(
          '{ "status": "authorized", "code": "c", "state": "s", "iss": "https://id.example.com" }',
        ),
      ),
      isA<Authorized>()
          .having((a) => a.code, 'code', 'c')
          .having((a) => a.issuer, 'iss', 'https://id.example.com'),
    );
    expect(
      StepResponse.fromJson({
        'status': 'authorized',
        'code': 'c',
        'state': 's',
        'iss': 'i',
        'recovery_codes': ['a', 'b'],
      }),
      isA<Authorized>().having((a) => a.recoveryCodes, 'recovery', ['a', 'b']),
    );
    expect(
      StepResponse.fromJson({'status': 'second_factor', 'second_factor': 'h'}),
      isA<SecondFactorRequired>().having((s) => s.handle, 'handle', 'h'),
    );
    expect(
      StepResponse.fromJson({
        'status': 'agreements',
        'agreements': {'terms_url': 't', 'privacy_url': 'p'},
      }),
      isA<AgreementsRequired>().having((a) => a.privacyUrl, 'privacy', 'p'),
    );
    final consent = StepResponse.fromJson({
      'status': 'consent',
      'consent': {
        'application': {'name': 'Shop'},
        'scopes': [
          {'name': 'email', 'description': 'Your email address'},
          {
            'name': 'store.read',
            'description': 'See your orders',
            'api': 'Core API',
          },
        ],
      },
    });
    expect(
      consent,
      isA<ConsentRequired>().having(
        (c) => c.scopes.last.api,
        'api',
        'Core API',
      ),
    );
    expect(
      StepResponse.fromJson({
        'status': 'refused',
        'error': 'access_denied',
        'error_description': 'no',
      }),
      isA<Refused>().having((r) => r.error, 'error', 'access_denied'),
    );
    expect(
      StepResponse.fromJson({
        'status': 'password_change_required',
        'reset_token': 't',
      }),
      isA<PasswordChangeRequired>().having((p) => p.resetToken, 'token', 't'),
    );
  });

  test('reads codes, second factors, authenticators and challenges', () {
    final email = CodeChallenge.email({
      'handle': 'h',
      'email': 'a***@example.com',
      'expires_at': '2030-01-01T00:00:00Z',
      'resend_after': 60,
      'attempts_left': 5,
    });
    expect(
      [email.byPhone, email.resendAfter, email.attemptsLeft],
      [false, 60, 5],
    );

    final phone = CodeChallenge.phone({
      'handle': 'h',
      'phone': '+996 *** 789',
      'channel': 'whatsapp',
      'channels': ['telegram', 'whatsapp'],
      'resend_after': 30,
      'attempts_left': 3,
    });
    expect(phone.channel, PhoneChannel.whatsapp);
    expect(phone.channels, [PhoneChannel.telegram, PhoneChannel.whatsapp]);

    final options = SecondFactorOptions.fromJson({
      'methods': ['totp', 'passkey', 'recovery_code'],
      'expires_at': '2030-01-01T00:00:00Z',
      'step_up': false,
      'enrol': false,
      'passkey': {'challenge': 'c', 'rpId': 'id.example.com'},
    });
    expect(options.offers(SecondFactorMethod.passkey), isTrue);
    expect(options.passkey?['rpId'], 'id.example.com');

    expect(
      AuthenticatorSetup.fromJson({'secret': 's', 'uri': 'otpauth://totp/x'})
          .uri,
      'otpauth://totp/x',
    );

    final off = ChallengeResponse.fromJson(parse('{"attestation": "off"}'));
    expect([off.attestation, off.challenge], [AttestationMode.off, '']);
    final required = ChallengeResponse.fromJson(
      parse(
        '{ "challenge": "a3Bz…", "expires_at": "2026-12-13T12:05:00Z", "attestation": "required" }',
      ),
    );
    expect(required.attestation, AttestationMode.required);
    expect(required.challenge, 'a3Bz…');
  });

  test('sends the start and attestation field for field', () {
    final body = const StartRequest(
      clientId: 'c',
      redirectUri: 'com.example.shop:/callback',
      scope: 'openid',
      state: 's',
      nonce: 'n',
      codeChallenge: 'ch',
      attestation: AttestationProof(
        challenge: 'a3Bz',
        appleKeyId: 'k',
        appleAssertion: 'as',
      ),
    ).toJson();
    expect(body, {
      'client_id': 'c',
      'redirect_uri': 'com.example.shop:/callback',
      'response_type': 'code',
      'scope': 'openid',
      'state': 's',
      'nonce': 'n',
      'code_challenge': 'ch',
      'code_challenge_method': 'S256',
      'attestation': {
        'challenge': 'a3Bz',
        'apple_key_id': 'k',
        'apple_assertion': 'as',
      },
    });
  });

  test('a token answer never prints its tokens', () {
    final tokens = TokenResponse.fromJson({
      'access_token': 'secret-a',
      'refresh_token': 'secret-r',
      'expires_in': 60,
    });
    expect(tokens.toString(), isNot(contains('secret')));
    expect(tokens.expiresIn, const Duration(seconds: 60));
  });
}
