import 'package:flutter_test/flutter_test.dart';

import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:store/src/auth/attestation.dart';
import 'package:store/src/auth/native_api.dart';
import 'package:store/src/auth/oauth_client.dart';
import 'package:store/src/config.dart';

const issuer = 'https://id.example.com';
const clientId = 'mobile-app';

String fakeJwt(Map<String, Object?> claims) {
  String part(Object json) => base64Url.encode(utf8.encode(jsonEncode(json))).replaceAll('=', '');
  return '${part({'alg': 'RS256', 'typ': 'JWT'})}.${part(claims)}.c2ln';
}

/// The identity server's native sign-in API and token endpoint, answering as its code does
/// (internal/http/native): enough to drive every step the app handles.
class FakeServer {
  String attestation = 'off';
  Map<String, Object?> login = {
    'steps': ['identifier', 'email_code', 'password', 'social'],
    'allow_sign_in': true,
    'allow_registration': true,
    'allow_password_reset': true,
    'phone_channels': <String>[],
    'phone_countries': <String>[],
    'phone_default_country': '',
  };
  List<Map<String, Object?>> providers = [
    {
      'slug': 'telegram',
      'name': 'Telegram',
      'kind': 'telegram',
      'app_tokens': true,
      'browser_url': '$issuer/oauth2/social/telegram/start?request=held',
    },
  ];

  /// What the next proved step answers, after the password or a code.
  Map<String, Object?> Function()? nextStep;

  /// Tampering, to prove the app refuses it.
  String? wrongState, wrongIssuer, wrongNonce;

  final requests = <String, Map<String, Object?>>{};
  final starts = <Map<String, Object?>>[];
  int refreshes = 0;
  final revoked = <String>[];
  bool refuseAttestationOnce = false;
  String? state, nonce, challenge;

  Map<String, Object?> authorized() => {
    'status': 'authorized',
    'code': 'code-1',
    'state': wrongState ?? state,
    'iss': wrongIssuer ?? issuer,
  };

  late final client = MockClient((request) async {
    final path = request.url.path;
    if (request.method == 'POST' && path.startsWith('/api/')) {
      // The server's CSRF rule: JSON, and no Origin from a program.
      expect(request.headers['content-type'], startsWith('application/json'));
      expect(request.headers.containsKey('origin'), isFalse);
      requests[path] = jsonDecode(request.body) as Map<String, Object?>;
    }
    final body = requests[path] ?? const {};
    http.Response json(Object answer, [int status = 200]) => http.Response.bytes(
      utf8.encode(jsonEncode(answer)),
      status,
      headers: {'content-type': 'application/json'},
    );
    http.Response problem(String code, int status) => json({
      'type': 'about:blank',
      'code': code,
      'detail': 'detail of $code',
      'status': status,
    }, status);

    switch (path) {
      case '/.well-known/openid-configuration':
        return json({
          'issuer': issuer,
          'token_endpoint': '$issuer/oauth2/token',
          'revocation_endpoint': '$issuer/oauth2/revoke',
          'authorization_response_iss_parameter_supported': true,
        });
      case '/api/v1/native/challenge':
        return json(
          attestation == 'off'
              ? {'attestation': 'off'}
              : {'attestation': attestation, 'challenge': 'challenge-${starts.length}'},
          201,
        );
      case '/api/v1/native/start':
        starts.add(body);
        if (refuseAttestationOnce) {
          refuseAttestationOnce = false;
          return json({'error': 'attestation_failed', 'error_description': 'refused'}, 400);
        }
        if (attestation == 'required' && body['attestation'] == null) {
          return json({'error': 'attestation_failed', 'error_description': 'no proof'}, 400);
        }
        state = body['state'] as String?;
        nonce = body['nonce'] as String?;
        challenge = body['code_challenge'] as String?;
        expect(body['code_challenge_method'], 'S256');
        expect(body['redirect_uri'], AppConfig.defaultRedirectUri);
        return json({
          'request': 'held',
          'expires_at': '2026-12-13T12:30:00Z',
          'application': {
            'name': 'Avtotet Mobile',
            'terms_url': 'https://avtotet.com/terms',
            'privacy_url': '',
            'allow_registration': true,
          },
          'login': login,
          'providers': providers,
          'app_nonce': 'app-nonce-for-held',
        }, 201);
      case '/api/v1/native/password':
        if (body['password'] != 'right') return problem('invalid_credentials', 401);
        return json((nextStep ?? authorized)());
      case '/api/v1/native/register':
        if (body['accept_terms'] != true) return problem('terms_required', 400);
        return json(authorized());
      case '/api/v1/native/email':
        return json({
          'code': {
            'handle': 'email-handle',
            'email': 'a•••@example.com',
            'resend_after': 0,
            'attempts_left': 5,
          },
        });
      case '/api/v1/native/phone':
      case '/api/v1/native/phone/resend':
        return json({
          'phone': {
            'handle': 'phone-handle',
            'phone': '+996 ••• 456',
            'channel': body['channel'],
            'channels': ['telegram', 'whatsapp'],
            'resend_after': 0,
            'attempts_left': 5,
          },
        });
      case '/api/v1/native/email/code':
      case '/api/v1/native/phone/code':
        if (body['code'] != '000000') return problem('code_invalid', 400);
        return json((nextStep ?? authorized)());
      case '/api/v1/native/second-factor/options':
        return json({
          'second_factor': {
            'methods': ['totp'],
            'enrol': nextStep == null,
          },
        });
      case '/api/v1/native/second-factor':
        if (body['code'] != '123456') return problem('mfa_code_wrong', 400);
        return json(authorized());
      case '/api/v1/native/second-factor/authenticator':
        return json({
          'authenticator': {
            'secret': 'JBSWY3DPEHPK3PXP',
            'uri': 'otpauth://totp/x?secret=JBSWY3DPEHPK3PXP',
          },
        });
      case '/api/v1/native/second-factor/authenticator/confirm':
        return json({
          ...authorized(),
          'recovery_codes': ['aaaa-bbbb', 'cccc-dddd'],
        });
      case '/api/v1/native/agreements':
      case '/api/v1/native/consent':
        return json(
          body['yes'] == true
              ? authorized()
              : {'status': 'refused', 'error': 'access_denied', 'error_description': 'declined'},
        );
      case '/api/v1/native/social/telegram':
        if (body['id_token'] != 'telegram.id.token') return problem('social_token_invalid', 400);
        return json(authorized());
      case '/oauth2/token':
        final form = Uri.splitQueryString(request.body);
        expect(form['client_id'], clientId);
        if (form['grant_type'] == 'refresh_token') {
          refreshes++;
          if (revoked.contains(form['refresh_token'])) {
            return json({'error': 'invalid_grant', 'error_description': 'revoked'}, 400);
          }
          return json({
            'access_token': fakeJwt({'sub': 'u1', 'n': refreshes}),
            'expires_in': 600,
            'refresh_token': 'refresh-${refreshes + 1}',
          });
        }
        final verifier = form['code_verifier']!;
        final expected = base64Url
            .encode(sha256.convert(ascii.encode(verifier)).bytes)
            .replaceAll('=', '');
        if (form['code'] != 'code-1' || expected != challenge) {
          return json({'error': 'invalid_grant'}, 400);
        }
        return json({
          'access_token': fakeJwt({'sub': 'u1'}),
          'expires_in': 600,
          'refresh_token': 'refresh-1',
          'id_token': fakeJwt({
            'iss': issuer,
            'aud': clientId,
            'sub': 'u1',
            'nonce': wrongNonce ?? nonce,
            'email': 'ada@example.com',
          }),
        });
      case '/oauth2/revoke':
        revoked.add(Uri.splitQueryString(request.body)['token']!);
        return http.Response('', 200);
    }
    return problem('not_found', 404);
  });

  NativeApi api({Attestor? attestor, BrowserAuth? browser}) => NativeApi(
    OAuthClient(
      const AppConfig(issuer: issuer, clientId: clientId),
      client: client,
    ),
    client: client,
    attestor: attestor ?? FakeAttestor(),
    browser: browser,
  );
}

class FakeAttestor implements Attestor {
  final challenges = <String>[];
  bool canAttest = true;
  bool keyForgotten = false;

  @override
  Future<Map<String, String>?> attest(String challenge, {String cloudProject = ''}) async {
    challenges.add(challenge);
    if (!canAttest) return null;
    return keyForgotten
        ? {'apple_key_id': 'k2', 'apple_attestation': 'att'}
        : {'apple_key_id': 'k1', 'apple_assertion': 'assert'};
  }

  @override
  Future<void> forgetKey() async => keyForgotten = true;
}

class FakeBrowser implements BrowserAuth {
  FakeBrowser(this.answer);
  final String Function(String url) answer;
  String? opened;

  @override
  Future<String> open(String url, String callbackScheme) async {
    opened = url;
    expect(callbackScheme, 'com.avtotet.store');
    return answer(url);
  }
}
